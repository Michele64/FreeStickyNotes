# Free Sticky Notes (Qt) 1.47.5 - Installation fuer Windows (ohne Administratorrechte)
# Aufruf (PowerShell):  .\install_win.ps1               installieren/aktualisieren
#                       .\install_win.ps1 -Autostart    zusaetzlich beim Anmelden starten
#                       .\install_win.ps1 -Remove       deinstallieren (Notizen in %USERPROFILE%\.local\share\freenotes-qt bleiben erhalten)
# Einfacher: install_win.bat per Doppelklick starten.
# Ergebnis: %LOCALAPPDATA%\freenotes-qt-app, Startmenue-Eintrag "Freie Haftnotizen", Symbol im Infobereich der Taskleiste
# Die App setzt den Windows-Qt-Workaround selbst vor der QApplication; alle Startwege nutzen pythonw.exe app.py.
param([switch]$Autostart, [switch]$Remove)
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$App = Join-Path $env:LOCALAPPDATA 'freenotes-qt-app'
$Programs = [Environment]::GetFolderPath('Programs')
$Startup = [Environment]::GetFolderPath('Startup')
$Lnk = Join-Path $Programs 'Freie Haftnotizen.lnk'
$LnkAuto = Join-Path $Startup 'Freie Haftnotizen.lnk'
$RunKeyPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$Steps = 6
function Step($n, $text) {
    Write-Progress -Activity 'Freie Haftnotizen installieren' -Status $text -PercentComplete (($n - 1) * 100 / $Steps)
    Write-Host "[$n/$Steps] $text"
}

function Stop-App {
    # laufende Instanz beenden (Update); Notizen werden laufend gesichert
    $found = $false
    $procs = Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -and $_.CommandLine -like "*freenotes-qt-app*app.py*" }
    foreach ($p in $procs) {
        $found = $true
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
    if ($found) { Start-Sleep -Milliseconds 800 }
    return $found
}

if ($Remove) {
    Stop-App | Out-Null
    Remove-Item -Force -ErrorAction SilentlyContinue $Lnk, $LnkAuto
    Remove-ItemProperty -Path $RunKeyPath -Name 'FreieHaftnotizen' -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $App
    Write-Host 'Entfernt. Notizen und Einstellungen bleiben in %USERPROFILE%\.local\share\freenotes-qt erhalten.'
    exit 0
}

$ExistingRun = Get-ItemProperty -Path $RunKeyPath -Name 'FreieHaftnotizen' -ErrorAction SilentlyContinue
$HadAutostart = $Autostart -or (Test-Path $LnkAuto) -or ($null -ne $ExistingRun)

# ---- 1. Python suchen (PySide6 braucht Python 3.10 oder neuer) ----
Step 1 'Python suchen'
function Test-Python($exe, $prefix) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'        # Windows PowerShell 5.1 macht aus Fehlerausgaben sonst Abbrueche
    try {
        $out = & $exe @prefix -c "import sys; print(sys.executable if sys.version_info >= (3, 10) else '')" 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) { return ($out | Select-Object -Last 1).ToString().Trim() }
    } catch { } finally { $ErrorActionPreference = $old }
    return $null
}
$Py = $null
foreach ($c in @(@('py', @('-3')), @('python', @()), @('python3', @()))) {
    if (Get-Command $c[0] -ErrorAction SilentlyContinue) {
        $Py = Test-Python $c[0] $c[1]
        if ($Py) { break }
    }
}
if (-not $Py) {
    Write-Host 'Python 3.10 oder neuer wurde nicht gefunden.' -ForegroundColor Red
    Write-Host 'Bitte installieren: https://www.python.org/downloads/windows/ (Haken bei "Add python.exe to PATH" setzen)'
    Write-Host 'oder:  winget install Python.Python.3.12   - danach dieses Skript erneut ausfuehren.'
    exit 1
}
Write-Host "      $Py"

