#!/usr/bin/env python3
"""Liedtext-Funktion für Free Sticky Notes (Qt-App): Liedtexte des laufenden Players in einer Notiz.

Bedienung: Notensymbol in der Titelleiste einer Notiz (nur Qt-App, von make_qt.py injiziert).
Start nur bei leerer Notiz; immer nur EINE Notiz gleichzeitig aktiv; die aktive Notiz wird
nicht synchronisiert (sync-Flag aus, Inhalt wird beim Speichern leer geschrieben) und ist
während der Anzeige schreibgeschützt. Stoppen oder Wechsel zu einer anderen Notiz leert
die vorherige Notiz wieder.

Quellen-Kette (alles lokal, außer Stufe 3):
  1. in der Audiodatei eingebettete Lyrics (mutagen: USLT/SYLT bei MP3, LYRICS bei FLAC/Ogg, (c)lyr bei MP4),
  2. .lrc/.txt-Datei neben der Audiodatei (gleicher Dateiname),
  3. Online-Suche bei lrclib.net (nur wenn Option "lyricsOnline" an ist; es werden
     Interpret, Titel, Album und Dauer dorthin übertragen), im Hintergrund-Thread, pro Titel gecacht,
  4. Titel-Infos (Album, Länge, Dateiname), damit die Notiz nicht leer bleibt.
Optional (Option "lyricsEmbed") werden online gefundene Lyrics in die Audiodatei geschrieben
(vorhandene Lyrics werden nie überschrieben).

Player-Erkennung über MPRIS (D-Bus, per gdbus wie in app.py) - daher unter Linux.
Bei synchronisierten Lyrics (SYLT oder [mm:ss]-Zeitstempel) wird die aktuelle Zeile
markiert (fett mit Hintergrund) und die Notiz scrollt mit (Teleprompter, oberes Drittel).
Der Controller sendet nur bei echten Änderungen ein Signal, damit der Editor nicht
ständig neu gesetzt wird.
"""
import html as html_module
import colorsys
import difflib
import json
import re
import subprocess
import sys
import threading
import time
from pathlib import Path
from urllib.parse import unquote, urlparse

from PySide6.QtCore import QObject, QTimer, Signal, Slot

# Online-Suche und Plausibilitätsprüfung liegen zentral in lyrics_online.py
# (dieses Verzeichnis liegt bei allen Import-Kontexten auf sys.path).
from lyrics_online import online_lyrics, titles_plausible  # noqa: F401

POLL_MS = 1000  # Abfrageintervall, nur während eine Notiz aktiv ist (interner Player meldet alle 250 ms direkt)


# ---------------------------------------------------------------- MPRIS über gdbus

def gdbus(*args):
    """Führt einen gdbus-Aufruf aus und liefert die Ausgabe (wie in app.py genutzt)."""
    try:
        r = subprocess.run(["gdbus", *args], capture_output=True, text=True, timeout=5)
        return r.stdout
    except Exception:
        return ""


def players():
    """Namen aller MPRIS-Player auf dem Session-Bus."""
    out = gdbus("call", "--session", "--dest", "org.freedesktop.DBus",
                "--object-path", "/org/freedesktop/DBus",
                "--method", "org.freedesktop.DBus.ListNames")
    return sorted(set(re.findall(r"org\.mpris\.MediaPlayer2\.[A-Za-z0-9._-]+", out)))


def _unquote(s):
    """GVariant-Escapes aufloesen (\\\\, \\', \\", \\n, \\r, \\t)."""
    def rep(m):
        c = m.group(1)
        return {"n": "\n", "r": "\r", "t": "\t"}.get(c, c)
    return re.sub(r"\\(.)", rep, s)


def get_status(dest):
    """PlaybackStatus des Players ('Playing', 'Paused', 'Stopped' oder '')."""
    out = gdbus("call", "--session", "--dest", dest,
                "--object-path", "/org/mpris/MediaPlayer2",
                "--method", "org.freedesktop.DBus.Properties.Get",
                "org.mpris.MediaPlayer2.Player", "PlaybackStatus")
    m = re.search(r"'(\w+)'", out)
    return m.group(1) if m else ""


def get_position_ms(dest):
    """Aktuelle Position in Millisekunden (MPRIS liefert Mikrosekunden), oder None."""
    out = gdbus("call", "--session", "--dest", dest,
                "--object-path", "/org/mpris/MediaPlayer2",
                "--method", "org.freedesktop.DBus.Properties.Get",
                "org.mpris.MediaPlayer2.Player", "Position")
    m = re.search(r"<\s*(?:[a-z0-9]+\s+)?(\d+)", out)
    return int(m.group(1)) // 1000 if m else None


