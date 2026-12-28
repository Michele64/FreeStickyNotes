#!/usr/bin/env bash
# Free Sticky Notes (Qt) 1.47.5 - Installation für Xfce, GNOME, KDE, Puppy Linux und andere Desktops
# Aufruf:  ./install.sh               installieren/aktualisieren
#          ./install.sh --autostart   zusätzlich beim Anmelden starten
#          ./install.sh --remove      deinstallieren (Notizen in ~/.local/share/freenotes-qt bleiben erhalten)
#
# Puppy Linux läuft als root und kennt kein XDG: dort wird nach /usr/local installiert und der
# Autostart liegt in ~/Startup (nicht ~/.config/autostart). Alle anderen Systeme wie bisher in den
# Benutzerordner (~/.local). Test: FSN_PUPPY=1 erzwingt den Puppy-Weg.
set -euo pipefail
cd "$(dirname "$0")"

PUPPY=0
if [[ -n "${FSN_PUPPY:-}" && "${FSN_PUPPY}" != "0" ]] \
   || [[ -f /etc/rc.d/PUPSTATE || -f /etc/DISTRO_SPECS || -e /etc/puppy ]]; then
    PUPPY=1
fi
PREFIX="$HOME/.local"
if [[ $PUPPY -eq 1 && -w /usr/local ]]; then
    PREFIX=/usr/local                               # /usr/local/bin liegt bei Puppy im PATH, ~/.local/bin nicht
fi
if [[ $PUPPY -eq 1 ]]; then
    APP="$PREFIX/apps/freenotes-qt"                 # ein Ordner wie bei den mitgelieferten Puppy-Programmen
else
    APP="$HOME/.local/share/freenotes-qt-app"
fi
BIN="$PREFIX/bin"
ICONS="$PREFIX/share/icons/hicolor/scalable/apps"
DESK="$PREFIX/share/applications"
if [[ $PUPPY -eq 1 ]]; then AUTO="$HOME/Startup"; else AUTO="$HOME/.config/autostart"; fi

menu_refresh() {                                    # Puppy: JWM-Menü neu erzeugen, sonst fehlt der neue Eintrag
    [[ $PUPPY -eq 1 ]] || return 0
    if command -v fixmenus >/dev/null 2>&1; then fixmenus >/dev/null 2>&1 || true; fi
    if command -v jwm >/dev/null 2>&1; then jwm -restart >/dev/null 2>&1 || true; fi
}

if [[ "${1:-}" == "--remove" ]]; then
    rm -rf "$APP" "$BIN/freenotes-qt" "$DESK/org.chesi.freenotes-qt.desktop"
    rm -f "$ICONS/org.chesi.freenotes.svg" "$PREFIX/share/icons/hicolor/48x48/apps/org.chesi.freenotes.png"
    rm -f "$AUTO/org.chesi.freenotes-qt.desktop" "$AUTO/freenotes-qt"
    rm -f /usr/local/lib/X11/pixmaps/org.chesi.freenotes.png 2>/dev/null || true
    menu_refresh
    echo "Entfernt. Notizen und Einstellungen bleiben in ~/.local/share/freenotes-qt erhalten."
    exit 0
fi

echo "Installationsziel: $APP"

# ---------- Python-Umgebung (PySide6 + mutagen) ----------
PY=python3
PYENV=""                                            # PYTHONPATH, wenn die Pakete ohne venv in $APP/pylibs liegen
need='import PySide6.QtCore, PySide6.QtGui, PySide6.QtQml, PySide6.QtQuick, PySide6.QtWidgets, PySide6.QtMultimedia, mutagen'

has_modules() {                                     # has_modules <python> [pythonpath]
    if [[ -n "${2:-}" ]]; then
        PYTHONPATH="$2" "$1" -c "$need" 2>/dev/null
    else
        "$1" -c "$need" 2>/dev/null
    fi
}

ge_version() {                                      # ge_version 2.28 "$glibc" -> 0, wenn die Version >= 2.28 ist
    awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, "."); split(b, y, "."); for (i = 1; i <= 2; ++i) { if (y[i] + 0 > x[i] + 0) exit 0; if (y[i] + 0 < x[i] + 0) exit 1 } exit 0 }'
}

python_hints() {
    if [[ $PUPPY -eq 1 ]]; then
        echo "  Debian-Basis (z. B. BookwormPup64):  apt update && apt install python3-pip python3-venv" >&2
        echo "  Slackware-Basis (z. B. Slacko64):    python3-pip über PPM/PkgGet nachinstallieren" >&2
    else
        echo "  Debian/Ubuntu:  sudo apt install python3-venv python3-pip" >&2
        echo "  Fedora:         sudo dnf install python3-pip python3-virtualenv" >&2
        echo "  Arch:           sudo pacman -S python-pip python-virtualenv" >&2
    fi
}

