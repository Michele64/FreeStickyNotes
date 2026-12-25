#!/usr/bin/env python3
"""lyrics_online.py - Online-Lyrics-Suche bei lrclib.net (gemeinsam fuer Plasmoid und Qt-App).

Ablauf: erst /api/get (exakt: Artist, Titel, Album, Dauer), dann /api/search als
Fallback. NEU: Ein Treffer wird nur akzeptiert, wenn Künstler UND Titel plausibel zum Track
passen (titles_plausible, >= 0.8 je Feld) – sonst werden falsch zugeordnete Lyrics (z. B.
Cover-Versionen mit gleichem Titel oder bei fehlendem Künstler-Tag) nicht angezeigt.
Ist der Künstler des Tracks leer, ist keine zuverlässige Zuordnung möglich -> keine
Online-Lyrics. NEU: Getimte Treffer (syncedLyrics mit Zeitstempeln) werden bevorzugt –
liefert /api/get nur Ungetimtes, sucht /api/search nach einem getimten Treffer mit
passender Dauer (Toleranz max(3 s, 2 %); naechste Dauer gewinnt), damit die Zeilen-
markierung zur Aufnahme passt. Passt kein getimter Treffer, bleibt es beim Ungetimten
(bisheriges Verhalten).

Modul (Qt-App):   online_lyrics(artist, title, album, length_ms)
                  -> (text, synced, hit_artist, hit_title); (None, None, "", "") bei keinem
                  akzeptablen Treffer oder Fehler (z. B. offline).
CLI (Plasmoid):   lyrics_online.py <base64(json)>  mit {"artist","title","album","duration_ms"}
                  Ausgabe eine Zeile:  RESULT <base64(json)>  mit {"text","synced","ha","ht"}
                  (text null bei keinem akzeptablen Treffer).
"""
import base64
import difflib
import json
import re
import sys
import urllib.parse
import urllib.request

LRC_RE = re.compile(r"^((?:\[\d+:\d+(?:[.:]\d+)?\])+)(.*)$")


def parse_lrc(text):
    """Sortierte [[ms, zeile], ...] oder None (Port aus lyrics.py/lyrics.js)."""
    stamps = []
    for line in str(text).split("\n"):
        m = LRC_RE.match(line.strip())
        if not m:
            continue
        txt = m.group(2).strip()
        for mm in re.finditer(r"\[(\d+):(\d+(?:[.:]\d+)?)\]", m.group(1)):
            sec = float(mm.group(2).replace(":", "."))
            stamps.append([int(round((int(mm.group(1)) * 60 + sec) * 1000)), txt])
    if not stamps:
        return None
    stamps.sort(key=lambda s: s[0])
    return stamps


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

    def sim(a, b):
        a, b = _norm_title(a), _norm_title(b)
        if not a or not b:
            return 0.0
        return 1.0 if a == b else difflib.SequenceMatcher(None, a, b).ratio()

    return sim(meta_artist, hit_artist) >= 0.8 and sim(meta_title, hit_title) >= 0.8


def _http_json(url):
    """HTTP-GET mit JSON-Antwort (in Tests ersetzbar)."""
    req = urllib.request.Request(url, headers={"User-Agent": "freenotes/1.42"})
    with urllib.request.urlopen(req, timeout=8) as r:
        return json.loads(r.read().decode("utf-8"))


def _acceptable(data, artist, title):
    """Treffer brauchbar? Lyrics vorhanden UND Künstler/Titel plausibel zum Track."""
    if not data:
        return False
    raw = data.get("syncedLyrics") or data.get("plainLyrics") or ""
    if not raw.strip():
        return False
    return titles_plausible(artist, title, data.get("artistName") or "", data.get("trackName") or "")


def _synced_of(data):
    """Getimte Lyrics des Treffers als parse_lrc-Liste oder None (nur syncedLyrics)."""
    raw = (data or {}).get("syncedLyrics") or ""
    return parse_lrc(raw) if raw.strip() else None


