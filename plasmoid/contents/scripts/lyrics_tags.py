#!/usr/bin/env python3
"""lyrics_tags.py - Tag-Hilfsskript fuer die Liedtext-Funktion des Plasmoids.

Das Plasmoid hat keine Python-Laufzeit; dieses Skript wird bei Bedarf als
Subprozess aufgerufen (Tag-Zugriff via mutagen). Es ist bewusst eigenstaendig
(kein PySide6, keine Importe aus der Qt-App).

Aufruf:
  lyrics_tags.py read <path>
      Gibt eine Zeile aus:  TAGS <base64(JSON)>  mit {"text": str|null,
      "synced": [[ms, zeile], ...] | null, "file": true|false}
      ("file" = die Audiodatei selbst hat eingebettete Lyrics, nicht nur eine
      Sidecar-Datei.)
  lyrics_tags.py write <path> <base64(text)>
      Bettet Lyrics ein, ohne vorhandene zu ueberschreiben. Ausgabe: ok|skip
  lyrics_tags.py upgrade <path> <base64(text)>
      Ersetzt vorhandene UNGETIMTE Embedded-Lyrics durch getimte, wenn der
      Inhaltsabgleich uebereinstimmt (sonst unveraendert). Ausgabe: ok|skip

Sidecar-Dateien (.lrc/.txt neben der Audiodatei) liest das QML selbst per Shell.
"""
import base64
import json
import re
import sys
from pathlib import Path

LRC_RE = re.compile(r"^((?:\[\d+:\d+(?:[.:]\d+)?\])+)(.*)$")


def parse_lrc(text):
    """Erkennt [mm:ss.xx]-Zeitstempel; gibt sortierte (ms, zeile)-Liste oder None."""
    stamps = []
    for line in text.splitlines():
        m = LRC_RE.match(line.strip())
        if not m:
            continue
        txt = m.group(2).strip()
        for mn, rest in re.findall(r"\[(\d+):(\d+(?:[.:]\d+)?)\]", m.group(1)):
            sec = float(rest.replace(":", "."))
            stamps.append((int((int(mn) * 60 + sec) * 1000), txt))
    return sorted(stamps) if stamps else None


def embedded_lyrics(path):
    """Liest eingebettete Lyrics. Gibt (text, synced) zurueck; (None, None) wenn keine."""
    try:
        from mutagen import File as MutagenFile
        audio = MutagenFile(path)
    except Exception:
        return None, None
    if audio is None or audio.tags is None:
        return None, None
    tags = audio.tags
    # MP3/ID3: USLT (Text) bzw. SYLT (synchronisiert, Zeitstempel in ms)
    if hasattr(tags, "getall"):
        uslt = tags.getall("USLT")
        if uslt and uslt[0].text.strip():
            text = uslt[0].text
            return text, parse_lrc(text)
        sylt = tags.getall("SYLT")
        if sylt and sylt[0].text:
            lines = sorted((t, txt) for txt, t in sylt[0].text if txt.strip())
            if lines:
                return "\n".join(txt for _, txt in lines), lines
    # FLAC/Ogg (Vorbis-Comment LYRICS) und MP4/M4A ((c)lyr)
    for key in ("LYRICS", "\xa9lyr"):
        try:
            if key in tags:
                val = tags[key]
                text = str(val[0] if isinstance(val, list) else val)
                if text.strip():
                    return text, parse_lrc(text)
        except Exception:
            continue
    return None, None


def embed_lyrics(path, text, overwrite=False):
    """Schreibt Lyrics in die Audiodatei (USLT bei MP3, LYRICS bei FLAC/Ogg, (c)lyr bei MP4).

    Vorhandene Lyrics werden nie ueberschrieben - außer mit overwrite=True
    (nach Inhaltsabgleich durch upgrade_embedded_lyrics). True bei Erfolg.
    """
    try:
        from mutagen import File as MutagenFile
        from mutagen.id3 import ID3, USLT
        from mutagen.mp4 import MP4Tags
        audio = MutagenFile(path)
        if audio is None:
            return False
        if audio.tags is None:
            audio.add_tags()
        tags = audio.tags
        if tags is None:
            return False
        if isinstance(tags, ID3):
            if tags.getall("USLT") or tags.getall("SYLT"):
                if not overwrite:
                    return False
                tags.delall("USLT")
                tags.delall("SYLT")
            tags.add(USLT(encoding=3, lang="eng", desc="", text=text))
        elif isinstance(tags, MP4Tags):
            if tags.get("\xa9lyr") and not overwrite:
                return False
            tags["\xa9lyr"] = [text]
        else:                                    # FLAC/Ogg (Vorbis-Comment)
            if tags.get("LYRICS") and not overwrite:
                return False
            tags["LYRICS"] = text
        audio.save()
        return True
    except Exception:
        return False


