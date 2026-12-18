#!/bin/sh
# Free Sticky Notes 1.37.29 - sucht Symboldateien des aktuellen Symbolthemas (für die Dateisymbole in Notizen).
# Aufruf:  resolve_icons.sh "name1 name2 ..."   (freedesktop-Symbolnamen)
# Ausgabe: je Name eine Zeile  name=/Pfad/zur/Datei.svg   (Namen ohne Treffer fehlen)
NAMES="$1"
theme=$(kreadconfig6 --group Icons --key Theme 2>/dev/null)
[ -z "$theme" ] && theme=$(kreadconfig5 --group Icons --key Theme 2>/dev/null)
[ -z "$theme" ] && theme=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'")
[ -z "$theme" ] && theme=breeze
roots="$HOME/.local/share/icons $HOME/.icons"
for d in $(printf '%s' "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" | tr ':' ' '); do roots="$roots $d/icons"; done
tmp=$(mktemp) || exit 0
trap 'rm -f "$tmp"' EXIT
for th in $theme breeze breeze-dark Adwaita hicolor; do
    for r in $roots; do
        [ -d "$r/$th" ] && find "$r/$th" -type f \( -name '*.svg' -o -name '*.png' \) 2>/dev/null >> "$tmp"
    done
done
lookup() {   # Name -> beste Datei (Reihenfolge: Theme, dann Größe; SVG vor PNG)
    n="$1"
    grep -F "/$n." "$tmp" > "$tmp.n" 2>/dev/null
    for th in $theme breeze breeze-dark Adwaita hicolor; do
        for sz in /16/ /16x16/ /22/ /24/ /32/ /scalable/ /48/ /64/; do
            for ext in svg png; do
                p=$(grep -F "/$th/" "$tmp.n" | grep -F "$sz" | grep -F "/$n.$ext" | head -1)
                [ -n "$p" ] && { printf '%s' "$p"; return 0; }
            done
        done
    done
    return 1
}
for n in $NAMES; do
    case "$n" in
        application-epub+zip) chain="$n x-office-document text-x-generic" ;;
        text-x-script) chain="$n text-x-generic" ;;
        application-octet-stream) chain="$n unknown text-x-generic" ;;
        *) chain="$n text-x-generic" ;;
    esac
    for c in $chain; do
        p=$(lookup "$c") && { printf '%s=%s\n' "$n" "$p"; break; }
    done
done
rm -f "$tmp.n"
