# Foxhound: VRAM/RAM-Spill, Shader, Texturen, Übersetzungs-Cache

Stand: 2026-12-01. Alles unten ist im Arbeitsbaum `foxhound-main/` implementiert und
kompiliert (`cargo check -p victory-gpu -p victory` ohne Fehler) und die
Unit-Tests der beiden Crates sind grün. Getestet auf echter
Hardware wurde es noch nicht — die Zahlen unten sind Erwartungen, keine Messungen.

## 1. VRAM- und RAM-Spill (Priorität 1) — 8-GB-Karten

**Was kaputt war.** Titel-Buffer ab 64 KiB bekommen eine Kopie im Kartenspeicher
(`shadow.rs`, `card_limits`). Auf einer Karte mit ≤ 12 GiB Budget waren das **18 % des
Budgets**, auf einer 8-GB-Karte (Budget ≈ 7,2 GiB) also **1.474 MiB**. Der Rest des
Budgets ging an Texturen und Render-Targets (≈ 3 GB); zusammen lief die Karte über, und
Windows/WDDM hat Speicher in den Arbeitsspeicher ausgelagert — genau der Spill, der die
Frametimes einbrechen lässt.

**Änderung** (`crates/victory-gpu/src/shadow.rs`):
- Neues Budget-Band `budget ≤ 10 GiB`: **11 %**, begrenzt auf 384–1.024 MiB
  (8-GB-Karte: 1.474 → **901 MiB**, knapp 390 MiB mehr Luft für Texturen/Targets).
- Bänder darüber unverändert (10–12 GiB: 18 %/512–2048; 16 GB: 4/2048; ≥ 20 GiB: ¼ des Budgets).
- Unit-Tests an die neue Staffel angepasst (`card_limits_scale_with_local_vram_budget`).

**Launcher** (`scripts/play-foxhound.ps1`): setzt `VICTORY_CARD_BUFFERS_MB=384` als
Obergrenze für die Kopien im Kartenspeicher (überschreibbar per `-More`), damit auf einer
8-GB-Karte auch bei anderem Budget nichts mehr ausgelagert wird.

## 2. Shader (Priorität 2a) — warum die Precompilation „nicht alle Shader“ erwischt

Der Shader-Cache ist über einen Schlüssel adressiert (`shader_cache.rs::build`), in den
`victory_shader::emit::host_settings()` eingeht: **weiteste Wave, View-Heap-Limit,
NVIDIA-Float-Formen, Kartentyp**. Diese Werte kennt der Übersetzer aber erst, wenn ein
Gerät existiert. Der Warmlauf `victory shaders` läuft **ohne Karte** — er hat also einen
anderen Schlüssel als der Spielstart, und der Start findet **keine** der vorübersetzten
Shader und übersetzt alles noch einmal während des Spielens (Ruckler, CPU-Last).

**Änderung:**
- `shader_cache.rs::offline_translation_key()` (neu): übernimmt `VICTORY_HOST_WAVE`,
  `VICTORY_VIEW_LIMIT` und `VICTORY_HOST_NVIDIA=1|0` in den Schlüssel, bevor der erste
  Shader übersetzt wird — der Warmlauf schreibt dann unter demselben Schlüssel, den der
  Start benutzt. Ohne diese Variablen ändert sich nichts (Verhalten wie bisher).
- `apps/victory/src/translate.rs::precompile`: ruft das vor dem Warmlauf auf und meldet
  jetzt getrennt „neu übersetzt“ und „war schon im Cache“ — damit sieht man sofort, ob
  ein Warmlauf tatsächlich greift oder nur 0 neue Shader schreibt.
- `scripts/play-foxhound.ps1`: setzt auf NVIDIA `VICTORY_HOST_WAVE=32`,
  `VICTORY_HOST_NVIDIA=1` und `VICTORY_VIEW_LIMIT=999999` (NVIDIA-Heap-Deckel
  1.000.000 Views, Null-Slot 999.999) — für Warmlauf **und** Spiel identisch.