# ---- 2. laufende App beenden ----
Step 2 'Laufende App beenden (Update)'
$WasRunning = Stop-App

# ---- 3. Python-Umgebung mit PySide6 ----
Step 3 'Python-Umgebung mit PySide6 und certifi pruefen'
New-Item -ItemType Directory -Force -Path $App | Out-Null
$VPy = Join-Path $App 'venv\Scripts\python.exe'
$VPyw = Join-Path $App 'venv\Scripts\pythonw.exe'
$need = 'import PySide6.QtCore, PySide6.QtGui, PySide6.QtQml, PySide6.QtQuick, PySide6.QtWidgets, PySide6.QtMultimedia, PySide6.QtSvg'
$ok = $false
if (Test-Path $VPy) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $VPy -c $need 2>$null | Out-Null
    $ok = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $old
}
if ($ok) {
    # Bestehende Umgebung nicht neu aufbauen, nur das aktuelle CA-Bundle fuer HTTPS-Updates nachruesten.
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $VPy -c 'import certifi' 2>$null | Out-Null
    $hasCertifi = ($LASTEXITCODE -eq 0)
    $ErrorActionPreference = $old
    if (-not $hasCertifi) {
        Write-Host '      Installiere certifi fuer die HTTPS-Updatepruefung ...'
        & $VPy -m pip install certifi
        if ($LASTEXITCODE -ne 0) { throw 'certifi konnte nicht installiert werden' }
        & $VPy -c 'import certifi' 2>$null | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'certifi ist nach der Installation nicht nutzbar' }
    }
}
if (-not $ok) {
    Write-Host '      Lege eine eigene Python-Umgebung mit PySide6 an (einmalig, braucht Internet, ca. 300 MB) ...'
    function Install-PySide6 {
        & $VPy -m pip install --upgrade pip
        if ($LASTEXITCODE -ne 0) { throw 'pip konnte nicht aktualisiert werden' }
        & $VPy -m pip install PySide6 certifi
        if ($LASTEXITCODE -ne 0) { throw 'PySide6/certifi konnte nicht installiert werden' }
    }
    if (Test-Path (Join-Path $App 'venv')) { Remove-Item -Recurse -Force (Join-Path $App 'venv') }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $Py -m venv (Join-Path $App 'venv')
    $VenvCode = $LASTEXITCODE
    $ErrorActionPreference = $old
    if ($VenvCode -eq 0 -and (Test-Path (Join-Path $App 'venv\Scripts\pip.exe'))) {
        Install-PySide6
    } else {
        if (Test-Path (Join-Path $App 'venv')) { Remove-Item -Recurse -Force (Join-Path $App 'venv') }
        Write-Host '      pip/ensurepip fehlt - lege eine venv ohne pip an und bootstrappe pip mit get-pip.py ...'
        $old = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        & $Py -m venv --without-pip (Join-Path $App 'venv')
        $VenvCode = $LASTEXITCODE
        $ErrorActionPreference = $old
        if ($VenvCode -ne 0) { throw 'venv-Modul fehlt oder venv konnte nicht angelegt werden' }
        $GetPip = Join-Path $env:TEMP ('fsn-get-pip-' + [guid]::NewGuid().ToString('N') + '.py')
        $old = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            & $Py -c "import sys,urllib.request; data=urllib.request.urlopen('https://bootstrap.pypa.io/get-pip.py', timeout=120).read(); open(sys.argv[1], 'wb').write(data)" $GetPip
            if ($LASTEXITCODE -ne 0) { throw 'get-pip.py konnte nicht geladen werden' }
            & $VPy $GetPip
            if ($LASTEXITCODE -ne 0) { throw 'pip-Bootstrap mit get-pip.py fehlgeschlagen' }
        } finally {
            Remove-Item -Force -ErrorAction SilentlyContinue $GetPip
            $ErrorActionPreference = $old
        }
        Install-PySide6
    }
}