def _norm_lyric_lines(text):
    """Vergleichsform fuer den Inhaltsabgleich: Zeitstempel raus, Kleinbuchstaben, ohne Leerzeilen."""
    out = []
    for line in text.splitlines():
        line = re.sub(r"\[\d+:\d+(?:[.:]\d+)?\]", "", line)
        line = re.sub(r"\s+", " ", line).strip().lower()
        if line:
            out.append(line)
    return out


def same_lyrics_content(a, b, threshold=0.75):
    """Inhaltsabgleich zweier Liedtexte: stimmen sie ueberein (Zeitstempel/Format egal)?"""
    import difflib
    la, lb = _norm_lyric_lines(a), _norm_lyric_lines(b)
    if not la or not lb:
        return False
    return difflib.SequenceMatcher(None, "\n".join(la), "\n".join(lb)).ratio() >= threshold


def _norm_title(s):
    """Normalform fuer Künstler/Titel-Vergleich: klein, ohne Klammerzusaetze, Feature-Angaben, Satzzeichen."""
    s = re.sub(r"[\(\[].*?[\)\]]", " ", (s or "").lower())
    s = re.sub(r"\b(feat|featuring|ft)\b\.?.*$", " ", s)
    s = re.sub(r"[^\w ]+", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def titles_plausible(meta_artist, meta_title, hit_artist, hit_title):
    """True, wenn Künstler UND Titel des Online-Treffers plausibel zum Track passen
    (normalisiert gleich oder Aehnlichkeit >= 0.8 je Feld)."""
    if not hit_artist or not hit_title:
        return False
    import difflib

    def sim(a, b):
        a, b = _norm_title(a), _norm_title(b)
        if not a or not b:
            return 0.0
        return 1.0 if a == b else difflib.SequenceMatcher(None, a, b).ratio()

    return sim(meta_artist, hit_artist) >= 0.8 and sim(meta_title, hit_title) >= 0.8


def upgrade_embedded_lyrics(path, new_text, info=None):
    """Ersetzt vorhandene ungetimte Embedded-Lyrics durch getimte, wenn der Inhaltsabgleich
    uebereinstimmt; bei abweichendem Inhalt bleibt die Datei unveraendert. info = Dict mit
    "ha"/"ht" (Künstler/Titel des Online-Treffers) und "ma"/"mt" (des Tracks): passen sie
    plausibel zusammen, gilt die gesenkte Schwelle 0.30 statt 0.75 – dann reichen auch
    abweichende Transkriptionen desselben Songs."""
    old_text, old_synced = embedded_lyrics(path)
    if not old_text:
        return embed_lyrics(path, new_text)
    if old_synced:
        return False                                 # schon getimt: nichts zu verbessern
    relaxed = bool(info) and titles_plausible(info.get("ma", ""), info.get("mt", ""),
                                             info.get("ha", ""), info.get("ht", ""))
    if not same_lyrics_content(old_text, new_text, 0.30 if relaxed else 0.75):
        return False                                 # anderer Inhalt: nicht ueberschreiben
    return embed_lyrics(path, new_text, overwrite=True)


def _b64e(s):
    return base64.b64encode(s.encode("utf-8")).decode("ascii")


def _b64d(s):
    return base64.b64decode(s).decode("utf-8", "replace")


def main(argv):
    if len(argv) < 3:
        print("usage: lyrics_tags.py read <path> | write <path> <b64> | upgrade <path> <b64> [<b64info>]",
              file=sys.stderr)
        return 2
    cmd, path = argv[1], argv[2]
    if cmd == "read":
        text, synced = embedded_lyrics(path)
        # Sidecar pruefen, damit "file" korrekt gesetzt ist (nur eigene Tags zaehlen)
        payload = {"text": text, "synced": synced, "file": bool(text)}
        print("TAGS " + _b64e(json.dumps(payload, ensure_ascii=False)))
        return 0
    if cmd in ("write", "upgrade") and len(argv) >= 4:
        text = _b64d(argv[3])
        if cmd == "write":
            ok = embed_lyrics(path, text)
        else:
            info = None
            if len(argv) >= 5:                    # optional: {"ha","ht","ma","mt"} als base64(JSON)
                try:
                    info = json.loads(_b64d(argv[4]))
                except Exception:
                    info = None
            ok = upgrade_embedded_lyrics(path, text, info)
        print("ok" if ok else "skip")
        return 0
    print("unbekannter Aufruf", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
