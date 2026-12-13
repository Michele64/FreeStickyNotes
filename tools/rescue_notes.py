#!/usr/bin/env python3
"""Free Sticky Notes 1.18.5 - Notizen aus alten Plasma-Konfigurationen retten.

Sucht in ~/.config/*appletsrc* (auch Sicherungskopien) nach gespeicherten Notizen (notesData=...)
und schreibt den besten Fund nach ~/.local/share/freenotes/notes.json. Beim nächsten Start der
Widget-Instanz mit leerer Konfiguration werden die Notizen von dort wiederhergestellt.

  python3 rescue_notes.py            # nur anzeigen, was gefunden wurde
  python3 rescue_notes.py --write    # besten Fund (meiste Notizen, dann neueste Datei) schreiben
"""
import glob
import json
import os
import sys
import time

HOME = os.path.expanduser("~")


def unescape(v):
    out, i = [], 0
    while i < len(v):
        c = v[i]
        if c == "\\" and i + 1 < len(v):
            n = v[i + 1]
            out.append({"\\": "\\", "n": "\n", "t": "\t", "r": "\r", "s": " "}.get(n, "\\" + n))
            i += 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def candidates():
    files = set(glob.glob(os.path.join(HOME, ".config", "*appletsrc*")))
    files |= set(glob.glob(os.path.join(HOME, ".config", "plasma*", "*")))
    for f in sorted(files):
        if not os.path.isfile(f):
            continue
        try:
            with open(f, encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    if line.startswith("notesData="):
                        raw = line[len("notesData="):].rstrip("\n")
                        for text in (unescape(raw), raw):
                            try:
                                data = json.loads(text)
                            except ValueError:
                                continue
                            if isinstance(data, list) and data:
                                yield f, os.path.getmtime(f), data
                                break
        except OSError:
            pass


def main():
    found = list(candidates())
    if not found:
        print("Keine gespeicherten Notizen gefunden.")
        return 1
    for f, mt, data in found:
        print("%s (%s): %d Notiz(en), %d Zeichen" % (
            f, time.strftime("%Y-%m-%d %H:%M", time.localtime(mt)), len(data),
            sum(len(n.get("text", "")) for n in data)))
    best = max(found, key=lambda x: (len(x[2]), x[1]))
    if "--write" in sys.argv:
        d = os.path.join(HOME, ".local", "share", "freenotes")
        os.makedirs(d, exist_ok=True)
        target = os.path.join(d, "notes.json")
        with open(target, "w", encoding="utf-8") as fh:
            json.dump(best[2], fh, ensure_ascii=False)
        print("Geschrieben: %s (aus %s)" % (target, best[0]))
    else:
        print("Mit --write nach ~/.local/share/freenotes/notes.json schreiben.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
