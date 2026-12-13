@echo off
rem Free Sticky Notes (Qt) - Windows-Installation per Doppelklick (ruft install_win.ps1 auf)
rem   install_win.bat              installieren/aktualisieren
rem   install_win.bat -Autostart   zusaetzlich beim Anmelden starten
rem   install_win.bat -Remove      deinstallieren
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install_win.ps1" %*
echo.
pause
