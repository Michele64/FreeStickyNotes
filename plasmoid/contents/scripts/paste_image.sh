#!/bin/sh
# Free Sticky Notes 1.18.5 - legt ein Bild aus der Zwischenablage im Bilderordner ab.
# Aufruf:  paste_image.sh <Bilderordner> <Dateiname-ohne-Endung>
# Ausgabe: "OK <Dateiname>"  |  "NOIMG" (kein Bild in der Zwischenablage)  |  "NOTOOL" (weder wl-paste noch xclip)  |  "ERR ..."
DIR="$1"
BASE="$2"
[ -n "$DIR" ] && [ -n "$BASE" ] || { echo "ERR Argumente"; exit 1; }
mkdir -p "$DIR" || { echo "ERR mkdir"; exit 1; }

pick() { grep -m1 -E '^image/(png|jpeg|gif|webp|bmp)$'; }
ext_of() { case "$1" in image/jpeg) echo jpg ;; *) echo "${1#image/}" ;; esac; }

# macOS: Bild (PNG) aus der Zwischenablage über AppleScript lesen (Ausgabe: «data PNGf8950...» in Hex)
if [ "$(uname)" = "Darwin" ]; then
    HEX=$(osascript -e 'try' -e 'return (the clipboard as «class PNGf»)' -e 'on error' -e 'return ""' -e 'end try' 2>/dev/null)
    case "$HEX" in *PNGf*) ;; *) echo NOIMG; exit 0 ;; esac
    HEX=${HEX#*PNGf}
    HEX=${HEX%%[!0-9A-Fa-f]*}
    F="$BASE.png"
    if [ -n "$HEX" ] && printf %s "$HEX" | xxd -r -p > "$DIR/$F" 2>/dev/null && [ -s "$DIR/$F" ]; then
        echo "OK $F"
    else
        rm -f "$DIR/$F"; echo NOIMG
    fi
    exit 0
fi

if command -v wl-paste >/dev/null 2>&1 && [ -n "$WAYLAND_DISPLAY" ]; then
    T=$(timeout 3 wl-paste --list-types 2>/dev/null | pick)
    [ -n "$T" ] || { echo NOIMG; exit 0; }
    F="$BASE.$(ext_of "$T")"
    if timeout 5 wl-paste -t "$T" > "$DIR/$F" 2>/dev/null && [ -s "$DIR/$F" ]; then
        echo "OK $F"
    else
        rm -f "$DIR/$F"; echo NOIMG
    fi
    exit 0
fi

if command -v xclip >/dev/null 2>&1; then
    T=$(timeout 3 xclip -selection clipboard -t TARGETS -o 2>/dev/null | pick)
    [ -n "$T" ] || { echo NOIMG; exit 0; }
    F="$BASE.$(ext_of "$T")"
    if timeout 5 xclip -selection clipboard -t "$T" -o > "$DIR/$F" 2>/dev/null && [ -s "$DIR/$F" ]; then
        echo "OK $F"
    else
        rm -f "$DIR/$F"; echo NOIMG
    fi
    exit 0
fi

echo NOTOOL