def get_metadata(dest):
    """Metadaten des Players als Dict (title, artist, album, url, length_ms, contentType)."""
    out = gdbus("call", "--session", "--dest", dest,
                "--object-path", "/org/mpris/MediaPlayer2",
                "--method", "org.freedesktop.DBus.Properties.Get",
                "org.mpris.MediaPlayer2.Player", "Metadata")
    meta = {}

    def str_prop(key):
        # GVariant-Textformat: Werte mit Apostroph stehen in doppelten Anfuehrungszeichen
        m = re.search(r"'" + key + r"':\s*<(?:'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\")>", out)
        if not m:
            return ""
        return _unquote(m.group(1) if m.group(1) is not None else m.group(2))

    meta["title"] = str_prop("xesam:title")
    meta["album"] = str_prop("xesam:album")
    meta["url"] = str_prop("xesam:url")
    m = re.search(r"'xesam:artist':\s*<\[((?:[^\]]*))\]", out)
    meta["artist"] = ", ".join(_unquote(a or b) for a, b in
                               re.findall(r"'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\"", m.group(1))) if m else ""
    m = re.search(r"'mpris:length':\s*<(?:int64|uint64)?\s*(\d+)>", out)
    meta["length_ms"] = int(m.group(1)) // 1000 if m else None
    meta["contentType"] = str_prop("xesam:contentType")
    return meta


# ---------------------------------------------------------------- Audio-Erkennung
AUDIO_EXTS = {"mp3", "flac", "ogg", "oga", "opus", "wav", "m4a", "aac", "wma",
              "aif", "aiff", "ape", "mpc", "wv", "spx", "mid", "midi", "amr", "au"}

def is_audio(url, content_type=""):
    """True nur bei eindeutigem Audio (Content-Type 'audio/...' oder bekannte Audio-Endung).

    Alles andere (Video, unbekannte Quelle, ohne Angabe) wird nicht verarbeitet."""
    if content_type:
        return content_type.lower().startswith("audio/")
    m = re.search(r"\.([A-Za-z0-9]+)(?:[?#].*)?$", url or "")
    return bool(m) and m.group(1).lower() in AUDIO_EXTS


# ---------------------------------------------------------------- Lyrics-Quellen

LRC_RE = re.compile(r"^((?:\[\d+:\d+(?:[.:]\d+)?\])+)(.*)$")


def parse_lrc(text):
    """Erkennt [mm:ss.xx]-Zeitstempel im Text; gibt sortierte (ms, zeile)-Liste oder None."""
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


_file_tags_cache = {}


def file_tags(path):
    """Künstler/Titel/Album/Dauer direkt aus der Audiodatei lesen (Fallback, wenn ein
    Player per MPRIS keine oder leere Metadaten meldet). Leere Werte = nicht vorhanden.
    Ergebnisse werden pro Pfad gecacht (Neutaggen erfordert einen App-Neustart)."""
    if path in _file_tags_cache:
        return _file_tags_cache[path]
    out = {"artist": "", "title": "", "album": "", "length_ms": None}
    try:
        from mutagen import File as MutagenFile
        audio = MutagenFile(path, easy=True)
        if audio is not None:
            tags = audio.tags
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
    _file_tags_cache[path] = out
    return out


# Platzhalter, die manche Player fuer fehlende Tags melden – als leer behandeln
PLACEHOLDER_ARTIST = {"unknown artist", "unknown", "unbekannt", "unknown interpret",
                      "interpret unbekannt", "unknown artists"}
PLACEHOLDER_TITLE = {"unknown title", "untitled", "unbekannt", "unknown", "no title", "track"}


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


def _clean_placeholders(meta):
    """Platzhalter-Metadaten ('Unknown Artist' mancher Player) als leer behandeln."""
    out = dict(meta)
    a = (out.get("artist") or "").strip()
    if a.lower() in PLACEHOLDER_ARTIST:
        out["artist"] = ""
    t = (out.get("title") or "").strip()
    if t.lower() in PLACEHOLDER_TITLE:
        out["title"] = ""
    return out


