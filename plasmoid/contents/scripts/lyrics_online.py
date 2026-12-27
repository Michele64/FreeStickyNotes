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
(bisheriges Verhalten). NEU: Bei getimten Treffern kommen die Strophen-Leerzeilen aus
plainLyrics mit (Absaetze, nur wenn beide Fassungen zeilengleich sind) und die Wort-
Zeitstempel aus dem lyricsfile-Feld (YAML), damit die aktuelle Zeile wortgenau markiert
werden kann.

Modul (Qt-App):   online_lyrics(artist, title, album, length_ms)
                  -> (text, synced, words, hit_artist, hit_title)
                  words = [[zeilen_ms, [[wort_ms, wort], ...]], ...] oder None;
                  (None, None, None, "", "") bei keinem akzeptablen Treffer oder Fehler.
CLI (Plasmoid):   lyrics_online.py <base64(json)>  mit {"artist","title","album","duration_ms"}
                  Ausgabe eine Zeile:  RESULT <base64(json)>  mit {"text","synced","words","ha","ht"}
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


def _yaml_unquote(v):
    """Einfache YAML-Skalare (nur das, was lrclib im lyricsfile schreibt) entquoten."""
    v = v.strip()
    if len(v) >= 2 and v[0] == "'" and v[-1] == "'":
        return v[1:-1].replace("''", "'")
    if len(v) >= 2 and v[0] == '"' and v[-1] == '"':
        return v[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    return v


def parse_lyricsfile(text):
    """Zeilen und Wort-Zeitstempel aus dem lrclib-'lyricsfile' (YAML) lesen.

    Rueckgabe: [{"text": str, "start_ms": int|None, "words": [{"text","start_ms"}]}, ...]
    in Dateireihenfolge (leere Liste, wenn nichts passt). Bewusst ein eigener, kleiner
    Zerleger: PyYAML ist im Plasmoid nicht garantiert vorhanden, das Format ist fest.
    """
    lines, cur, word, in_words = [], None, None, False
    for raw in str(text or "").splitlines():
        s = raw.rstrip()
        m = re.match(r"^- text:\s*(.*)$", s)
        if m:
            cur = {"text": _yaml_unquote(m.group(1)), "start_ms": None, "words": []}
            lines.append(cur)
            word, in_words = None, False
            continue
        if re.match(r"^\s+words:\s*$", s):
            in_words = True
            continue
        m = re.match(r"^(\s+)- text:\s*(.*)$", s)
        if m and cur is not None and in_words:
            word = {"text": _yaml_unquote(m.group(2)), "start_ms": None}
            cur["words"].append(word)
            continue
        m = re.match(r"^(\s+)start_ms:\s*(\d+)\s*$", s)
        if m and cur is not None:
            if word is not None and len(m.group(1)) >= 4:
                word["start_ms"] = int(m.group(2))
            else:
                cur["start_ms"] = int(m.group(2))
    return lines


def words_by_start(synced, lyricsfile):
    """Wort-Zeitstempel den getimten Zeilen zuordnen.

    Rueckgabe: [[zeilen_ms, [[wort_ms, wort], ...]], ...] oder None. Die YAML-Zeilen
    werden in Reihenfolge gesucht (Texte sind identisch; Refrains wiederholen sich) und
    nur uebernommen, wenn die Woerter die Zeile exakt ergeben.
    """
    rows = parse_lyricsfile(lyricsfile)
    if not synced or not rows:
        return None
    out, i = [], 0
    for ms, line in synced:
        text = str(line).strip()
        if not text:
            continue
        j = i
        while j < len(rows) and rows[j]["text"].strip() != text:
            j += 1
        if j >= len(rows):
            break
        i = j + 1
        ws = [[w["start_ms"], w["text"]] for w in rows[j]["words"] if w["start_ms"] is not None]
        if ws and "".join(w[1] for w in ws) == text:
            out.append([ms, ws])
    return out or None


def with_stanza_breaks(synced_text, plain):
    """Leerzeilen aus plainLyrics in die getimte Fassung uebernehmen (Absaetze).

    lrclib liefert syncedLyrics ohne Leerzeilen, plainLyrics dagegen mit Strophen.
    Uebernommen wird nur, wenn beide Fassungen Zeile fuer Zeile gleich sind; sonst
    bleibt der Text unveraendert (andere Transkription).
    """
    if not synced_text or not plain:
        return synced_text
    plain_lines = [l.strip() for l in str(plain).splitlines()]
    stamped = [l for l in str(synced_text).splitlines() if l.strip()]
    texts, empty_stamped = [], []
    for l in stamped:
        m = LRC_RE.match(l.strip())
        if not m:
            return synced_text                     # Metadaten/unklare Zeile: nichts anfassen
        t = m.group(2).strip()
        (texts if t else empty_stamped).append(l)
    plain_texts = [l for l in plain_lines if l]
    synced_texts = [LRC_RE.match(l.strip()).group(2).strip() for l in texts]
    if len(plain_texts) != len(synced_texts) or not synced_texts:
        return synced_text
    if any(p != s for p, s in zip(plain_texts, synced_texts)):
        return synced_text
    out, k = [], 0
    for l in plain_lines:
        if l:
            out.append(texts[k])
            k += 1
        else:
            out.append("")
    out.extend(empty_stamped)
    return "\n".join(out)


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


def _synced_text_of(data, synced):
    """Anzeigetext der getimten Fassung: Strophen-Leerzeilen aus plainLyrics uebernommen,
    falls beide Fassungen zeilengleich sind (sonst unveraendert)."""
    raw = (data or {}).get("syncedLyrics") or ""
    return with_stanza_breaks(raw, (data or {}).get("plainLyrics") or "")


def _words_of(data, synced):
    """Wort-Zeitstempel des Treffers (aus dem lyricsfile) passend zur getimten Fassung."""
    return words_by_start(synced, (data or {}).get("lyricsfile") or "")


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
    """Sucht Online-Lyrics; gibt (text, synced, words, hit_artist, hit_title) zurueck.

    Nur plausible Treffer werden akzeptiert (siehe Modul-Doku); bei leerem Künstler des
    Tracks ist keine Zuordnung moeglich und es gibt keine Online-Lyrics. Getimte Treffer
    werden bevorzugt: Hat /api/get nur Ungetimtes, wird in /api/search nach einem
    getimten Treffer mit passender Dauer gesucht (naechste Dauer gewinnt); findet sich
    keiner, bleibt es beim ungetimten Treffer.
    text kommt bei getimten Treffern mit den Strophen-Leerzeilen aus plainLyrics,
    words enthaelt die Wort-Zeitstempel aus dem lyricsfile (None, wenn es keine gibt)."""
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
            return (_synced_text_of(get_data, synced), synced, _words_of(get_data, synced),
                    get_data.get("artistName") or "", get_data.get("trackName") or "")
        plain_fallback = get_data   # ungetimt: ggf. durch getimten Such-Treffer ersetzen
    # Suche: getimte Treffer mit passender Dauer bevorzugen (naechste Dauer gewinnt)
    best = None        # (diff, data, synced) der getimten Kandidaten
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
        return (_synced_text_of(h, synced), synced, _words_of(h, synced),
                h.get("artistName") or "", h.get("trackName") or "")
    fallback = plain_fallback or plain_hit
    if fallback is not None:
        raw = fallback.get("syncedLyrics") or fallback.get("plainLyrics") or ""
        return (raw, parse_lrc(raw), None,
                fallback.get("artistName") or "", fallback.get("trackName") or "")
    return None, None, None, "", ""


def main(argv):
    if len(argv) < 2:
        print("usage: lyrics_online.py <base64(json)>", file=sys.stderr)
        return 2
    try:
        p = json.loads(base64.b64decode(argv[1]).decode("utf-8"))
        text, synced, words, ha, ht = online_lyrics(p.get("artist") or "", p.get("title") or "",
                                                    p.get("album") or "", p.get("duration_ms") or 0)
    except Exception as e:
        print("Fehler: %s" % e, file=sys.stderr)
        text, synced, words, ha, ht = None, None, None, "", ""
    out = {"text": text, "synced": synced, "words": words, "ha": ha, "ht": ht}
    print("RESULT " + base64.b64encode(json.dumps(out, ensure_ascii=False).encode("utf-8")).decode("ascii"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
