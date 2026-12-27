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

# _norm_title/titles_plausible liegen zentral in lyrics_online.py (gemeinsam mit Qt-App);
# beim Aufruf als Skript liegt das eigene Verzeichnis automatisch auf sys.path.
from lyrics_online import titles_plausible  # noqa: F401  (re-export, wie bisher lt.titles_plausible)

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


def meta_from_filename(path):
    """Metadaten aus dem Dateinamen ableiten (fuer tag-lose Dateien):
    'Künstler - Titel' bzw. 'Künstler - NN Titel' (Tracknummer wird abgeschnitten).
    Gibt (artist, title) zurueck; leere Strings, wenn das Muster nicht passt."""
    if not path:
        return "", ""
    stem = Path(path).stem
    m = re.match(r"^(.+?)\s+-\s+(?:\d{1,3}[\s.\-]+)?(.+)$", stem)
    if not m:
        return "", ""
    artist, title = m.group(1).strip(), m.group(2).strip()
    if re.fullmatch(r"\d{1,3}", artist):
        return "", stem          # '04 - Titel' ohne Künstlerangabe: Nummer gehoert zum Titel
    return artist, title


def file_tags(path):
    """Künstler/Titel/Album/Dauer direkt aus der Audiodatei lesen (Fallback, wenn ein
    Player per MPRIS keine oder leere Metadaten meldet). Leere Werte = nicht vorhanden."""
    out = {"artist": "", "title": "", "album": "", "length_ms": 0}
    try:
        from mutagen import File as MutagenFile
        audio = MutagenFile(path, easy=True)
        tags = audio.tags if audio is not None else None
        if tags is not None:
            def g(*keys):
                for k in keys:
                    try:
                        v = tags.get(k)
                    except Exception:
                        v = None
                    if v:
                        return str(v[0] if isinstance(v, (list, tuple)) else v)
                return ""
            # Easy-Keys zuerst, dann Format-spezifische (ID3/MP4/Vorbis)
            out["artist"] = g("artist", "ARTIST", "TPE1", "\xa9ART")
            out["title"] = g("title", "TITLE", "TIT2", "\xa9nam")
            out["album"] = g("album", "ALBUM", "TALB", "\xa9alb")
        info = getattr(audio, "info", None)
        if info is not None and getattr(info, "length", 0):
            out["length_ms"] = int(round(info.length * 1000))
    except Exception:
        pass
    if not out["artist"] or not out["title"]:
        fa, ftitle = meta_from_filename(path)
        if not out["artist"]:
            out["artist"] = fa
        if not out["title"]:
            out["title"] = ftitle
    return out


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


# Struktur-Marken ("Chorus:", "Refrain", ...) und Wiederholungszeichen gehoeren nicht zum
# Liedtext; Klammerzusätze wie "(ohohoho)" sind Ad-libs und stehen nur in manchen Quellen.
_STRUCT_RE = re.compile(r"^(chorus|refrain|strophe|verse|bridge|intro|outro|prechorus|hook)$", re.I)
_ADLIB_RE = re.compile(r"\([^)]*\)")


def _lyric_words(text):
    """Wortfolge eines Liedtexts ohne Zeitstempel, Ad-libs, Struktur-Marken und Satzzeichen.

    Wortweise verglichen sind Transkriptionen derselben Aufnahme robust gegen
    unterschiedliche Zeilenumbrueche, ausgeschriebene Refrains (statt "Chorus") und
    Ad-libs – genau das ließ den frueheren Zeichenvergleich scheitern.
    """
    words = []
    for line in str(text or "").splitlines():
        line = re.sub(r"\[\d+:\d+(?:[.:]\d+)?\]", " ", line)
        line = _ADLIB_RE.sub(" ", line)
        line = re.sub(r"\|:|\|", " ", line)
        for w in re.findall(r"[^\W_]+", line.lower()):
            if not _STRUCT_RE.match(w):
                words.append(w)
    return words


def same_lyrics_content(a, b, threshold=0.75):
    """Inhaltsabgleich zweier Liedtexte: stimmen sie ueberein (Zeitstempel/Format egal)?

    Verglichen wird die Wortfolge (siehe _lyric_words): Reihenfolge-Aehnlichkeit
    >= threshold. Damit werden auch Fassungen erkannt, die sich in Zeilenumbruechen,
    Refrain-Marken und Ad-libs unterscheiden.
    """
    import difflib
    wa, wb = _lyric_words(a), _lyric_words(b)
    if not wa or not wb:
        return False
    return difflib.SequenceMatcher(None, wa, wb).ratio() >= threshold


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
        print("usage: lyrics_tags.py read <path> | tags <path> | write <path> <b64> | upgrade <path> <b64> [<b64info>]",
              file=sys.stderr)
        return 2
    cmd, path = argv[1], argv[2]
    if cmd == "read":
        text, synced = embedded_lyrics(path)
        # Sidecar pruefen, damit "file" korrekt gesetzt ist (nur eigene Tags zaehlen)
        payload = {"text": text, "synced": synced, "file": bool(text)}
        print("TAGS " + _b64e(json.dumps(payload, ensure_ascii=False)))
        return 0
    if cmd == "tags":
        # Künstler/Titel/Album/Dauer aus der Datei (Fallback für Player ohne MPRIS-Metadaten)
        print("FTAGS " + _b64e(json.dumps(file_tags(path), ensure_ascii=False)))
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