def _with_file_tags(meta, path):
    """Ergänzt leere Felder und Platzhalter aus Datei-Tags und Dateinamen; vorhandene
    echte Angaben bleiben maßgeblich. Titel == Dateiname gilt als ersetzbar."""
    ft = file_tags(path)
    out = _clean_placeholders(meta)
    stem = Path(path).stem if path else ""
    for k in ("artist", "title", "album"):
        v = out.get(k) or ""
        if k == "title" and stem and v == stem:
            v = ""                       # Titel == Dateiname: durch bessere Quelle ersetzbar
        if not v and ft.get(k):
            v = ft[k]
        out[k] = v
    fa, ftitle = meta_from_filename(path)
    if not out.get("artist") and fa:
        out["artist"] = fa
    if (not out.get("title") or out.get("title") == stem) and ftitle:
        out["title"] = ftitle
    if not out.get("title") and stem:
        out["title"] = stem              # letzter Fallback: Dateiname wie bisher
    if not out.get("length_ms") and ft.get("length_ms"):
        out["length_ms"] = ft["length_ms"]
    return out


def embedded_lyrics(path):
    """Liest eingebettete Lyrics aus der Audiodatei.

    Gibt (text, synced) zurück: text = Lyrics als String (oder None),
    synced = sortierte (ms, zeile)-Liste bei synchronisierten Lyrics (oder None).
    """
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


def sidecar_lyrics(path):
    """Lyrics als Datei neben der Audiodatei (gleicher Dateiname, .lrc oder .txt).

    Gibt wie embedded_lyrics (text, synced) zurück; (None, None) wenn nichts gefunden.
    """
    p = Path(path)
    for ext in (".lrc", ".txt"):
        cand = p.with_suffix(ext)
        if cand.is_file():
            try:
                text = cand.read_text(encoding="utf-8", errors="replace")
            except Exception:
                continue
            if text.strip():
                return text, parse_lrc(text)
    return None, None


def embed_lyrics(path, text, overwrite=False):
    """Schreibt Lyrics in die Audiodatei (USLT bei MP3, LYRICS bei FLAC/Ogg, (c)lyr bei MP4).

    Vorhandene Lyrics werden nie überschrieben – außer mit overwrite=True (nach Inhaltsabgleich
    durch upgrade_embedded_lyrics). Gibt True bei Erfolg zurück.
    """
    try:
        from mutagen import File as MutagenFile
        from mutagen.id3 import ID3, USLT
        from mutagen.mp4 import MP4Tags
        audio = MutagenFile(path)
        if audio is None:
            return False
        if audio.tags is None:
            audio.add_tags()          # z. B. MP3 ohne ID3-Tag: Tag neu anlegen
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


# Struktur-Marken ("Chorus:", "Refrain", ...) und Wiederholungszeichen gehören nicht zum
# Liedtext; Klammerzusätze wie "(ohohoho)" sind Ad-libs und stehen nur in manchen Quellen.
_STRUCT_RE = re.compile(r"^(chorus|refrain|strophe|verse|bridge|intro|outro|prechorus|hook)$", re.I)
_ADLIB_RE = re.compile(r"\([^)]*\)")


