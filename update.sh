#!/usr/bin/env bash
# update.sh - lokale Installation von Free Sticky Notes aktualisieren (Linux, macOS)
#
# Holt den neuesten Stand aus dem Git-Repository (git pull) und installiert Plasmoid und/oder Qt-App neu,
# aber nur, was auf diesem Rechner schon installiert ist und dessen Version sich geändert hat.
# Windows: install_win.bat im Ordner qt\ erneut ausführen.
#
# Aufruf:  ./update.sh                 alles Installierte aktualisieren
#          ./update.sh plasmoid|qt     nur eines von beiden
#          ./update.sh --check         nur Versionen anzeigen (installiert / Repository), nichts ändern
#          ./update.sh --force         auch bei gleicher Version neu installieren
#          ./update.sh --no-pull       ohne git pull (z. B. entpacktes ZIP statt Git-Checkout)
#          ./update.sh --no-restart    Plasma-Shell nach der Plasmoid-Installation nicht neu starten
set -euo pipefail
cd "$(dirname "$0")"

WHAT=all; CHECK=0; FORCE=0; PULL=1; RESTART=1
for a in "$@"; do
    case "$a" in
        plasmoid|qt|all) WHAT="$a" ;;
        --check) CHECK=1 ;;
        --force) FORCE=1 ;;
        --no-pull) PULL=0 ;;
        --no-restart) RESTART=0 ;;
        -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "Unbekannte Option: $a" >&2; exit 1 ;;
    esac
done

ID="org.chesi.freenotes"
PLASMOID_DIR="$HOME/.local/share/plasma/plasmoids/$ID"
QT_APP="$HOME/.local/share/freenotes-qt-app"

repo_plasmoid() { python3 -c "import json;print(json.load(open('plasmoid/metadata.json'))['KPlugin']['Version'])"; }
repo_qt()       { sed -n 's/^APP_VERSION *= *"\(.*\)"/\1/p' qt/app.py | head -1; }
inst_plasmoid() {
    [[ -f "$PLASMOID_DIR/metadata.json" ]] || return 0
    python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['KPlugin']['Version'])" "$PLASMOID_DIR/metadata.json" 2>/dev/null || true
}
inst_qt() {
    local f
    for f in "$QT_APP/app.py"; do
        if [[ -f "$f" ]]; then sed -n 's/^APP_VERSION *= *"\(.*\)"/\1/p' "$f" | head -1; return 0; fi
    done
}

TOTAL=4; N=0
step() { N=$((N+1)); echo; echo "[$N/$TOTAL] $1"; }

step "Git-Stand holen"
if [[ $PULL -eq 1 && $CHECK -eq 0 ]]; then
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git remote get-url origin >/dev/null 2>&1; then
        if ! git diff --quiet || ! git diff --cached --quiet; then
            echo "Lokale Änderungen vorhanden - git pull übersprungen (erst committen oder stashen)."
        else
            git pull --ff-only
        fi
    else
        echo "Kein Git-Checkout mit Remote 'origin' - git pull übersprungen."
    fi
else
    echo "übersprungen"
fi

step "Versionen vergleichen"
PR=$(repo_plasmoid); QR=$(repo_qt); PI=$(inst_plasmoid); QI=$(inst_qt)
printf '  %-10s installiert: %-10s Repository: %s\n' "Plasmoid" "${PI:--}" "$PR"
printf '  %-10s installiert: %-10s Repository: %s\n' "Qt-App" "${QI:--}" "$QR"
if [[ $CHECK -eq 1 ]]; then echo; echo "Nur Prüfung - nichts geändert."; exit 0; fi

DO_P=0; DO_Q=0
if [[ "$WHAT" != "qt" && ( -n "$PI" || "$WHAT" == "plasmoid" ) ]]; then
    if [[ "$PI" != "$PR" || $FORCE -eq 1 ]]; then DO_P=1; fi
fi
if [[ "$WHAT" != "plasmoid" && ( -n "$QI" || "$WHAT" == "qt" ) ]]; then
    if [[ "$QI" != "$QR" || $FORCE -eq 1 ]]; then DO_Q=1; fi
fi

step "Plasmoid"
if [[ $DO_P -eq 1 ]]; then
    if [[ $RESTART -eq 1 ]]; then ./install.sh; else ./install.sh --no-restart; fi
else
    echo "nichts zu tun"
fi

step "Qt-App"
if [[ $DO_Q -eq 1 ]]; then
    if [[ "$(uname)" == "Darwin" ]]; then ( cd qt && bash install_mac.sh ); else ( cd qt && ./install.sh ); fi
else
    echo "nichts zu tun"
fi

echo
if [[ $DO_P -eq 0 && $DO_Q -eq 0 ]]; then
    echo "Alles aktuell. (Nicht installiert? Dann: ./install.sh bzw. cd qt && ./install.sh; mit --force neu installieren.)"
else
    echo "Update fertig."
fi
