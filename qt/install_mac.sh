#!/bin/bash
# Free Sticky Notes (Qt) 1.37.15 - Installation für macOS (ohne Administratorrechte)
# Aufruf:  bash install_mac.sh               installieren/aktualisieren
#          bash install_mac.sh --autostart   zusätzlich beim Anmelden starten
#          bash install_mac.sh --remove      deinstallieren (Notizen in ~/.local/share/freenotes-qt bleiben erhalten)
# Ergebnis: ~/Applications/Freie Haftnotizen.app (ohne Dock-Symbol, Symbol in der Menüleiste)
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/.local/share/freenotes-qt-app"
BUNDLE="$HOME/Applications/Freie Haftnotizen.app"
AGENT="$HOME/Library/LaunchAgents/org.chesi.freenotes-qt.plist"

if [[ "$(uname)" != "Darwin" ]]; then
    echo "Dieses Skript ist für macOS. Unter Linux: ./install.sh" >&2
    exit 1
fi

if [[ "${1:-}" == "--remove" ]]; then
    launchctl unload "$AGENT" 2>/dev/null || true
    rm -rf "$APP" "$BUNDLE" "$AGENT"
    echo "Entfernt. Notizen und Einstellungen bleiben in ~/.local/share/freenotes-qt erhalten."
    exit 0
fi

# ---- Python suchen (PySide6 braucht Python 3.10 oder neuer) ----
PY=""
for c in /opt/homebrew/bin/python3 /usr/local/bin/python3 /Library/Frameworks/Python.framework/Versions/Current/bin/python3 python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
        PY="$(command -v "$c")"; break
    fi
done
if [[ -z "$PY" ]]; then
    echo "Python 3.10 oder neuer wurde nicht gefunden." >&2
    echo "Bitte installieren: 'brew install python' (Homebrew) oder von https://www.python.org/downloads/macos/ ," >&2
    echo "danach dieses Skript erneut ausführen." >&2
    exit 1
fi
echo "Python: $PY ($("$PY" -V 2>&1))"

# ---- Läuft die App gerade (Update)? Dann beenden und danach neu starten ----
WAS_RUNNING=0
if pgrep -u "$(id -u)" -f "$APP/app.py" >/dev/null 2>&1; then
    WAS_RUNNING=1
    echo "Die laufende App wird beendet (Update) ..."
    pkill -u "$(id -u)" -TERM -f "$APP/app.py" || true
    for _ in $(seq 1 50); do
        pgrep -u "$(id -u)" -f "$APP/app.py" >/dev/null 2>&1 || break
        sleep 0.1
    done
    pkill -u "$(id -u)" -KILL -f "$APP/app.py" 2>/dev/null || true
fi

mkdir -p "$APP"
need='import PySide6.QtCore, PySide6.QtGui, PySide6.QtQml, PySide6.QtQuick, PySide6.QtWidgets, PySide6.QtMultimedia, PySide6.QtSvg'
if [[ -x "$APP/venv/bin/python" ]] && "$APP/venv/bin/python" -c "$need" 2>/dev/null; then
    :                                               # eigene Umgebung von einer früheren Installation
else
    echo "Lege eine eigene Python-Umgebung mit PySide6 an (einmalig, braucht Internet, ca. 300 MB) ..."
    rm -rf "$APP/venv"
    "$PY" -m venv "$APP/venv"
    "$APP/venv/bin/pip" install --upgrade pip
    "$APP/venv/bin/pip" install PySide6
fi
VPY="$APP/venv/bin/python"

rm -rf "$APP/qml" "$APP/scripts" "$APP/translate" "$APP/macos"
cp -r app.py qml scripts macos "$APP/"
cp -r ../translate "$APP/translate"
rm -rf "$APP/translate/build_translations.py" "$APP/translate/extra_langs.py" "$APP/translate/__pycache__" "$APP/translate/template.pot"
cp ../icons/org.chesi.freenotes.svg "$APP/"
chmod +x "$APP/scripts/"*.sh "$APP/macos/bin/"*
# update.sh für Einstellungen -> Über -> Update (über Umbenennen ersetzen: ein laufendes Update überschreibt sich so nicht selbst)
if [[ -f ../update.sh ]]; then install -m 755 ../update.sh "$APP/update.sh.new" && mv -f "$APP/update.sh.new" "$APP/update.sh"; fi

# ---- App-Paket ----
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cat > "$BUNDLE/Contents/MacOS/freenotes" <<LAUNCH
#!/bin/sh
export PATH="/opt/homebrew/bin:/usr/local/bin:\$PATH"
exec "$VPY" "$APP/app.py" "\$@"
LAUNCH
chmod +x "$BUNDLE/Contents/MacOS/freenotes"
cat > "$BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Freie Haftnotizen</string>
    <key>CFBundleDisplayName</key><string>Freie Haftnotizen</string>
    <key>CFBundleIdentifier</key><string>org.chesi.freenotes-qt</string>
    <key>CFBundleExecutable</key><string>freenotes</string>
    <key>CFBundleIconFile</key><string>freenotes</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Symbol (.icns) aus der SVG erzeugen; wenn das scheitert, gibt es eben das Standardsymbol
ICONSET="$(mktemp -d)/freenotes.iconset"
if QT_QPA_PLATFORM=offscreen "$VPY" - "$APP/org.chesi.freenotes.svg" "$ICONSET" <<'PYICON' 2>/dev/null; then
import sys, os
from PySide6.QtGui import QGuiApplication, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer
app = QGuiApplication([])
r = QSvgRenderer(sys.argv[1]); os.makedirs(sys.argv[2])
for base in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        n = base * scale
        img = QImage(n, n, QImage.Format.Format_ARGB32); img.fill(0)
        p = QPainter(img); r.render(p); p.end()
        img.save(os.path.join(sys.argv[2], "icon_%dx%d%s.png" % (base, base, "" if scale == 1 else "@2x")))
PYICON
    iconutil -c icns "$ICONSET" -o "$BUNDLE/Contents/Resources/freenotes.icns" 2>/dev/null || true
fi
touch "$BUNDLE"

if [[ "${1:-}" == "--autostart" ]]; then
    mkdir -p "$(dirname "$AGENT")"
    cat > "$AGENT" <<AGENTPLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>org.chesi.freenotes-qt</string>
    <key>ProgramArguments</key><array><string>$BUNDLE/Contents/MacOS/freenotes</string></array>
    <key>RunAtLoad</key><true/>
</dict>
</plist>
AGENTPLIST
    echo "Autostart eingerichtet (wirkt ab der nächsten Anmeldung)."
fi

if [[ "$WAS_RUNNING" == "1" ]]; then
    open "$BUNDLE" && echo "Die App wurde neu gestartet."
fi
echo "Fertig. Start: Ordner 'Programme' im Benutzerordner (~/Applications) -> 'Freie Haftnotizen', oder: open \"$BUNDLE\""
echo "Notizen: ~/.local/share/freenotes-qt  |  Symbol in der Menüleiste: Klick = ein-/ausblenden, Rechtsklick = Menü"
echo "Beim ersten Start fragt macOS evtl. nach Zugriff auf Ordner (für Datei-Links) - bitte erlauben."