# ---- 4. Programmdateien kopieren ----
Step 4 'Programmdateien kopieren'
foreach ($d in 'qml', 'scripts', 'translate') {
    $t = Join-Path $App $d
    if (Test-Path $t) { Remove-Item -Recurse -Force $t }
}
Copy-Item -Recurse -Force (Join-Path $Here 'app.py') $App
Copy-Item -Recurse -Force (Join-Path $Here 'qml') (Join-Path $App 'qml')
Copy-Item -Recurse -Force (Join-Path $Here 'scripts') (Join-Path $App 'scripts')
Copy-Item -Force (Join-Path $Here 'update_win.ps1') $App          # fuer Einstellungen -> Ueber -> Update und update_win.bat
Copy-Item -Recurse -Force (Join-Path $Here '..\translate') (Join-Path $App 'translate')
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $App 'translate\build_translations.py'), (Join-Path $App 'translate\extra_langs.py'), (Join-Path $App 'translate\template.pot')
Copy-Item -Force (Join-Path $Here '..\icons\org.chesi.freenotes.svg') $App

# ---- 5. Symbol (.ico) aus der SVG erzeugen; wenn das scheitert, gibt es das Standardsymbol ----
Step 5 'Programmsymbol erzeugen'
$Ico = Join-Path $App 'freenotes.ico'
$MkPy = Join-Path $App 'make_icon.py'
@'
import sys
from PySide6.QtGui import QGuiApplication, QIcon
app = QGuiApplication(sys.argv)
ic = QIcon(sys.argv[1])
ic.pixmap(256, 256).save(sys.argv[2], "ICO")
'@ | Set-Content -Encoding ASCII $MkPy
$old = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
try {
    $env:QT_QPA_PLATFORM = 'offscreen'
    & $VPy $MkPy (Join-Path $App 'org.chesi.freenotes.svg') $Ico 2>$null | Out-Null
} catch { }
$ErrorActionPreference = $old
Remove-Item -Force -ErrorAction SilentlyContinue $MkPy
Remove-Item Env:\QT_QPA_PLATFORM -ErrorAction SilentlyContinue

# ---- 6. Verknuepfungen und Autostart ----
Step 6 'Verknuepfungen und Autostart einrichten'
function New-Shortcut($path) {
    $ws = New-Object -ComObject WScript.Shell
    $s = $ws.CreateShortcut($path)
    $s.TargetPath = $VPyw
    $s.Arguments = '"' + (Join-Path $App 'app.py') + '"'
    $s.WorkingDirectory = $App
    $s.Description = 'Freie Haftnotizen'
    if (Test-Path $Ico) { $s.IconLocation = $Ico }
    $s.Save()
}
New-Shortcut $Lnk
if ($HadAutostart) {
    New-Item -Force -Path $RunKeyPath | Out-Null
    $RunCommand = '"{0}" "{1}"' -f @($VPyw, (Join-Path $App 'app.py'))
    New-ItemProperty -Path $RunKeyPath -Name 'FreieHaftnotizen' -Value $RunCommand -PropertyType String -Force | Out-Null
    Remove-Item -Force -ErrorAction SilentlyContinue $LnkAuto
    Write-Host '      Autostart beim Anmelden eingerichtet (Registry).'
}
Remove-Item -Force -ErrorAction SilentlyContinue (Join-Path $App 'start_win.bat')
Write-Progress -Activity 'Freie Haftnotizen installieren' -Completed

Start-Process -FilePath $VPyw -ArgumentList ('"' + (Join-Path $App 'app.py') + '"') -WorkingDirectory $App
Write-Host ''
Write-Host 'Fertig. Die App laeuft jetzt (Symbol im Infobereich der Taskleiste, ggf. unter dem Pfeil "^").'
Write-Host 'Starten spaeter: Startmenue -> "Freie Haftnotizen".'
Write-Host 'Bei Problemen im Terminal ausfuehren:'
Write-Host "  & '$VPy' '$App\app.py'"
