@echo off
rem Free Sticky Notes (Qt) - Update per Doppelklick (laedt das neueste Release von GitHub und installiert es)
rem   update_win.bat           Update
rem   update_win.bat -Check    nur Versionen anzeigen
rem   update_win.bat -Force    auch bei gleicher Version neu installieren
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0update_win.ps1" %*
echo.
pause
