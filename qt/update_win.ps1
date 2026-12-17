# Free Sticky Notes (Qt) 1.37.22 - Update fuer Windows
# Laedt das neueste Release von GitHub (Tag qt-vX.Y.Z) in den Temp-Ordner und fuehrt dessen install_win.ps1 aus.
# Aufruf (PowerShell):  .\update_win.ps1              Update (mit Fortschrittsanzeige)
#                       .\update_win.ps1 -Check       nur Versionen anzeigen
#                       .\update_win.ps1 -Force       auch bei gleicher Version neu installieren
#                       .\update_win.ps1 -Silent      ohne Fenster (so startet die App das Update selbst); Protokoll: %TEMP%\fsn-update.log
# Einfacher: update_win.bat per Doppelklick starten.
param([switch]$Check, [switch]$Force, [switch]$Silent, [switch]$FromTemp)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
$App = Join-Path $env:LOCALAPPDATA 'freenotes-qt-app'
$Api = if ($env:FSN_RELEASE_API) { $env:FSN_RELEASE_API } else { 'https://api.github.com/repos/Michele64/FreeStickyNotes/releases?per_page=30' }
$Log = Join-Path $env:TEMP 'fsn-update.log'
$Steps = 6
function Say($text) {
    Write-Host $text
    try { Add-Content -Path $Log -Value $text -Encoding UTF8 } catch { }
}
function Step($n, $text) { Say "[$n/$Steps] $text" }

# Das laufende Skript wird vom Installer ueberschrieben (er kopiert update_win.ps1 in den App-Ordner):
# deshalb mit einer Kopie im Temp-Ordner weiterarbeiten.
if (-not $FromTemp -and -not $Check) {
    $copy = Join-Path $env:TEMP ('fsn-update-' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.ps1')
    Copy-Item -Force $MyInvocation.MyCommand.Path $copy
    $fwd = @('-FromTemp')
    if ($Force) { $fwd += '-Force' }
    if ($Silent) { $fwd += '-Silent' }
    try {
        & powershell -NoProfile -ExecutionPolicy Bypass -File $copy @fwd
        $code = $LASTEXITCODE
    } finally {
        Remove-Item -Force -ErrorAction SilentlyContinue $copy
    }
    exit $code
}

$Work = $null
try {
    if ($Silent) { Set-Content -Path $Log -Value ('Update ' + (Get-Date)) -Encoding UTF8 }

    Step 1 'Installierte Version suchen'
    $cur = ''
    $appPy = Join-Path $App 'app.py'
    if (Test-Path $appPy) {
        $m = Select-String -Path $appPy -Pattern '^APP_VERSION\s*=\s*"([^"]+)"' | Select-Object -First 1
        if ($m) { $cur = $m.Matches[0].Groups[1].Value }
    }
    if (-not $cur) {
        if ($Check) { Say '  Nicht installiert (install_win.bat im Ordner qt ausfuehren).' } else { throw 'Freie Haftnotizen ist nicht installiert (zuerst install_win.bat ausfuehren).' }
    }

    Step 2 'Neueste Version auf GitHub suchen'
    $rels = Invoke-RestMethod -Uri $Api -Headers @{ 'User-Agent' = 'freenotes-update'; 'Accept' = 'application/vnd.github+json' } -TimeoutSec 20
    $best = $null; $url = $null
    foreach ($r in @($rels)) {
        if ($r.draft -or $r.prerelease) { continue }
        if ($r.tag_name -notmatch '^qt-v(\d+\.\d+\.\d+)$') { continue }
        $v = $Matches[1]
        $name = 'FreeStickyNotes-Qt-' + $v + '.zip'
        $asset = @($r.assets) | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if ($asset -and ((-not $best) -or ([version]$v -gt [version]$best))) { $best = $v; $url = $asset.browser_download_url }
    }
    if (-not $best) { throw 'Kein veroeffentlichtes Release gefunden.' }
    Say "  installiert: $cur   neueste: $best"
    if ($Check) { exit 0 }

    Step 3 'Versionen vergleichen'
    if ($cur -and ([version]$cur -ge [version]$best) -and -not $Force) {
        Say 'Bereits die neueste Version installiert.'
        exit 0
    }

    $Work = Join-Path $env:TEMP ('fsn-update-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $Work | Out-Null
    Step 4 "Herunterladen nach $Work"
    $zip = Join-Path $Work 'release.zip'
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 300

    Step 5 'Entpacken'
    Expand-Archive -Path $zip -DestinationPath (Join-Path $Work 'x') -Force
    $inst = Join-Path $Work 'x\FreeStickyNotes-Qt\qt\install_win.ps1'
    if (-not (Test-Path $inst)) { throw 'install_win.ps1 fehlt im Release.' }

    Step 6 'Installieren (die App wird beendet und neu gestartet)'
    & powershell -NoProfile -ExecutionPolicy Bypass -File $inst
    if ($LASTEXITCODE -ne 0) { throw "Installation fehlgeschlagen (Code $LASTEXITCODE)." }
    Say 'Update fertig.'
    exit 0
} catch {
    Say ('FEHLER: ' + $_.Exception.Message)
    if ($Silent) {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            [void][System.Windows.Forms.MessageBox]::Show('Das Update ist fehlgeschlagen:' + [Environment]::NewLine + $_.Exception.Message + [Environment]::NewLine + 'Protokoll: ' + $Log, 'Freie Haftnotizen')
        } catch { }
    }
    exit 1
} finally {
    if ($Work -and (Test-Path $Work)) { Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $Work }
}