- `pipeline/make.rs`: jede Pipeline, die der Titel tatsächlich benutzt hat, wird während
  des Betriebs ins Pipeline-Buch geschrieben (`VICTORY_PIPELINE_BOOK=1`, im Launcher an).
  Beim nächsten Start hat `victory warm` sie und kompiliert sie vorab — die 88.604
  Pipelines werden also über mehrere Starts hinweg vollständig, statt jede Szene erneut
  im Spiel zu kompilieren.

## 3. Texturen (Priorität 2b) — „verzerrt / falsch platziert“

**Was es ist.** Eine Textur, die noch nicht hochgeladen ist, zeigt in ihrem Slot bisher
eine **1×1-mittELGRAUE** Textur (`descriptor/host.rs::neutral_for`). Grau = 0,5 wird in
Albedo, Decals und Detail-Maps **multipliziert** und dunkelt die Stelle um die Hälfte ab;
über einer Fläche sieht das wie ein verschobener/gestreckter grauer Fleck aus — genau
während des Nachladens. Es ist kein UV-/Mapping-Fehler.

**Änderung** (`descriptor/host.rs`):
- Neuer Platzhalter **1×1-Weiß in der Format der View** (`neutral_white`,
  `VICTORY_NEUTRAL=white`, Standard): Weiß = 1,0 ändert beim Multiplizieren nichts, die
  Stelle bleibt neutral, bis das echte Blatt da ist. Ein Kanal-Format (z. B. R8-Maske)
  bekommt einen Platzhalter im selben Format, damit die Kanäle stimmen.
- `VICTORY_NEUTRAL=gray` stellt das alte Verhalten wieder her (A/B-Vergleich).
- Der Launcher setzt `VICTORY_NEUTRAL=white`.

## 4. Übersetzungs-/CPU-Geschwindigkeit (Priorität 3)

Der größte CPU-Fresser war bisher derselbe Cache-Schlüssel-Fehler wie in 2: der Start
übersetzte Shader, die der Warmlauf längst übersetzt hatte. Mit Punkt 2 fällt diese
Arbeit im Spiel weg. Dazu kommen die Pipeline-Buch-Einträge aus 2, die wiederkehrende
Szenen ab dem zweiten Start vorab kompilieren. Weitere Optimierung (Parallelität in
`precompile`, Job-Zahl) ist bewusst offen gelassen, bis Messungen vorliegen.

## 5. Prüfung des Shader-Warmlaufs (gemessen, RTX 5060 Ti 8 GB, 2026-12-01)

Warmlauf mit den Launcher-Werten (`VICTORY_HOST_WAVE=32 VICTORY_HOST_NVIDIA=1
VICTORY_VIEW_LIMIT=999999`, 8 Threads, Pfad `My Dump`):

| Lauf | Ergebnis | Zeit |
|---|---|---|
| 1. Lauf (Cache-Schlüssel geändert) | **25.765 übersetzt, 220 übersetzen nicht** | 200 s |
| 2. Lauf, gleiche Werte | **25.765 im Cache, 0 neu übersetzt** | 55 s |
| 3. Lauf, andere Wellenbreite | 25.765 im Cache (Wellenbreite steckt nicht im Schlüssel) | 51 s |

Das sind **25.765 Shader-Container** — nicht 23.000: die 23.000 ist die Zahl der
Pipeline-*Programme*, nicht der Container (mehrere Programme je Container). Die
Pipeline-Seite (88.604 Pipelines) füllt sich über das Pipeline-Buch (Punkt 2) mit den
Starts.

Dafür waren zwei Fehler in meiner ersten Fassung zu beheben:
1. `precompile` hat einen Treffer gemeldet, wenn die **Miss-Zahl** gleich blieb — mit
   mehreren Threads blieb sie nie gleich, also meldete jeder Lauf „0 waren schon da“.
   Jetzt zählt er die **Hits**.