check_python_base() {                               # passt der Rechner zu den PySide6-Paketen?
    python3 - <<'PY' || exit 1
import sys
if sys.version_info < (3, 10):
    sys.exit("Python %d.%d ist zu alt - die Qt-Version braucht Python 3.10 oder neuer." % sys.version_info[:2])
PY
    case "$(uname -m)" in
        x86_64|aarch64|armv7l) ;;
        *) echo "Für $(uname -m) gibt es keine PySide6-Pakete - die Qt-Version läuft dort nicht." >&2; exit 1 ;;
    esac
    local glibc
    glibc=$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}') || glibc=""
    if [[ -n "$glibc" ]] && ! ge_version 2.28 "$glibc"; then
        echo "glibc $glibc ist zu alt für die PySide6-Pakete (nötig: 2.28 oder neuer)." >&2
        echo "Das betrifft alte Puppy-Versionen (Tahrpup, Xenialpup, 32-Bit) - ab Debian 10 / BookwormPup64 geht es." >&2
        exit 1
    fi
}

download_get_pip() {                               # offizieller pip-Bootstrap, nur bei fehlendem pip
    local target="$1"
    python3 - "$target" <<'PY'
import sys, urllib.request
with urllib.request.urlopen("https://bootstrap.pypa.io/get-pip.py", timeout=120) as response:
    data = response.read()
with open(sys.argv[1], "wb") as out:
    out.write(data)
PY
    [[ -s "$target" ]]
}

install_venv_packages() {
    if ! "$APP/venv/bin/python" -m pip install --quiet --upgrade pip PySide6 mutagen; then
        echo "PySide6/mutagen konnten nicht installiert werden." >&2
        return 1
    fi
    PY="$APP/venv/bin/python"
}

bootstrap_pip() {
    local tmp
    tmp=$(mktemp -d)
    if ! download_get_pip "$tmp/get-pip.py"; then
        rm -rf "$tmp"
        echo "get-pip.py konnte nicht von https://bootstrap.pypa.io/get-pip.py geladen werden." >&2
        return 1
    fi
    if ! "$APP/venv/bin/python" "$tmp/get-pip.py" >/dev/null; then
        rm -rf "$tmp"
        echo "pip-Bootstrap mit get-pip.py fehlgeschlagen." >&2
        return 1
    fi
    rm -rf "$tmp"
}

new_python_env() {
    check_python_base
    echo "PySide6/mutagen fehlen - lege eine eigene Python-Umgebung an (einmalig, braucht Internet, ca. 300 MB) ..."
    if python3 -m venv "$APP/venv" >/dev/null 2>&1 && [[ -x "$APP/venv/bin/pip" ]]; then
        install_venv_packages || return 1
        return 0
    fi
    rm -rf "$APP/venv"
    if python3 -m pip --version >/dev/null 2>&1; then
        echo "venv/ensurepip fehlt auf diesem System - lege die Pakete stattdessen nach $APP/pylibs ..."
        if python3 -m pip install --quiet --upgrade --target "$APP/pylibs" PySide6 mutagen; then
            PY=python3
            PYENV="$APP/pylibs"
            return 0
        fi
        echo "Das vorhandene pip konnte PySide6/mutagen nicht installieren." >&2
        python_hints
        exit 1
    fi
    echo "pip/ensurepip fehlt - lege eine venv ohne pip an und bootstrappe pip mit get-pip.py ..."
    if ! python3 -m venv --without-pip "$APP/venv" >/dev/null 2>&1; then
        rm -rf "$APP/venv"
        echo "Das venv-Modul fehlt oder ist nicht nutzbar." >&2
        python_hints
        exit 1
    fi
    if ! bootstrap_pip; then
        rm -rf "$APP/venv"
        python_hints
        exit 1
    fi
    install_venv_packages || return 1
    return 0
}

if [[ -x "$APP/venv/bin/python" ]] && has_modules "$APP/venv/bin/python"; then
    PY="$APP/venv/bin/python"                       # eigene Umgebung von einer früheren Installation
elif [[ -d "$APP/pylibs/PySide6" ]] && has_modules python3 "$APP/pylibs"; then
    PY=python3; PYENV="$APP/pylibs"                 # Umgebung ohne venv (Puppy/Slacko ohne ensurepip)
elif has_modules python3; then
    :                                               # PySide6 und mutagen sind im System vorhanden
elif [[ -x "$APP/venv/bin/python" && -x "$APP/venv/bin/pip" ]]; then
    echo "Python-Umgebung unvollständig - installiere fehlende Pakete nach (einmalig, braucht Internet) ..."
    "$APP/venv/bin/pip" install --quiet --upgrade pip PySide6 mutagen
    PY="$APP/venv/bin/python"
    has_modules "$PY" || new_python_env
