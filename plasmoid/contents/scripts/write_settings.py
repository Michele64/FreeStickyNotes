#!/usr/bin/env python3
"""write_settings.py - spiegelt Plasmoid-Einstellungen nach settings.json (Merge, Modus 0600).

Das Plasmoid sichert seine Einstellungen zusaetzlich ausserhalb der Plasma-Konfiguration,
weil Plasma das Widget beim Update/Neustart neu anlegen kann. QML uebergibt die Werte als
base64(JSON) auf der Kommandozeile – das Passwort (syncPassword) ist bewusst NICHT dabei
(Prozessliste); ein bereits in settings.json vorhandenes Passwort bleibt beim Merge erhalten
(ergänzt wird es von nc_sync.py nach jedem Abgleich).

Aufruf:  write_settings.py <pfad-zur-settings.json> <base64(json)>
"""
import base64
import json
import os
import sys


def main(argv):
    if len(argv) < 3:
        print("usage: write_settings.py <settings.json> <base64(json)>", file=sys.stderr)
        return 2
    path, payload = argv[1], argv[2]
    try:
        new = json.loads(base64.b64decode(payload).decode("utf-8"))
        if not isinstance(new, dict):
            raise ValueError("kein JSON-Objekt")
    except Exception:
        print("ungueltige Nutzlast", file=sys.stderr)
        return 2
    try:
        with open(path, "r", encoding="utf-8") as f:
            old = json.load(f)
        if not isinstance(old, dict):
            old = {}
    except (OSError, ValueError):
        old = {}
    old.update(new)          # syncPassword und unbekannte Schluessel bleiben erhalten
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(json.dumps(old, ensure_ascii=False, indent=1))
    os.replace(tmp, path)
    os.chmod(path, 0o600)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
