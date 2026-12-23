#!/usr/bin/env python3
"""po2mo.py - kompiliert die translate/*.po-Dateien zu den .mo-Dateien des Plasmoids.

Hintergrund: build_translations.py erzeugt .po/.mo aus hartkodierten Dictionaries und
kennt die spaeter hinzugekommenen Texte (u. a. die Liedtext-Funktion) nicht. Die
.po-Dateien sind inzwischen die gepflegte Quelle (alle 10 Sprachen); dieses Skript
kompiliert genau diese zu plasmoid/contents/locale/<lang>/LC_MESSAGES/
plasma_applet_org.chesi.freenotes.mo (gleiches Format wie build_translations.py).

Aufruf:  python3 po2mo.py
"""
import os
import struct

DOMAIN = "plasma_applet_org.chesi.freenotes"
HERE = os.path.dirname(os.path.abspath(__file__))
LOCALE_DIR = os.path.join(HERE, "..", "plasmoid", "contents", "locale")
LANGS = ("de", "da", "es", "fr", "it", "ja", "nl", "pl", "pt_BR", "zh_CN")


def unesc(s):
    out, i = [], 0
    while i < len(s):
        if s[i] == "\\" and i + 1 < len(s):
            c = s[i + 1]
            out.append({"n": "\n", "t": "\t", "r": "\r", '"': '"', "\\": "\\"}.get(c, c))
            i += 2
        else:
            out.append(s[i])
            i += 1
    return "".join(out)


def parse_po(path):
    """Liest msgid/msgstr (inkl. mehrzeiliger Quote-Fortsetzungen und Pluraleinträge)."""
    entries = {}          # msgid -> msgstr (Plurale: msgid\0msgid_plural -> str0\0str1...)
    msgid = msgid_pl = None
    strs = []
    section = None        # "id", "id_pl", "str"

    def flush():
        nonlocal msgid, msgid_pl, strs, section
        if msgid is not None and section == "str":
            key = msgid + ("\0" + msgid_pl if msgid_pl else "")
            entries[key] = "\0".join(strs)
        msgid = msgid_pl = None
        strs = []
        section = None

    for raw in open(path, encoding="utf-8"):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("msgid_plural"):
            msgid_pl = unesc(line[len("msgid_plural"):].strip().strip('"'))
            section = "id_pl"
        elif line.startswith("msgid"):
            flush()
            msgid = unesc(line[len("msgid"):].strip().strip('"'))
            section = "id"
        elif line.startswith("msgstr["):
            # Pluralform: Index in eckigen Klammern
            idx = int(line[line.index("[") + 1:line.index("]")])
            while len(strs) <= idx:
                strs.append("")
            strs[idx] = unesc(line[line.index("]") + 1:].strip().strip('"'))
            section = "str"
        elif line.startswith("msgstr"):
            strs = [unesc(line[len("msgstr"):].strip().strip('"'))]
            section = "str"
        elif line.startswith('"'):
            # Fortsetzungszeile der aktuellen Sektion
            val = unesc(line.strip('"'))
            if section == "id":
                msgid += val
            elif section == "id_pl":
                msgid_pl += val
            elif section == "str":
                strs[-1] += val
    flush()
    return entries


def write_mo(lang, entries):
    header = entries.get("", "")
    if "Content-Type" not in header:
        header = "Content-Type: text/plain; charset=UTF-8\nLanguage: %s\n" % lang + header
    entries = dict(entries)
    entries[""] = header
    keys = sorted(entries)
    ids = b""
    strs = b""
    offsets = []
    for k in keys:
        kb = k.encode("utf-8")
        vb = entries[k].encode("utf-8")
        offsets.append((len(ids), len(kb), len(strs), len(vb)))
        ids += kb + b"\0"
        strs += vb + b"\0"
    n = len(keys)
    keystart = 7 * 4 + 16 * n
    valuestart = keystart + len(ids)
    koffsets, voffsets = [], []
    for o1, l1, o2, l2 in offsets:
        koffsets += [l1, o1 + keystart]
        voffsets += [l2, o2 + valuestart]
    out = struct.pack("Iiiiiii", 0x950412DE, 0, n, 7 * 4, 7 * 4 + n * 8, 0, 0)
    out += struct.pack("%di" % len(koffsets), *koffsets)
    out += struct.pack("%di" % len(voffsets), *voffsets)
    out += ids + strs
    d = os.path.join(LOCALE_DIR, lang, "LC_MESSAGES")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, DOMAIN + ".mo"), "wb") as f:
        f.write(out)
    return n


if __name__ == "__main__":
    for lang in LANGS:
        entries = parse_po(os.path.join(HERE, lang + ".po"))
        n = write_mo(lang, entries)
        print("OK", lang, n, "Eintraege")