elif [[ -d "$APP/pylibs" ]] && python3 -m pip --version >/dev/null 2>&1; then
    echo "Python-Pakete unvollständig - ergänze sie in $APP/pylibs (einmalig, braucht Internet) ..."
    python3 -m pip install --quiet --upgrade --target "$APP/pylibs" PySide6 mutagen
    PY=python3; PYENV="$APP/pylibs"
    has_modules "$PY" "$PYENV" || new_python_env
else
    new_python_env
fi
has_modules "$PY" "$PYENV" || { echo "PySide6 ist nicht nutzbar - bitte die Hinweise oben prüfen." >&2; exit 1; }

# Qt braucht Bibliotheken, die ein schlankes Puppy nicht immer mitbringt (allen voran libxcb-cursor für das
# xcb-Plugin). Fehlt eine, bricht der Start mit „Could not load the Qt platform plugin xcb“ ab.
LIB_ORDER=(libxcb-cursor.so.0 libxkbcommon-x11.so.0 libGL.so.1 libEGL.so.1 libfontconfig.so.1 libdbus-1.so.3)
declare -A LIB_PKG=(
    [libxcb-cursor.so.0]=libxcb-cursor0
    [libxkbcommon-x11.so.0]=libxkbcommon-x11-0
    [libGL.so.1]=libgl1
    [libEGL.so.1]=libegl1
    [libfontconfig.so.1]=libfontconfig1
    [libdbus-1.so.3]=libdbus-1-3
)
MISSING_LIBS=()
MISSING_PKGS=()

find_missing_libs() {                               # füllt MISSING_LIBS/MISSING_PKGS neu
    MISSING_LIBS=()
    MISSING_PKGS=()
    local ldc libs lib
    ldc=$(command -v ldconfig 2>/dev/null || true)
    [[ -n "$ldc" ]] || ldc=/sbin/ldconfig
    libs=$(LC_ALL=C "$ldc" -p 2>/dev/null || true)
    [[ -n "$libs" ]] || return 0                    # ohne lesbare Bibliotheksliste nicht raten
    for lib in "${LIB_ORDER[@]}"; do
        if [[ "$libs" != *"$lib"* ]]; then
            MISSING_LIBS+=("$lib")
            MISSING_PKGS+=("${LIB_PKG[$lib]}")
        fi
    done
}

apt_cmd() {                                         # apt/apt-get, leer wenn es keins gibt
    command -v apt 2>/dev/null || command -v apt-get 2>/dev/null || true
}

libs_hint() {                                       # wie man die fehlenden Bibliotheken nachinstalliert
    local apt
    apt=$(apt_cmd)
    if [[ -n "$apt" ]]; then
        echo "  Mit Paketmanager:  $apt update && $apt install ${MISSING_PKGS[*]}"
    fi
    if [[ $PUPPY -eq 1 ]]; then
        echo "  In Puppy auch:     Menü → Setup → Puppy Package Manager, dort „${MISSING_PKGS[*]}“ suchen"
        echo "  Slackware-Basis:   Paketnamen heißen dort xcb-util-cursor, libxkbcommon, mesa"
    fi
    if [[ " ${MISSING_LIBS[*]} " == *" libxcb-cursor.so.0 "* ]]; then
        echo "  Ohne Paketmanager: das .deb von Debian (Paket libxcb-cursor0,"
        echo "                     ftp.debian.org/debian/pool/main/x/xcb-util-cursor/) mit"
        echo "                     dpkg-deb -x entpacken und die .so nach /usr/lib/x86_64-linux-gnu kopieren"
    fi
}

