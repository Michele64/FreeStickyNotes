#!/bin/sh
# Druckt "true", wenn an einem Zeigegeraet "Natuerliches Scrollen" aktiv ist, sonst "false".
# Ground Truth unter X11 ist die libinput-Property (per xinput abgefragt), nicht die
# KDE-Konfigurationsdatei (die kann fehlen, obwohl die Umkehrung aktiv ist).
# Unter Wayland/ohne xinput ist die Umkehrung fuer Apps unsichtbar -> false.
[ "${XDG_SESSION_TYPE:-}" = "x11" ] || { echo false; exit 0; }
command -v xinput >/dev/null 2>&1 || { echo false; exit 0; }
for id in $(xinput list --short 2>/dev/null | sed -n 's/.*id=\([0-9][0-9]*\).*/\1/p'); do
    if xinput list-props "$id" 2>/dev/null | grep -qE 'Natural Scrolling Enabled \([0-9]+\):[[:space:]]+1[[:space:]]*$'; then
        echo true
        exit 0
    fi
done
echo false