def _lyric_words(text):
    """Wortfolge eines Liedtexts ohne Zeitstempel, Ad-libs, Struktur-Marken und Satzzeichen.

    Wortweise verglichen sind Transkriptionen derselben Aufnahme robust gegen
    unterschiedliche Zeilenumbrüche, ausgeschriebene Refrains (statt "Chorus") und
    Ad-libs – genau das ließ den früheren Zeichenvergleich scheitern.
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
    """Inhaltsabgleich zweier Liedtexte: stimmen sie überein (Zeitstempel/Format egal)?

    Verglichen wird die Wortfolge (siehe _lyric_words): Reihenfolge-Ähnlichkeit
    >= threshold. Damit werden auch Fassungen erkannt, die sich in Zeilenumbrüchen,
    Refrain-Marken und Ad-libs unterscheiden.
    """
    wa, wb = _lyric_words(a), _lyric_words(b)
    if not wa or not wb:
        return False
    return difflib.SequenceMatcher(None, wa, wb).ratio() >= threshold


def _lyrics_match(a, b, threshold=0.8):
    """Gleicher Liedtext? Wortmengen-Überdeckung (>= threshold), damit Refrain-
    Wiederholungen und Formatunterschiede nicht stören."""
    wa, wb = set(_lyric_words(a)), set(_lyric_words(b))
    if not wa or not wb:
        return False
    return len(wa & wb) / min(len(wa), len(wb)) >= threshold


def upgrade_embedded_lyrics(path, new_text, relaxed=False):
    """Ersetzt vorhandene ungetimte Embedded-Lyrics durch getimte, wenn der Inhaltsabgleich
    übereinstimmt (gleiche Lyrics, nur mit Zeitstempeln); bei abweichendem Inhalt bleibt die
    Datei unverändert. Bei relaxed=True (Künstler/Titel des Online-Treffers plausibel gleich)
    gilt die gesenkte Schwelle 0.30 statt 0.75 – dann reichen auch abweichende Transkriptionen
    desselben Songs. Gibt True zurück, wenn die Datei geändert wurde."""
    old_text, old_synced = embedded_lyrics(path)
    if not old_text:
        return embed_lyrics(path, new_text)          # keine vorhandenen: normal einbetten
    if old_synced:
        return False                                 # schon getimt: nichts zu verbessern
    if not same_lyrics_content(old_text, new_text, 0.30 if relaxed else 0.75):
        return False                                 # anderer Inhalt: nicht überschreiben
    return embed_lyrics(path, new_text, overwrite=True)


class _Fetcher(QObject):
    """Holt Online-Lyrics im Hintergrund-Thread; Ergebnis kommt per Signal an."""

    result = Signal(object)  # (key, text, synced, words, ha, ht)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._inflight = set()  # laufende Suchen, damit nicht alle 2 s neu gestartet wird

    def fetch(self, key, meta):
        if key in self._inflight:
            return
        self._inflight.add(key)
        threading.Thread(target=self._work, args=(key, meta), daemon=True).start()

    def _work(self, key, meta):
        try:
            text, synced, words, ha, ht = online_lyrics(meta["artist"], meta["title"],
                                                        meta["album"], meta["length_ms"])
        except Exception:
            text, synced, words, ha, ht = None, None, None, "", ""
        self._inflight.discard(key)
        self.result.emit((key, text, synced, words, ha, ht))


# ---------------------------------------------------------------- Controller für die Notiz-Anzeige

def _esc(s):
    return html_module.escape(s)


class LyricsController(QObject):
    """Steuert die Liedtext-Anzeige in genau einer Notiz (nur Qt-App).

    QML ruft toggle(noteId) auf (Notensymbol in der Titelleiste). Solange eine Notiz
    aktiv ist, pollt der Controller den Player und sendet:
      updated(noteId, html, plain, lineOffset) - neuer Inhalt (lineOffset = Zeichenoffset
                                                  der markierten Zeile, -1 ohne Markierung)
      cleared(noteId)                          - Funktion beendet/gewechselt: Notiz leeren
    cfg: QQmlPropertyMap der App (Optionen lyricsOnline / lyricsEmbed).
    translate: Funktion String -> übersetzter String.
    """

    updated = Signal(str, str, str, int)
    cleared = Signal(str)

    def __init__(self, cfg, translate, parent=None):
        super().__init__(parent)
        self.cfg = cfg
        self.tr = translate
        self.active_id = None
        self._online_cache = {}   # tkey -> (text, synced, words, ha, ht); auch Negative-Ergebnisse
        self._last_key = None     # letzter gesendeter Inhalts-Schlüssel
        self._colors = {}         # noteId -> Notizfarbe ("#rrggbb") für die Komplementär-Markierung
        self._internal = None     # Zustand des notiz-internen Players (direkte Meldung, kein MPRIS)
        self._cleared_on_stop = False  # nach Player-Stop: Anzeige leer halten statt Hinweis (Funktion bleibt aktiv)
        self.fetcher = _Fetcher(self)
        self.fetcher.result.connect(self._on_online)
        self.timer = QTimer(self)
        self.timer.timeout.connect(self._tick)
        self._disp = None          # Grundlage der Zwischenablesung (siehe _render_words)
        self.word_timer = QTimer(self)
        self.word_timer.setInterval(100)     # MPRIS liefert 1×/s, Wortwechsel alle 200–400 ms
        self.word_timer.timeout.connect(self._render_words)

    def _opt(self, key, default=False):
        try:
            return bool(self.cfg.value(key))
        except Exception:
            return default

    @Slot(str, str)
    def setColor(self, noteId, color):
        """Notizfarbe melden (QML); die Markierung nutzt die Komplementärfarbe dazu."""
        self._colors[noteId] = color
        if noteId == self.active_id:
            self._last_key = None
            self._tick()

    @Slot(str)
    def internalPlayer(self, payload):
        """Zustandsmeldung des notiz-internen Players (AudioPlayer.qml spricht kein MPRIS):
        JSON mit url, pos (ms), state (playing/paused/stopped), title, artist, album, dur (ms).
        Pause-/Stop-Meldungen fremder URLs werden verworfen (mehrere Player-Instanzen)."""
        try:
            d = json.loads(payload)
        except Exception:
            return
        state = d.get("state") or "stopped"
        url = d.get("url") or ""
        cur = self._internal
        if state == "playing":
            if not is_audio(url):
                return                      # nur eindeutiges Audio verarbeiten
            new = {"url": url, "pos_ms": int(d.get("pos") or 0), "state": "playing",
                   "title": d.get("title") or "", "artist": d.get("artist") or "",
                   "album": d.get("album") or "", "dur": int(d.get("dur") or 0)}
        elif state == "paused":
            if cur is None or cur.get("url") != url:
                return                      # Pause eines anderen Players ignorieren
            new = dict(cur)
            new["state"] = "paused"
            new["pos_ms"] = int(d.get("pos") or cur["pos_ms"])
        else:
            if cur is None or (url and cur.get("url") != url):
                return                      # Stop eines anderen Players ignorieren
            new = None
        if new == cur:
            return
        self._internal = new
        if new is None:
            self._cleared_on_stop = True    # Stop: Anzeige leeren statt Hinweis (Funktion bleibt aktiv)
        elif new.get("state") == "playing":
            self._cleared_on_stop = False
        if self.active_id:
            self._tick()

    def _highlight_bg(self):
        """Hintergrund der markierten Zeile: Komplementärfarbe der Notiz (wie die Stecknadel:
        Farbton + 0,5), als heller, gut lesbarer Ton. Bei grauen/weißen Notizen (keine
        Sättigung) stattdessen ein dunkleres Grau als das Papier."""
        raw = self._colors.get(self.active_id, "#FFF59D").lstrip("#")
        raw = raw[-6:]                                   # `#aarrggbb` -> nur RGB
        try:
            r, g, b = (int(raw[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
        except ValueError:
            r, g, b = 1.0, 0.96, 0.62                   # Fallback: Standard-Notizgelb
        h, l, s = colorsys.rgb_to_hls(r, g, b)
        if s < 0.08:
            v = round(max(0.45, l - 0.28) * 255)         # ~28 % dunkler als das Papier
            return "#%02x%02x%02x" % (v, v, v)
        h = (h + 0.5) % 1.0                              # KomplementärTon
        rr, gg, bb = colorsys.hls_to_rgb(h, 0.80, 0.65)
        return "#%02x%02x%02x" % (round(rr * 255), round(gg * 255), round(bb * 255))

    @Slot(str)
    def toggle(self, noteId):
        if self.active_id == noteId:
            self.stop(noteId)
        else:
            self.start(noteId)

    @Slot(str)
    def start(self, noteId):
        if self.active_id and self.active_id != noteId:
            old, self.active_id = self.active_id, None
            self._last_key = None
            self.cleared.emit(old)
        self.active_id = noteId
        self._last_key = None
        self._cleared_on_stop = False   # manuell aktiviert: Hinweis wieder zeigen
        self.timer.start(POLL_MS)
        self._tick()

    @Slot(str)
    def stop(self, noteId):
        if self.active_id == noteId:
            self.active_id = None
            self.timer.stop()
            self.word_timer.stop()
            self._disp = None
            self._last_key = None
            self._cleared_on_stop = False
            self.cleared.emit(noteId)

    def _on_online(self, payload):
        key, text, synced, words, ha, ht = payload
        self._online_cache[key] = (text, synced, words, ha, ht)
        if self.active_id:
            self._last_key = None     # Ergebnis neu anzeigen
            self._tick()

    def _render_words(self):
        """Zwischenablesung: Position aus der letzten Probe hochrechnen und nur die Anzeige
        neu bauen. MPRIS liefert die Position 1×/s, Wortwechsel passieren alle ~200–400 ms –
        ohne diese Hochrechnung werden Wörter übersprungen und die Markierung hinkt nach."""
        d = self._disp
        if not d or not self.active_id or d["status"] != "Playing" or not d["synced"]:
            return
        age = time.monotonic() - d["pos_time"]
        if age > 2.5:              # keine frischen Proben mehr (Player weg, MPRIS stumm)
            self._disp = None
            self.word_timer.stop()
            return
        pos = d["pos_ms"]
        if pos is None:
            return
        pos += int(age * 1000)
        rows, rel_offset, cur_word = self._lyric_rows(d["text"], d["synced"], d["status"], pos, d["words"])
        plain = d["head"] + "\n" + "\n".join(r[0] for r in rows)
        html = "<p>%s</p>" % _esc(d["head"]) + "".join(r[1] for r in rows)
        offset = (len(d["head"]) + 1 + rel_offset) if rel_offset >= 0 else -1
        key = (d["tkey"], d["suffix"], offset, d["status"], cur_word)
        if key == self._last_key:
            return
        self._last_key = key
        self.updated.emit(self.active_id, html, plain, offset)

    def _tick(self):
        if not self.active_id:
            return
        try:
            html, plain, offset, key, embed = self._build()
        except Exception as e:  # Fehler lieber als Inhalt zeigen als abstürzen
            msg = str(e)
            html, plain, offset, key, embed = ("<p style='text-align:center'>%s</p>" % _esc(msg), msg, -1, ("err", msg), None)
        if key != self._last_key:
            self._last_key = key
            self.updated.emit(self.active_id, html, plain, offset)
        if embed and self._opt("lyricsEmbed", False):
            path, text = embed[0], embed[1]
            mode = embed[2] if len(embed) > 2 else "new"
            relaxed = embed[3] if len(embed) > 3 else False
            ok = upgrade_embedded_lyrics(path, text, relaxed) if mode == "upgrade" else embed_lyrics(path, text)
            if ok:
                self._last_key = None   # nächster Tick findet die Lyrics lokal ("embedded")

    def _source(self):
        """Aktuelle Quelle als (status, meta, path, pos_ms) oder None (kein Player).

        Der notiz-interne Player hat Vorrang, solange er spielt; ist er nur pausiert, gilt er
        erst, wenn kein MPRIS-Player läuft (dann bleibt die Anzeige eingefroren stehen)."""
        it = self._internal
        if it is not None and it["state"] == "playing":
            return self._internal_source(it)
        pls = players()
        if pls:
            # Kandidaten in Vorrang-Reihenfolge (spielende zuerst); nur eindeutiges Audio
            # verarbeiten (is_audio) – Videos und unbekannte Quellen werden uebersprungen.
            st = [(p, get_status(p)) for p in pls]
            order = [p for p, s in st if s == "Playing"] + [p for p, s in st if s != "Playing"]
            status_of = dict(st)
            for dest in order:
                status = status_of[dest]
                meta = get_metadata(dest)
                if not is_audio(meta["url"], meta.get("contentType", "")):
                    continue
                url = meta["url"]
                path = unquote(urlparse(url).path) if url.startswith("file://") else None
                if path:
                    meta = _with_file_tags(meta, path)   # Platzhalter/Tags/Dateiname als Fallback
                pos_ms = get_position_ms(dest) if status == "Playing" else None
                return (status, meta, path, pos_ms)
            # nur Nicht-Audio-Quellen: pausierter interner Player friert die Anzeige ein, sonst Hinweis
            if it is not None:
                return self._internal_source(it)
            return "novideo"
        if it is not None:
            return self._internal_source(it)
        return None

    def _internal_source(self, it):
        """Quelle aus der direkten Meldung des notiz-internen Players."""
        url = it["url"]
        path = unquote(urlparse(url).path) if url.startswith("file://") else None
        title = it["title"] or (Path(path).stem if path else "")
        meta = {"title": title, "artist": it["artist"], "album": it["album"],
                "url": url, "length_ms": it["dur"] or None}
        if path:
            meta = _with_file_tags(meta, path)   # Platzhalter/Tags/Dateiname als Fallback
        status = "Playing" if it["state"] == "playing" else "Paused"
        return (status, meta, path, it["pos_ms"])

    def _build(self):
        """Baut (html, plain, lineOffset, änderungsKey, embed) für die aktuelle Quelle."""
        src = self._source()
        if src not in (None, "novideo"):
            self._cleared_on_stop = False   # wieder eine Quelle: normal anzeigen
        if src is None or src == "novideo":
            # Kein Player (mehr): Zwischenablesung einstellen, sonst schreibt sie die alten
            # Lyrics mit hochgerechneter Position weiter (Notiz "läuft" ohne Player).
            self._disp = None
            self.word_timer.stop()
            if src is None and self._cleared_on_stop:
                return ("", "", -1, ("cleared",), None)   # nach Stop: leer statt Hinweis
            if src == "novideo":
                head = self.tr("No audio player found")
                sub = self.tr("Only clear audio is processed - videos and unknown sources are ignored.")
                key = ("noaudio",)
            else:
                head = self.tr("No player found")
                sub = self.tr("No media player on the session bus (MPRIS).")
                key = ("noplayer",)
            plain = head + "\n" + sub
            return ("<p>%s</p><p style='text-align:center'>%s</p>" % (_esc(head), _esc(sub)), plain, -1, key, None)

        status, meta, path, pos_ms = src
        title = meta["title"] or "(?)"
        artist = meta["artist"]
        head = f"{artist} – {title}" if artist else title
        tkey = (artist, meta["title"], meta["album"], meta["length_ms"])

        # 1+2: lokale Quellen (nur bei lokaler Datei)
        text = synced = None
        suffix = ""
        file_lyrics = False                   # hat die Audiodatei selbst eingebettete Lyrics?
        if path:
            text, synced = embedded_lyrics(path)
            file_lyrics = bool(text)
            suffix = " · " + self.tr("embedded")
            if not text:
                text, synced = sidecar_lyrics(path)
                suffix = " · " + self.tr("file next to it")

        # 3: Online-Suche (lrclib.net), pro Titel gecacht - nur wenn die Option an ist.
        # Getimte Online-Treffer ersetzen ungetimte lokale Texte (nur dann wird die Zeile
        # markiert); eingebettet wird nur, wenn die Datei selbst noch keine (getimten) Lyrics
        # hat. Wort-Zeitstempel gibt es nur online: hat lrclib sie für denselben Text, wird
        # die Anzeige von dort genommen (dann ist auch das aktuelle Wort markiert).
        embed = None
        online = self._opt("lyricsOnline", True)
        local_untimed = bool(text) and not synced
        words = None
        cached = self._online_cache.get(tkey)
        # einmal pro Titel suchen (auch bei lokalen getimten Lyrics: nur online gibt es
        # Wort-Zeitstempel); der Cache verhindert Wiederholungen, auch bei Leertreffern
        if online and cached is None:
            self.fetcher.fetch(tkey, meta)
        if online and cached is not None:
            otext, osynced, owords, oha, oht = cached
            usable = bool(otext) and (
                not text                                            # lokal nichts: online nehmen
                or (osynced and not synced)                         # ungetimt: getimt bevorzugen
                or (osynced and owords and _lyrics_match(otext, text)))   # gleicher Text: Wortdaten
            if usable:
                # Quelle nur dann als "online" kennzeichnen, wenn der Text wirklich von dort
                # kommt; bei eigenen getimten Datei-Lyrics werden nur die Wortzeiten geliehen.
                replaced = not text or not synced
                text, synced, words = otext, osynced, owords
                if replaced:
                    suffix = " · " + self.tr("online")
                if path and (not file_lyrics or local_untimed):
                    # "new": Datei hat keine eigenen Lyrics; "upgrade": vorhandene ungetimte
                    # werden nach Inhaltsabgleich durch die getimten ersetzt. Passen Künstler/
                    # Titel des Treffers plausibel zum Track, gilt die gesenkte Schwelle (0.30).
                    relaxed = titles_plausible(meta["artist"], meta["title"], oha, oht)
                    embed = (path, text, "new" if not file_lyrics else "upgrade", relaxed)
            elif not text:
                suffix = " · " + self.tr("no lyrics")
        elif not online and not text:
            suffix = " · " + self.tr("no lyrics (online access off)")
        elif not text:
            suffix = " · " + self.tr("searching online …")
        if text and synced:
            suffix += " · " + (self.tr("word") if words else self.tr("timed"))
        head += suffix

        if text:
            rows, rel_offset, cur_word = self._lyric_rows(text, synced, status, pos_ms, words)
            plain = head + "\n" + "\n".join(r[0] for r in rows)
            html = "<p>%s</p>" % _esc(head) + "".join(r[1] for r in rows)
            offset = (len(head) + 1 + rel_offset) if rel_offset >= 0 else -1
            key = (tkey, suffix, offset, status, cur_word)
            # Grundlage der Zwischenablesung: Position dieser Probe plus Zeitstempel, damit
            # die Wortmarkierung zwischen den MPRIS-Abtastungen weiterläuft.
            self._disp = {"head": head, "text": text, "synced": synced, "words": words,
                          "status": status, "pos_ms": pos_ms, "pos_time": time.monotonic(),
                          "tkey": tkey, "suffix": suffix}
            if status == "Playing" and synced:
                if not self.word_timer.isActive():
                    self.word_timer.start()
            else:
                self.word_timer.stop()
            return (html, plain, offset, key, embed)

        # 4: keine Lyrics - Titel-Infos, damit die Notiz nicht leer bleibt
        info = self.tr("No lyrics found (neither local nor online).")
        rows = []
        if meta["album"]:
            rows.append(self.tr("Album:") + " " + meta["album"])
        if meta["length_ms"]:
            ms = meta["length_ms"]
            rows.append(self.tr("Length:") + " %d:%02d min" % (ms // 60000, (ms // 1000) % 60))
        if path:
            rows.append(self.tr("File:") + " " + Path(path).name)
        plain = head + "\n" + info + ("\n" + "\n".join(rows) if rows else "")
        html = ("<p>%s</p><p style='text-align:center'><i>%s</i></p>" % (_esc(head), _esc(info))
                + "".join("<p style='text-align:center'>%s</p>" % _esc(r) for r in rows))
        self._disp = None
        self.word_timer.stop()
        return (html, plain, -1, (tkey, suffix, "info", tuple(rows)), embed)

    def _lyric_rows(self, text, synced, status, pos_ms, words=None):
        """Liedtext-Zeilen als (klartext, html)-Paare, relativer Offset der aktuellen Zeile
        und Index des aktuellen Worts (nur mit Wort-Zeitstempeln, sonst -1).

        Die Markierung hängt am Zeitstempel (bzw. der Position in der SYLT-Liste), nicht
        am Text – sonst springt sie bei wiederholten Zeilen (Refrain) zum ersten Vorkommen.
        Der Offset zählt die Dokument-Zeichen (leere Zeilen = &nbsp; = 1 Zeichen, jeder
        Absatz = 1 Trennzeichen), damit QML den Cursor direkt setzen kann. words kommt aus
        dem lyricsfile von lrclib: [[zeilen_ms, [[wort_ms, wort], ...]], ...]; das aktuelle
        Wort der markierten Zeile wird zusätzlich unterstrichen.
        """
        wmap = {}
        for w in (words or []):
            try:
                wmap[int(w[0])] = w[1]
            except (TypeError, ValueError, IndexError):
                continue
        cur_ms = None
        if synced and status == "Playing" and pos_ms is not None:
            past = [s for s in synced if s[0] <= pos_ms]
            if past:
                cur_ms = past[-1][0]
        rows = []
        rel_offset = -1
        cur_word = -1
        pos = 0
        j = 0  # Zeiger in synced für Zeilen ohne Stempel (z. B. SYLT)
        for line in text.splitlines():
            m = LRC_RE.match(line.strip())
            if m:
                stamps = [int((int(mn) * 60 + float(rest.replace(":", "."))) * 1000)
                          for mn, rest in re.findall(r"\[(\d+):(\d+(?:[.:]\d+)?)\]", m.group(1))]
                disp = m.group(2).strip()
                hit = cur_ms is not None and cur_ms in stamps
                while j < len(synced) and synced[j][0] in stamps:
                    j += 1
            else:
                disp = line
                hit = False
                if synced and j < len(synced) and disp.strip() == synced[j][1].strip():
                    hit = cur_ms is not None and synced[j][0] == cur_ms
                    j += 1
            inner = _esc(disp) if disp else "&nbsp;"
            if hit and rel_offset < 0:
                rel_offset = pos
                wl = wmap.get(cur_ms) if cur_ms is not None else None
                if wl and "".join(w[1] for w in wl) == disp:
                    idx = -1
                    if pos_ms is not None:
                        for k, w in enumerate(wl):
                            if w[0] <= pos_ms:
                                idx = k
                    if idx >= 0:
                        cur_word = idx
                        inner = "".join("<u>%s</u>" % _esc(w[1]) if k == idx else _esc(w[1])
                                        for k, w in enumerate(wl))
                rows.append((disp, "<p style='margin:0;text-align:center'><b><span style='background-color:%s'>%s</span></b></p>"
                             % (self._highlight_bg(), inner)))
            else:
                rows.append((disp, "<p style='margin:0;text-align:center'>%s</p>" % inner))
            pos += len(disp if disp else "\xa0") + 1
        return rows, rel_offset, cur_word