puppy_libs() {                                      # prüfen und – im Terminal – gleich nachinstallieren
    local apt antwort
    find_missing_libs
    [[ ${#MISSING_LIBS[@]} -gt 0 ]] || return 0
    echo
    echo "Es fehlen Qt-Bibliotheken: ${MISSING_LIBS[*]}"
    apt=$(apt_cmd)
    if [[ -n "$apt" && -t 0 && -t 1 ]]; then
        printf 'Jetzt mit „%s install %s“ nachinstallieren? [j/N] ' "$apt" "${MISSING_PKGS[*]}"
        read -r antwort || antwort=""
        case "$antwort" in
            j|J|y|Y)
                if $apt update && $apt install -y "${MISSING_PKGS[@]}"; then
                    ldconfig 2>/dev/null || true
                    find_missing_libs
                    if [[ ${#MISSING_LIBS[@]} -eq 0 ]]; then
                        echo "Bibliotheken nachinstalliert."
                        return 0
                    fi
                fi
                echo "Die Nachinstallation hat nicht geklappt - bitte die Meldungen oben prüfen." >&2
                ;;
        esac
    fi
    if [[ ${#MISSING_LIBS[@]} -gt 0 ]]; then libs_hint; fi
    return 0
}

if [[ $PUPPY -eq 1 ]]; then puppy_libs; fi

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

PYPATH_LINE=""
[[ -n "$PYENV" ]] && PYPATH_LINE="PYTHONPATH=\"$PYENV\"; export PYTHONPATH"$'\n'
cat > "$BIN/freenotes-qt" <<LAUNCH
#!/bin/sh
${PYPATH_LINE}exec "$PY" "$APP/app.py" "\$@"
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

puppy_icon() {                                      # Puppy-Menü (fixmenus/JWM) zeigt PNG aus .../X11/pixmaps
    local png="$PREFIX/share/icons/hicolor/48x48/apps/org.chesi.freenotes.png" dir
    mkdir -p "$(dirname "$png")"
    if [[ ! -f "$png" ]]; then
        QT_QPA_PLATFORM=offscreen PYTHONPATH="${PYENV:-${PYTHONPATH:-}}" "$PY" - "$png" "$APP/org.chesi.freenotes.svg" >/dev/null 2>&1 <<'PY' || return 0
import sys
from PySide6.QtCore import QSize, Qt
from PySide6.QtGui import QGuiApplication, QImage, QPainter
from PySide6.QtSvg import QSvgRenderer
app = QGuiApplication([])                           # Qt braucht eine Anwendung, auch ohne Bildschirm
dst, src = sys.argv[1], sys.argv[2]
r = QSvgRenderer(src)
img = QImage(QSize(48, 48), QImage.Format.Format_ARGB32)
img.fill(Qt.GlobalColor.transparent)
p = QPainter(img)
r.render(p)
p.end()
sys.exit(0 if img.save(dst) else 1)
PY
    fi
    for dir in /usr/local/lib/X11/pixmaps "$PREFIX/share/pixmaps"; do
        if [[ -d "$dir" && -w "$dir" ]]; then cp -f "$png" "$dir/org.chesi.freenotes.png"; fi
    done
}

if [[ "${1:-}" == "--autostart" ]]; then
    mkdir -p "$AUTO"
    if [[ $PUPPY -eq 1 ]]; then                     # Puppy: Skript im Startordner ausführen
        printf '#!/bin/sh\n# Free Sticky Notes beim Start des Desktops anzeigen (Puppy-Startordner)\n%s &\n' "$BIN/freenotes-qt" > "$AUTO/freenotes-qt"
        chmod +x "$AUTO/freenotes-qt"
    else
        cp "$DESK/org.chesi.freenotes-qt.desktop" "$AUTO/"
    fi
    echo "Autostart eingerichtet."
fi

gtk-update-icon-cache -q -t "$PREFIX/share/icons/hicolor" >/dev/null 2>&1 || true
if [[ $PUPPY -eq 1 ]]; then puppy_icon; fi
menu_refresh
if [[ $WAS_RUNNING == "1" && ${#MISSING_LIBS[@]} -eq 0 ]]; then
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}${QT_QPA_PLATFORM:-}" ]]; then
        nohup setsid "$BIN/freenotes-qt" >/dev/null 2>&1 &
        echo "Die App wurde neu gestartet."
    else
        echo "Bitte die App neu starten: freenotes-qt  (kein Bildschirm in dieser Sitzung gefunden)"
    fi
fi
if [[ ${#MISSING_LIBS[@]} -gt 0 ]]; then
    echo "Installiert - die App startet aber noch nicht: es fehlen ${MISSING_LIBS[*]} (Hinweise oben)."
    echo "Nach dem Nachinstallieren genügt:  freenotes-qt"
else
    echo "Fertig. Start: freenotes-qt  (oder im Anwendungsmenü: Freie Haftnotizen)"
fi
if [[ $PUPPY -eq 1 ]]; then
    if [[ "$PREFIX" != /usr/local ]]; then
        echo "Hinweis: /usr/local ist nicht beschreibbar - installiert wurde in $HOME/.local, der Start liegt in $BIN."
    fi
    echo "Puppy Linux: JWM hat keinen Systemabschnitt - unten rechts erscheint ein kleines Symbol,"
    echo "             Klick öffnet das Menü (Neue Notiz, Einstellungen, Beenden)."
    echo "Autostart:   ./install.sh --autostart  oder im Einstellungsfenster (legt ~/Startup/freenotes-qt an)"
fi
echo "Notizen: ~/.local/share/freenotes-qt  |  Symbol im Systemabschnitt: Klick = ein-/ausblenden, Rechtsklick = Menü"
