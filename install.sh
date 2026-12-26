#!/usr/bin/env bash
# Free Sticky Notes 1.45.10 - Installation für KDE Plasma 6
# Aufruf:  ./install.sh                 installieren/aktualisieren und Plasma-Shell neu starten
#          ./install.sh --no-restart    ohne Neustart der Plasma-Shell
#          ./install.sh --remove        deinstallieren (entfernt auch das Widget aus Panel/Systemabschnitt!)
set -euo pipefail
cd "$(dirname "$0")"
ID="org.chesi.freenotes"
CFG="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"

restart_plasmashell() {
    echo "Starte Plasma-Shell neu (unabhängig vom Terminal) ..."
    if systemctl --user cat plasma-plasmashell.service >/dev/null 2>&1; then
        timeout 25 systemctl --user restart plasma-plasmashell.service || echo "Hinweis: systemctl meldet nach 25 s noch kein Ende – Plasma startet ggf. gleich selbst neu."
    else
        timeout 10 kquitapp6 plasmashell >/dev/null 2>&1 || true
        sleep 1
        setsid nohup plasmashell >/dev/null 2>&1 < /dev/null &
        disown || true
    fi
}

if ! command -v kpackagetool6 >/dev/null; then
    echo "kpackagetool6 nicht gefunden (Paket plasma-framework / kf6-kpackage installieren)." >&2
    exit 1
fi

if [[ "${1:-}" == "--remove" ]]; then
    kpackagetool6 -t Plasma/Applet -r "$ID"
    rm -f "$HOME/.local/share/icons/hicolor/scalable/apps/org.chesi.freenotes.svg"
    kpackagetool6 -t Plasma/Applet --generate-index >/dev/null 2>&1 || true
    echo "Entfernt."
    exit 0
fi

# Programmsymbol (gelbe Haftnotiz mit roter Nadel) im Benutzer-Icon-Theme ablegen
ICONDIR="$HOME/.local/share/icons/hicolor/scalable/apps"
mkdir -p "$ICONDIR"
cp -f icons/org.chesi.freenotes.svg "$ICONDIR/"
gtk-update-icon-cache -q -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true

# Sicherheitskopie der Plasma-Widget-Konfiguration (enthält die Notizen)
if [[ -f "$CFG" ]]; then
    cp -f "$CFG" "$CFG.freenotes-backup-$(date +%Y%m%d-%H%M%S)"
fi

# WICHTIG: Das Paket NICHT vorher entfernen - Plasma löscht sonst die Widget-Instanz samt Notizen.
if kpackagetool6 -t Plasma/Applet -l 2>/dev/null | grep -q "$ID"; then
    kpackagetool6 -t Plasma/Applet -u plasmoid
else
    kpackagetool6 -t Plasma/Applet -i plasmoid
fi
chmod +x "$HOME/.local/share/plasma/plasmoids/$ID/contents/scripts/"*.sh 2>/dev/null || true
# update.sh für die Update-Schaltfläche in den Widget-Einstellungen (über Umbenennen ersetzen: ein laufendes Update überschreibt sich so nicht selbst)
if [[ -f update.sh ]]; then
    U="$HOME/.local/share/plasma/plasmoids/$ID/contents/scripts/update.sh"
    install -m 755 update.sh "$U.new" && mv -f "$U.new" "$U"
fi
kpackagetool6 -t Plasma/Applet --generate-index >/dev/null 2>&1 || true

if [[ "${1:-}" != "--no-restart" ]]; then
    restart_plasmashell
fi

echo "Fertig."
echo "Notizen werden zusätzlich in ~/.local/share/freenotes/notes.json gesichert."
echo "Systemabschnitt konfigurieren -> Einträge -> Freie Haftnotizen -> Immer anzeigen"
