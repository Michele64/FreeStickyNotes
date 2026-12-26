#!/usr/bin/env bash
# Free Sticky Notes (Qt) 1.45.10 - Installation für Xfce, GNOME, KDE und andere Desktops (ohne root)
# Aufruf:  ./install.sh               installieren/aktualisieren
#          ./install.sh --autostart   zusätzlich beim Anmelden starten
#          ./install.sh --remove      deinstallieren (Notizen in ~/.local/share/freenotes-qt bleiben erhalten)
set -euo pipefail
cd "$(dirname "$0")"
APP="$HOME/.local/share/freenotes-qt-app"
BIN="$HOME/.local/bin"
ICONS="$HOME/.local/share/icons/hicolor/scalable/apps"
DESK="$HOME/.local/share/applications"
AUTO="$HOME/.config/autostart"

if [[ "${1:-}" == "--remove" ]]; then
    rm -rf "$APP" "$BIN/freenotes-qt" "$ICONS/org.chesi.freenotes.svg" "$DESK/org.chesi.freenotes-qt.desktop" "$AUTO/org.chesi.freenotes-qt.desktop"
    echo "Entfernt. Notizen und Einstellungen bleiben in ~/.local/share/freenotes-qt erhalten."
    exit 0
fi

PY=python3
need='import PySide6.QtCore, PySide6.QtGui, PySide6.QtQml, PySide6.QtQuick, PySide6.QtWidgets, PySide6.QtMultimedia, mutagen'
if [[ -x "$APP/venv/bin/python" ]]; then
    if "$APP/venv/bin/python" -c "$need" 2>/dev/null; then
        PY="$APP/venv/bin/python"                   # eigene Umgebung von einer früheren Installation
    else
        echo "Python-Umgebung unvollständig - installiere fehlende Pakete nach (einmalig, braucht Internet) ..."
        "$APP/venv/bin/pip" install --quiet --upgrade pip PySide6 mutagen
        PY="$APP/venv/bin/python"
    fi
elif $PY -c "$need" 2>/dev/null; then
    :                                               # PySide6 und mutagen sind im System vorhanden
else
    echo "PySide6/mutagen fehlen - lege eine eigene Python-Umgebung an (einmalig, braucht Internet) ..."
    $PY -m venv "$APP/venv" || { echo "python3-venv fehlt (sudo apt install python3-venv)" >&2; exit 1; }
    "$APP/venv/bin/pip" install --quiet --upgrade pip PySide6 mutagen
    PY="$APP/venv/bin/python"
fi

# Läuft die App gerade (Update)? Dann sauber beenden und nach der Installation neu starten
WAS_RUNNING=0
if pgrep -u "$(id -u)" -f -- "$APP/app.py" >/dev/null 2>&1; then
    WAS_RUNNING=1
    echo "Die laufende App wird beendet (Update) ..."
    pkill -u "$(id -u)" -TERM -f -- "$APP/app.py" || true
    for _ in $(seq 1 50); do
        pgrep -u "$(id -u)" -f -- "$APP/app.py" >/dev/null 2>&1 || break
        sleep 0.1
    done
    pkill -u "$(id -u)" -KILL -f -- "$APP/app.py" 2>/dev/null || true       # falls sie nicht reagiert hat
fi

mkdir -p "$APP" "$BIN" "$ICONS" "$DESK"
rm -rf "$APP/qml" "$APP/scripts" "$APP/translate"
cp -r app.py qml scripts "$APP/"
cp -r ../translate "$APP/translate"
rm -rf "$APP/translate/build_translations.py" "$APP/translate/extra_langs.py" "$APP/translate/__pycache__" "$APP/translate/template.pot"
cp ../icons/org.chesi.freenotes.svg "$APP/" && cp ../icons/org.chesi.freenotes.svg "$ICONS/"
chmod +x "$APP/scripts/"*.sh
# update.sh für Einstellungen -> Über -> Update (über Umbenennen ersetzen: ein laufendes Update überschreibt sich so nicht selbst)
if [[ -f ../update.sh ]]; then install -m 755 ../update.sh "$APP/update.sh.new" && mv -f "$APP/update.sh.new" "$APP/update.sh"; fi

cat > "$BIN/freenotes-qt" <<LAUNCH
#!/bin/sh
exec "$PY" "$APP/app.py" "\$@"
LAUNCH
chmod +x "$BIN/freenotes-qt"

cat > "$DESK/org.chesi.freenotes-qt.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Free Sticky Notes
Name[de]=Freie Haftnotizen
Name[da]=Frie klistermærker
Name[it]=Note adesive libere
Name[fr]=Notes libres
Name[es]=Notas adhesivas libres
Name[pt_BR]=Notas adesivas livres
Name[nl]=Vrije plaknotities
Name[pl]=Wolne karteczki
Name[ja]=フリー付箋
Name[zh_CN]=自由便笺
Comment=Freely movable sticky notes for the desktop
Comment[de]=Frei verschiebbare Haftnotizen für den Desktop
Comment[da]=Frit flytbare klistermærker til skrivebordet
Comment[it]=Note adesive liberamente spostabili per il desktop
Comment[fr]=Notes autocollantes librement déplaçables pour le bureau
Comment[es]=Notas adhesivas que se pueden mover libremente por el escritorio
Comment[pt_BR]=Notas adesivas que podem ser movidas livremente pela área de trabalho
Comment[nl]=Vrij verplaatsbare plaknotities voor het bureaublad
Comment[pl]=Swobodnie przesuwalne karteczki samoprzylepne na pulpit
Comment[ja]=デスクトップ上で自由に動かせる付箋
Comment[zh_CN]=可在桌面上自由移动的便笺
Exec=$BIN/freenotes-qt
Icon=org.chesi.freenotes
Categories=Utility;
StartupNotify=false
DESKTOP

if [[ "${1:-}" == "--autostart" ]]; then
    mkdir -p "$AUTO"
    cp "$DESK/org.chesi.freenotes-qt.desktop" "$AUTO/"
    echo "Autostart eingerichtet."
fi

gtk-update-icon-cache -q -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
if [[ "$WAS_RUNNING" == "1" ]]; then
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}${QT_QPA_PLATFORM:-}" ]]; then
        nohup setsid "$BIN/freenotes-qt" >/dev/null 2>&1 &
        echo "Die App wurde neu gestartet."
    else
        echo "Bitte die App neu starten: freenotes-qt  (kein Bildschirm in dieser Sitzung gefunden)"
    fi
fi
echo "Fertig. Start: freenotes-qt  (oder im Anwendungsmenü: Freie Haftnotizen)"
echo "Notizen: ~/.local/share/freenotes-qt  |  Symbol im Systemabschnitt: Klick = ein-/ausblenden, Rechtsklick = Menü"