def _duration_diff(data, length_ms):
    """|Dauer Treffer - Dauer Datei| in Sekunden; None, wenn nicht vergleichbar."""
    d = (data or {}).get("duration")
    if not length_ms or not d:
        return None
    return abs(float(d) - length_ms / 1000.0)


def _duration_ok(data, length_ms):
    """Dauer des getimten Treffers passt zur Datei? Toleranz max(3 s, 2 %) – nur wenn
    beide Seiten eine Dauer kennen, sonst wird nicht ausgeschlossen."""
    diff = _duration_diff(data, length_ms)
    if diff is None:
        return True
    return diff <= max(3.0, 0.02 * (length_ms / 1000.0))


def online_lyrics(artist, title, album, length_ms):
    """Sucht Online-Lyrics; gibt (text, synced, hit_artist, hit_title) zurueck.

    Nur plausible Treffer werden akzeptiert (siehe Modul-Doku); bei leerem Künstler des
    Tracks ist keine Zuordnung moeglich und es gibt keine Online-Lyrics. Getimte Treffer
    werden bevorzugt: Hat /api/get nur Ungetimtes, wird in /api/search nach einem
    getimten Treffer mit passender Dauer gesucht (naechste Dauer gewinnt); findet sich
    keiner, bleibt es beim ungetimten Treffer."""
    params = {"artist_name": artist or "", "track_name": title or ""}
    if album:
        params["album_name"] = album
    if length_ms:
        params["duration"] = str(int(length_ms) // 1000)
    get_data = None
    try:
        get_data = _http_json("https://lrclib.net/api/get?" + urllib.parse.urlencode(params))
    except Exception:
        get_data = None
    plain_fallback = None
    if _acceptable(get_data, artist, title):
        synced = _synced_of(get_data)
        if synced:
            return (get_data.get("syncedLyrics"), synced,
                    get_data.get("artistName") or "", get_data.get("trackName") or "")
        plain_fallback = get_data   # ungetimt: ggf. durch getimten Such-Treffer ersetzen
    # Suche: getimte Treffer mit passender Dauer bevorzugen (naechste Dauer gewinnt)
    best = None        # (diff, data) der getimten Kandidaten
    plain_hit = None   # erster plausibler ungetimter Treffer
    try:
        q = urllib.parse.urlencode({"track_name": title or "", "artist_name": artist or ""})
        hits = _http_json("https://lrclib.net/api/search?" + q)
        for h in hits:
            if not _acceptable(h, artist, title):
                continue
            synced = _synced_of(h)
            if synced:
                if not _duration_ok(h, length_ms):
                    continue
                diff = _duration_diff(h, length_ms)
                diff = diff if diff is not None else 0.0
                if best is None or diff < best[0]:
                    best = (diff, h, synced)
            elif plain_hit is None:
                plain_hit = h
    except Exception:
        pass
    if best is not None:
        h, synced = best[1], best[2]
        return h.get("syncedLyrics"), synced, h.get("artistName") or "", h.get("trackName") or ""
    fallback = plain_fallback or plain_hit
    if fallback is not None:
        raw = fallback.get("syncedLyrics") or fallback.get("plainLyrics") or ""
        return raw, parse_lrc(raw), fallback.get("artistName") or "", fallback.get("trackName") or ""
    return None, None, "", ""


def main(argv):
    if len(argv) < 2:
        print("usage: lyrics_online.py <base64(json)>", file=sys.stderr)
        return 2
    try:
        p = json.loads(base64.b64decode(argv[1]).decode("utf-8"))
        text, synced, ha, ht = online_lyrics(p.get("artist") or "", p.get("title") or "",
                                             p.get("album") or "", p.get("duration_ms") or 0)
    except Exception as e:
        print("Fehler: %s" % e, file=sys.stderr)
        text, synced, ha, ht = None, None, "", ""
    out = {"text": text, "synced": synced, "ha": ha, "ht": ht}
    print("RESULT " + base64.b64encode(json.dumps(out, ensure_ascii=False).encode("utf-8")).decode("ascii"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
