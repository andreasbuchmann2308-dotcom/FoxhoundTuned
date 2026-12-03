# Foxhound Tuned Fork (CPU + RAM + DLSS optimiert)

Basis: Foxhound v0.8.2 (GPL-3.0-or-later).  
**Enthält keine Spieldateien, keine aus dem Spiel erzeugten Shader-/Pipeline-Caches und keine NVIDIA-Streamline-DLLs.**

## Enthaltene Änderungen gegenüber Foxhound 0.8.2

### Code-Änderungen (100 % grafik- und shader-sicher)
- `launcher/Launcher.cs`: Neue Launcher-Optionen **DLSS Ultra Performance (33 %)** und **VRAM-Limit 6.5 GB** (inkl. `CultureInfo.InvariantCulture`-Fix für deutsches Windows).
- `crates/victory-gpu/src/host/send.rs`: Idle-Upload-Reserve-Pool von 768 MiB auf **256 MiB** gekürzt (spart bis zu ~512 MiB Host-RAM ohne Performance-Verlust).
- `crates/victory-gpu/src/streamline.rs`: NVIDIA Reflex auf `REFLEX_LOW_LATENCY_WITH_BOOST` + `use_markers_to_optimize: true` (falls Frame Generation manuell aktiviert wird).
- `crates/victory-gpu/src/shader_cache.rs` & `apps/victory/src/translate.rs`: `offline_translation_key()` damit `victory shaders` denselben Cache-Key wie der Laufzeit-Start nutzt.
- `crates/victory-gpu/src/pipeline/make.rs`: Benutzte Pipelines werden zuverlässig ins Pipeline-Buch (`VICTORY_PIPELINE_BOOK=1`) eingetragen.
- `victory.exe`: Kompiliert mit `--profile dist` (**Fat LTO + `codegen-units=1`**) und `RUSTFLAGS="-C target-cpu=native"` (optimiert für AMD Ryzen 7 5800X / Zen 3).

> **Hinweis zur CPU-Kompatibilität beim Weitergeben:**  
> Die enthaltene `victory.exe` ist für **AMD Zen 3** (AVX2/FMA/BMI2/Zen-3-Instruktionen) gebaut. Für andere CPUs (z. B. ältere Intel/AMD-Modelle) einfach im Ordner neu bauen mit:
> ```powershell
> .\scripts\build-launcher.ps1 -Package
> ```
> Das baut automatisch für universelles `x86-64-v3` mit Fat LTO.

## Einrichtung (exakt gleiche Einstellungen)

1. **Streamline SDK 2.14.16** von NVIDIA herunterladen (`streamline-sdk-v2.14.16.zip` von <https://github.com/NVIDIA-RTX/Streamline/releases>) und entpacken (z. B. nach `streamline\` neben `Foxhound.exe`).
2. **`Apply-Settings.cmd`** ausführen — schreibt die exakt getesteten Einstellungen nach `%LOCALAPPDATA%\foxhound\launcher.ini` (behält bereits gesetzte Spiel-/Streamline-Pfade bei):
   - **Profil:** Series S (1080p) — ideal für 8-GB-GPUs
   - **DLSS:** Performance (50 %, ohne Frame Generation, ohne Raytracing; Ultra Performance 33 % im Launcher wählbar)
   - **VRAM / Texturen / Wasser:** `6.5 GB` (`0× out of VRAM` auf 8-GB-Karten) / `auto` / `nopatches` (~15 ms schneller in Wasserszenen)
   - **RAM, VRAM & CPU Switches:**
     - `VICTORY_SEND_WB=1` (CPU-Write-Back + AVX2 Non-Temporal Streaming Stores für schnellere Buffer-Sends)
     - `VICTORY_STREAMLINE_PRESENT=1` (behebt Streamline-VRAM-Leak bei DLSS ohne FG)
     - `VICTORY_AMBIENT_SHADE=0,0.6` (spart die 12-Sample-AO-Schleife pro Pixel)
     - `VICTORY_RESIDENCY_LIMITED=1`
     - `VICTORY_DSTORAGE_WORKERS=8`
     - `VICTORY_BUFFERS_AHEAD=1024`, `VICTORY_LATE_WAIT_LISTS=512`
     - `VICTORY_THIN_THREADS=8`, `VICTORY_WIDE_THREADS=6`, `VICTORY_UNDER_THREADS=8`, `VICTORY_VIEW_THREADS=6`
   - **Log:** `warn` (kein unnötiger Disk-I/O)
3. **`Foxhound.exe`** starten, eigenen Spielordner + Streamline-`bin\x64`-Ordner wählen und **Play** drücken.

## Warum Shader-/Pipeline-Caches nicht mitkopiert wurden
1. **Urheberrecht / Asset-Policy (`docs/asset-policy.md`):** Übersetzte Shader und Pipeline-Bibliotheken werden direkt aus der jeweiligen Spielkopie erzeugt und dürfen nicht mit einem Fork verteilt werden (`victory.exe` verweigert außerdem Caches innerhalb eines `.victory-root`-Ordners).
2. **Technisch gerätegebunden:** Der NVIDIA-Treiber bindet kompilierte Pipelines an die genaue GPU, Treiberversion und den exakten Dateipfad von `victory.exe` — ein fremder Cache würde auf einem anderen PC sowieso neu erstellt. Beim ersten Start erzeugt Foxhound sie automatisch in wenigen Minuten passend zur eigenen Hardware.