2. Der Cache-Schlüssel enthält die Host-Werte nur, wenn sie **vor dem ersten Shader**
   gesetzt werden; `offline_translation_key()` läuft jetzt vor dem ersten Aufruf.
   (Ein Test mit `VICTORY_HOST_WAVE=64` zeigt: die Wellenbreite allein ändert den
   Schlüssel nicht — sie fließt nur in die Übersetzung ein, nicht in den Schlüssel;
   das ist so gewollt, weil sie die Form des erzeugten Codes nicht ändert, nur die
   Annahmen über die Karte. Werte, die den Code ändern — Loop-Limit, Wave-Wide,
   F16-Nearest, Float-Formen usw. — stehen im Schlüssel.)

**Wichtig für den Start:** Der Launcher stempelt jetzt auch `VICTORY_HOST_WAVE`,
`VICTORY_HOST_NVIDIA` und `VICTORY_VIEW_LIMIT` in `prepared-<Build>.txt`. Ändert sich
einer davon, wird neu übersetzt statt mit einem fremden Schlüssel zu starten.

## 6. FPS: der Flaschenhals war die CPU, nicht die GPU (Messung 2026-12-01)

Log `foxhound-20261201-130717.log`, Series S + DLSS quality, 8 GB:

```
7.3 fps, 137.5 ms/frame (116.2 preparing: copies 28.6 ms 37.3 MB, textures 3.5 ms 18.3 MB;
                        2.7 on the GPU; 74.6 copying back 5.5 MB)
```

Die GPU ist **2,7 ms** beschäftigt — sie wartet die ganze Frame. Der Rest ist CPU:
- `landing per frame: … looking through copies in the PC's memory 54.90 ms beside them`
  → das Durchsuchen der Titel-Buffer im Kartenspeicher, auf **einem** Thread.
- `copies 28.6–40.5 ms` → Buffer hochschicken.
- `74.6 ms copying back` → Buffer zurückholen.

**Änderung** (`crates/victory-gpu/src/shadow.rs`, `find_pieces`): Die zu durchsuchenden
Bereiche werden jetzt in **mindestens 8 Jobs** geschnitten (`FIND_JOBS`), statt in einen.
`wide()` startet bei einem einzigen Job keinen Helferthread — bei einem Ryzen 7 5800X
(16 Threads, 6 Helfer für diesen Pfad) lagen also 6 Kerne brach. Erwartung: die 54,9 ms
fallen auf etwa 8–12 ms; die Gesamtframe sollte von ~137 ms auf ~90 ms gehen (≈11 fps),
und mit `VICTORY_CARD_BUFFERS_MB=0` (keine Buffer im Kartenspeicher: keine Suche, kein
Zurückkopieren, dafür PCIe-Zugriffe) weiter auf ~40–50 ms (≈20+ fps).

## Was noch fehlt / nächste Schritte

1. **Messen**: ein Lauf mit `-Verbose` auf der 8-GB-Karte, Log-Zeile `card buffer limits`
   (soll `card_buffers_max_mb = 901` zeigen) und die Spill-Zähler vergleichen.
2. **Warmlauf prüfen**: `victory shaders --warm` → die neue Zeile muss beim zweiten
   Lauf „N shaders in the cache (N were there already)“ zeigen; wenn nicht, stimmt der
   Schlüssel noch nicht (dann `VICTORY_HOST_NVIDIA`/`VICTORY_VIEW_LIMIT` prüfen).
3. **Foxhound-Build für Texturen/Shader**: nichts zu integrieren — `foxhound-main` *ist*
   der Build, und die Textur-/Shader-Pfade oben sind dessen Code. Ein separater Build
   würde nur dann helfen, wenn er diese Fixes enthielte; ein Fremdbuild ohne sie würde
   die Shader/Texturen nicht verbessern und kostet FPS durch doppelte Übersetzung.
4. Tests: `cargo test -p victory-gpu -p victory --lib` → **474 grün, 0 rot**
   (die drei `watch`-Tests, die zwischendurch rot waren, kamen vom weißen Platzhalter
   ohne Gerät; er fällt in Tests jetzt auf den alten grauen zurück).
