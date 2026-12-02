@echo off
setlocal EnableExtensions
set "TARGET=%LOCALAPPDATA%\foxhound"
if not exist "%TARGET%" mkdir "%TARGET%"
if exist "%TARGET%\launcher.ini" (
    copy /Y "%TARGET%\launcher.ini" "%TARGET%\launcher.ini.bak" >nul
    echo Bestehende launcher.ini gesichert als launcher.ini.bak
)
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$tpl = Get-Content '%~dp0launcher.ini.template';" ^
  "$dst = '%TARGET%\launcher.ini';" ^
  "$oldGame=''; $oldSl='';" ^
  "if (Test-Path $dst) { foreach ($l in Get-Content $dst) { if ($l -like 'game_exe=*') { $oldGame=$l } elseif ($l -like 'streamline_dir=*') { $oldSl=$l } } }" ^
  "$out = foreach ($l in $tpl) { if ($l -like 'game_exe=*' -and $oldGame) { $oldGame } elseif ($l -like 'streamline_dir=*' -and $oldSl) { $oldSl } else { $l } };" ^
  "Set-Content $dst $out -Encoding ASCII"
echo.
echo Optimierte Einstellungen wurden nach "%TARGET%\launcher.ini" uebernommen.
echo Starte jetzt Foxhound.exe, waehle ggf. deinen Spielordner und Streamline 2.14.16 (bin\x64) und druecke Play.
pause
