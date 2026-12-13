#!/bin/sh
# Free Sticky Notes 1.18.5 - liest die Fensterpositionen der Notizen über ein kurzes KWin-Skript.
# Ausgabe (stdout): eine Zeile "FSNPOS id,x,y,w,h;..." oder "ERR ..."
DIR=$(cd "$(dirname "$0")" && pwd)
JS="$DIR/kwin_positions.js"
NAME=freenotes_positions
KW="org.kde.KWin /Scripting org.kde.kwin.Scripting"

command -v busctl >/dev/null 2>&1 || { echo "ERR busctl fehlt"; exit 1; }
[ -r "$JS" ] || { echo "ERR Skript fehlt"; exit 1; }

# $1 = Sollpositionen gepinnter Notizen ("id,x,y;id,x,y"); sie werden dem KWin-Skript vorangestellt
PINS=$(printf %s "$1" | tr -cd 'a-z0-9,;-')
TMP=$(mktemp /tmp/fsn_pos_XXXXXX.js 2>/dev/null) || TMP="$JS"
if [ "$TMP" != "$JS" ]; then
    trap 'rm -f "$TMP"' EXIT
    { printf 'var FSN_PINS = "%s";\n' "$PINS"; cat "$JS"; } > "$TMP"
    JS="$TMP"
fi

busctl --user call $KW unloadScript s "$NAME" >/dev/null 2>&1
busctl --user call $KW loadScript ss "$JS" "$NAME" >/dev/null 2>&1 || { echo "ERR loadScript"; exit 1; }
busctl --user call $KW start >/dev/null 2>&1 || { echo "ERR start"; exit 1; }
sleep 0.4
busctl --user call $KW unloadScript s "$NAME" >/dev/null 2>&1
[ "$TMP" != "$DIR/kwin_positions.js" ] && rm -f "$TMP"

LINE=$(journalctl -b -o cat --no-pager --since "-10 seconds" 2>/dev/null | grep -a -o 'FSNPOS.*' | tail -n 1)
if [ -n "$LINE" ]; then
    echo "$LINE"
else
    echo "ERR keine Ausgabe im Journal"
    exit 2
fi
