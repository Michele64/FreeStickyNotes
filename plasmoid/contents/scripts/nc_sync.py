#!/usr/bin/env python3
"""Free Sticky Notes - Abgleich der Notizen mit Nextcloud (WebDAV). Nur Python-Standardbibliothek.

Aufbau auf dem Server (Ordner frei wählbar, Standard "FreeStickyNotes"):
    <Ordner>/notes/<id>.json     eine Datei pro Notiz (Text, HTML, Farbe, Schriftgröße)
    <Ordner>/images/<name>       eingefügte Bilder

Abgeglichen wird nur der Inhalt. Position, Größe, Pin und Anzeige bleiben pro Rechner.
Zusammenführung pro Notiz mit lokalem Stand (sync-state.json): Wurde nur eine Seite geändert,
wird sie übernommen; wurden beide geändert, gewinnt die Serverfassung, die lokale Fassung bleibt
als eigene Notiz erhalten (nichts geht verloren). Löschungen werden an die andere Seite weitergegeben.

Optional (Einstellung "Notes-App"): zusätzlich werden die Texte der abgeglichenen Notizen einseitig als .md-Dateien in den Unterordner
<Notes-Ordner>/FreeStickyNotes/ geschrieben, damit die Nextcloud-Notes-App sie als Kategorie anzeigt. Es werden nur eigene Dateien
angelegt, geändert oder gelöscht (Stand: mirror.json im Sync-Ordner); vorhandene Notes-App-Notizen bleiben unberührt. Ändert jemand den
Text einer solchen Datei in der Notes-App, wird er zurück in die Haftnotiz übernommen (Umbenennen erkennt die Datei-ID von Nextcloud).

Aufruf (Plasmoid):  printf %s <base64-JSON> | python3 nc_sync.py --data-dir ORDNER
Eingabe:  {"cfg": {"url","user","password","folder","instanceTag"}, "notes": [{id,text,html,color,fs}, ...]}
          "password" darf fehlen (Plasmoid): Dann wird es über "instanceTag" aus appletsrc gelesen,
          damit es nicht in der Prozessliste auftaucht. Die Qt-App übergibt es direkt.
Ausgabe:  Base64 von {"ok", "error", "detail", "updated", "added", "removed", "stats"}
"""
import base64
import difflib
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path

TOKEN = "fsn-img:"                 # Platzhalter für den lokalen Bilderordner in der HTML-Fassung auf dem Server
IMG_RE = re.compile(r'(src=")((?:[^"]*?/)?images/)([^"/]+)(")')
TOK_RE = re.compile(r'(src=")' + re.escape(TOKEN) + r'([^"]+)(")')
DAV = "{DAV:}"


class SyncError(Exception):
    def __init__(self, code, detail=""):
        Exception.__init__(self, code)
        self.code = code
        self.detail = detail


# ---------------------------------------------------------------- WebDAV
class Dav:
    def __init__(self, url, user, password, folder, timeout=30):
        url = (url or "").strip().rstrip("/")
        if not url or not user:
            raise SyncError("config")
        # URL validieren: HTTPS erzwingen (Basic Auth wäre bei HTTP im Klartext),
        # wohlgeformte URL mit Host verlangen, keine eingebetteten Credentials erlauben.
        try:
            parsed = urllib.parse.urlparse(url)
        except ValueError:
            raise SyncError("config", "Ungültige Server-Adresse")
        if parsed.scheme != "https":
            raise SyncError("config", "Nur HTTPS-Verbindungen sind erlaubt (Basic Auth wäre bei HTTP im Klartext lesbar)")
        if not parsed.hostname:
            raise SyncError("config", "Server-Adresse ohne Hostname")
        if parsed.username or parsed.password:
            raise SyncError("config", "Server-Adresse darf keine Zugangsdaten enthalten (bitte separat eingeben)")
        if "/remote.php/" in url or "/dav/" in url + "/":
            base = url
        else:
            base = url + "/remote.php/dav/files/" + urllib.parse.quote(user)
        parts = [p for p in re.split(r"[\\/]+", folder or "FreeStickyNotes") if p]
        self.base = base + "/" + "/".join(urllib.parse.quote(p) for p in (parts or ["FreeStickyNotes"]))
        tok = base64.b64encode(("%s:%s" % (user, password)).encode("utf-8")).decode("ascii")
        self.auth = "Basic " + tok
        self.timeout = timeout

    def request(self, method, rel, data=None, headers=None, ok=(200, 201, 204, 207)):
        url = self.base + (("/" + rel) if rel else "")
        h = {"Authorization": self.auth, "User-Agent": "FreeStickyNotes-sync"}
        h.update(headers or {})
        req = urllib.request.Request(url, data=data, method=method, headers=h)
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                return r.status, r.headers, r.read()
        except urllib.error.HTTPError as e:
            body = e.read()
            if e.code in ok:
                return e.code, e.headers, body
            if e.code == 401:
                raise SyncError("auth")
            if e.code == 423:
                raise SyncError("locked", "HTTP 423 bei %s %s" % (method, urllib.parse.unquote(rel or "/")))
            if e.code == 403:
                raise SyncError("server", "HTTP 403 bei %s %s" % (method, urllib.parse.unquote(rel or "/")))
            raise SyncError("http", "HTTP %d bei %s %s" % (e.code, method, urllib.parse.unquote(rel or "/"))) if e.code != 412 else SyncError("precondition")
        except urllib.error.URLError as e:
            raise SyncError("network", str(getattr(e, "reason", e)))
        except (OSError, ValueError) as e:
            raise SyncError("network", str(e))

    def mkcol(self, rel):
        # 405 = existiert schon
        self.request("MKCOL", rel, ok=(201, 405))

    def folder_etag(self, rel):
        """ETag des Ordners (ändert sich bei Nextcloud, sobald sich darin etwas ändert); "" wenn nicht ermittelbar."""
        body = b'<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>'
        st, _, data = self.request("PROPFIND", rel, data=body, headers={"Depth": "0", "Content-Type": "application/xml"}, ok=(207, 404))
        if st == 404:
            return ""
        try:
            e = ET.fromstring(data).find(DAV + "response/" + DAV + "propstat/" + DAV + "prop/" + DAV + "getetag")
        except ET.ParseError:
            return ""
        return (e.text or "") if e is not None else ""

    def listing(self, rel):
        """{Dateiname: etag} eines Ordners; leer, wenn der Ordner fehlt."""
        body = (b'<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:resourcetype/></d:prop></d:propfind>')
        st, _, data = self.request("PROPFIND", rel, data=body, headers={"Depth": "1", "Content-Type": "application/xml"}, ok=(207, 404))
        if st == 404:
            return {}
        out = {}
        root = ET.fromstring(data)
        for r in root.iter(DAV + "response"):
            href = urllib.parse.unquote(r.findtext(DAV + "href") or "")
            if href.endswith("/"):
                continue                                # Ordner selbst
            etag = ""
            for ps in r.iter(DAV + "propstat"):
                e = ps.find(DAV + "prop/" + DAV + "getetag")
                if e is not None and e.text:
                    etag = e.text
            out[href.rsplit("/", 1)[-1]] = etag
        return out

    def listing_full(self, rel):
        """{Dateiname: (etag, Datei-ID)} eines Ordners; die Datei-ID bleibt auch beim Umbenennen gleich (Nextcloud)."""
        body = (b'<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns"><d:prop><d:getetag/><d:resourcetype/><oc:fileid/></d:prop></d:propfind>')
        st, _, data = self.request("PROPFIND", rel, data=body, headers={"Depth": "1", "Content-Type": "application/xml"}, ok=(207, 404))
        if st == 404:
            return {}
        out = {}
        for r in ET.fromstring(data).iter(DAV + "response"):
            href = urllib.parse.unquote(r.findtext(DAV + "href") or "")
            if href.endswith("/"):
                continue
            etag = fid = ""
            for ps in r.iter(DAV + "propstat"):
                e = ps.find(DAV + "prop/" + DAV + "getetag")
                if e is not None and e.text:
                    etag = e.text
                f = ps.find(DAV + "prop/{http://owncloud.org/ns}fileid")
                if f is not None and f.text:
                    fid = f.text
            out[href.rsplit("/", 1)[-1]] = (etag, fid)
        return out

    def get(self, rel):
        return self.request("GET", rel)[2]

    def put(self, rel, data, if_match=None):
        h = {}
        if if_match:
            h["If-Match"] = if_match
        _, hd, _ = self.request("PUT", rel, data=data, headers=h)
        return hd.get("OC-ETag") or hd.get("ETag") or ""

    def delete(self, rel):
        self.request("DELETE", rel, ok=(200, 204, 404))


# ---------------------------------------------------------------- Notizen
def _home():
    return Path.home().as_posix().rstrip("/")


def home_tok(s):
    """Datei-Adressen im eigenen Home-Ordner (file:///home/<Benutzer>/…) durch file://~/… ersetzen: gleicher Inhalt auf jedem Rechner/Benutzer."""
    if not s or "file://" not in s:
        return s or ""
    h = _home()
    for v in {h, urllib.parse.quote(h)}:
        s = s.replace("file://" + ("" if v.startswith("/") else "/") + v + "/", "file://~/")
    return s


def home_loc(s):
    """Umkehrung von home_tok: ~ durch den Home-Ordner dieses Rechners ersetzen."""
    if not s or "file://~/" not in s:
        return s or ""
    h = _home()
    return s.replace("file://~/", "file://" + ("" if h.startswith("/") else "/") + h + "/")


# ---------------------------------------------------------------- Plasma-Konfiguration (Passwort)
# Das Plasmoid übergibt das Nextcloud-Passwort nicht mehr im Payload: Der Aufruf läuft über ein Shell-
# Kommando und stünde damit samt Passwort in der Prozessliste, für alle lokalen Benutzer lesbar. main.qml
# vergibt stattdessen pro Widget-Instanz eine Kennung (syncInstanceTag); dieses Skript findet darüber die
# passende Gruppe in appletsrc und liest syncPassword selbst. Die Qt-App übergibt das Passwort weiterhin
# direkt (cfg["password"]), dort läuft der Abgleich im eigenen Prozess.


def kcfg_unescape(v):
    """KConfig-INI-Escapes auflösen (\\\\, \\n, \\t, \\r, \\s)."""
    out = []
    i = 0
    while i < len(v):
        if v[i] == "\\" and i + 1 < len(v):
            n = v[i + 1]
            out.append({"n": "\n", "t": "\t", "r": "\r", "s": " ", "\\": "\\"}.get(n, n))
            i += 2
        else:
            out.append(v[i])
            i += 1
    return "".join(out)


def plasma_groups(path):
    """Liste (Gruppenname, {Schlüssel: Wert}) für alle Gruppen einer KConfig-INI-Datei."""
    out = []
    group = None
    entries = {}
    try:
        lines = path.read_text("utf-8", "replace").splitlines()
    except OSError:
        lines = []
    for line in lines:
        if line.startswith("[") and line.endswith("]"):
            if group is not None:
                out.append((group, entries))
            group, entries = line[1:-1], {}
        elif group is not None and "=" in line and not line.startswith("#"):
            k, v = line.split("=", 1)
            entries[kcfg_unescape(k)] = kcfg_unescape(v)
    if group is not None:
        out.append((group, entries))
    return out


_PLASMA_CACHE = {}          # tag -> (mtime der appletsrc, Gruppenname)


def plasma_password(tag, timeout=8.0):
    """syncPassword der Widget-Instanz mit syncInstanceTag == tag aus appletsrc lesen.
    Wartet kurz, falls Plasma die Konfiguration gerade erst geändert hat und noch nicht geschrieben hat.
    Ist die Datei länger unverändert und die Kennung unbekannt, kommt sofort "" zurück."""
    if not tag:
        return ""
    path = Path.home() / ".config" / "plasma-org.kde.plasma.desktop-appletsrc"
    deadline = time.time() + timeout
    while True:
        try:
            mtime = path.stat().st_mtime
        except OSError:
            mtime = None
        groups = plasma_groups(path)
        hit = _PLASMA_CACHE.get(tag)
        if hit and hit[0] == mtime:                    # bekannte Gruppe: gezielt nachsehen
            for g, entries in groups:
                if g == hit[1]:
                    return entries.get("syncPassword") or ""
        for g, entries in groups:                      # sonst (oder nach Änderungen): alles durchsuchen
            if entries.get("syncInstanceTag") == tag:
                _PLASMA_CACHE[tag] = (mtime, g)
                return entries.get("syncPassword") or ""
        fresh = mtime is not None and time.time() - mtime < 30
        if not fresh or time.time() >= deadline:
            return ""
        time.sleep(0.25)


def settings_password(data_dir, password):
    """Passwort in settings.json ergänzen (0600). QML schreibt die Datei ohne Passwort (Shell-Aufruf,
    Prozessliste), dieses Skript ergänzt es lokal, damit Sicherung/Wiederherstellung weiter funktioniert."""
    try:
        p = Path(data_dir) / "settings.json"
        try:
            o = json.loads(p.read_text("utf-8"))
        except (OSError, ValueError):
            o = {}
        if o.get("syncPassword") == password:
            return
        o["syncPassword"] = password
        tmp = p.with_name(p.name + ".tmp")
        fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(json.dumps(o, ensure_ascii=False, indent=1))
        os.replace(str(tmp), str(p))
        os.chmod(str(p), 0o600)
    except Exception:
        pass


def tokenize(html):
    """Lokale Bild-URLs (…/images/NAME) durch den Platzhalter ersetzen."""
    return IMG_RE.sub(lambda m: m.group(1) + TOKEN + m.group(3) + m.group(4), html or "")


def localize(html, img_prefix):
    return TOK_RE.sub(lambda m: m.group(1) + img_prefix + m.group(2) + m.group(3), html or "")


def image_names(html):
    return [urllib.parse.unquote(m.group(2)) for m in TOK_RE.finditer(html or "")]


def content_of(n):
    return {"text": home_tok(n.get("text") or ""), "html": home_tok(tokenize(n.get("html") or "")),
            "color": n.get("color") or "", "fs": int(n.get("fs") or 15)}


def canon(html):
    """HTML auf das Wesentliche verkürzen (nur zum Vergleichen): Qt schreibt dieselbe Notiz je nach Fenstergröße, Version und
    Ladevorgang etwas anders (Stilangaben, Bildbreiten, Leerraum). Das darf keine Änderung vortäuschen."""
    m = re.search(r"<body[^>]*>(.*)</body>", html or "", re.S)
    h = m.group(1) if m else (html or "")
    h = re.sub(r'\s(?:style|width|height|class|align|dir)="[^"]*"', "", h)
    h = re.sub(r"\s+", " ", h).strip()
    return re.sub(r"<p>\s*</p>", "", h)


def content_hash(c):
    return hashlib.sha1(json.dumps([c["text"], canon(c["html"]), c["color"], c["fs"]], ensure_ascii=False).encode("utf-8")).hexdigest()


def is_empty(c):
    return c["text"].strip() == "" and "<img" not in c["html"]


def lk(line):
    """Vergleichsschlüssel einer Zeile: ohne Leerraum, Markdown-Zeichen und leere Tabellenzellen am Ende."""
    return re.sub(r"\|+$", "|", re.sub(r"[*_~`\\]", "", squash(line)))


def merge_content(rc, lc, label="Anderes Gerät"):
    """Konflikt (beide Seiten geändert). Sind die Fassungen einander ähnlich, bleiben gleiche Zeilen einmal stehen; nur abweichende
    Stellen werden untereinander geschrieben: erst die lokale Fassung, dann eine Zeile \"------ <label> -------\" und die Fassung
    der anderen Seite. Zeilen, die nur auf einer Seite vorkommen, bleiben einfach erhalten; reine Formatunterschiede (fett, leere
    Tabellenzellen) übernimmt die andere Seite. Sind die Fassungen sehr verschieden: Serverfassung, Trennlinie, lokale Fassung."""
    A = (rc["text"] or "").split("\n")
    B = (lc["text"] or "").split("\n")
    sm = difflib.SequenceMatcher(None, [squash(x) for x in A], [squash(x) for x in B], autojunk=False)
    if sm.ratio() >= 0.4:
        out = []
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag in ("equal", "delete"):
                out.extend(A[i1:i2])
            elif tag == "insert":
                out.extend(B[j1:j2])
            else:                                                        # replace: beide Seiten haben hier etwas anderes
                if [lk(x) for x in A[i1:i2]] == [lk(x) for x in B[j1:j2]]:
                    out.extend(A[i1:i2])                                 # nur Formatierung anders
                else:
                    out.extend(B[j1:j2])
                    out.append("------ %s -------" % label)
                    out.extend(A[i1:i2])
        text = "\n".join(out)
        return {"text": text, "html": text_to_html(text, rc["fs"]), "color": rc["color"], "fs": rc["fs"]}
    text = rc["text"].rstrip() + "\n\n---\n\n" + lc["text"].lstrip()
    m = re.search(r"<body[^>]*>(.*)</body>", lc["html"] or "", re.S)
    lbody = m.group(1) if m else (lc["html"] or "")
    rh = rc["html"] or ""
    i = rh.rfind("</body>")
    html = (rh[:i] + "<hr />" + lbody + rh[i:]) if i >= 0 else (rh + "<hr />" + lbody)
    return {"text": text, "html": html, "color": rc["color"], "fs": rc["fs"]}

# ---------------------------------------------------------------- Spiegelung in die Notes-App
MIRROR_SUB = "FreeStickyNotes"
IMGREF_RE = re.compile(r"\]\(img:([^)\s]+)\)")
IMGMD_RE = re.compile(r"!\[[^\]\n]*\]\([^)\n]*\)")                   # Markdown-Bild
RELIMG_RE = re.compile(r"\]\((?:[^)\s]*?/)?images/([^)\s/]+)\)")      # auch ohne Pfadanfang (LibreOffice u. a. kürzen den Link)      # relativer Link auf das Bild im Sync-Ordner


def _b36(n):
    d = "0123456789abcdefghijklmnopqrstuvwxyz"
    s = ""
    while n:
        n, r = divmod(n, 36)
        s = d[r] + s
    return s or "0"


def mirror_title(text):
    """Dateiname (ohne .md) aus der ersten nicht leeren Zeile der Notiz."""
    for line in (text or "").splitlines():
        line = re.sub(r"!\[[^\]]*\]\([^)]*\)", "", line)              # Bilder zählen nicht als Titel
        line = re.sub(r"^[#>*\-\s]+", "", line).strip()
        if line:
            break
    else:
        line = ""
    line = re.sub(r'[\\/:*?"<>|\x00-\x1f]', " ", line)
    line = re.sub(r"\s+", " ", line).strip(" .")
    return line[:60].strip(" .") or "Notiz"


def mirror_paths(cfg):
    base_folder = [p for p in re.split(r"[\\/]+", cfg.get("notesFolder") or "Notes") if p] or ["Notes"]
    target = "/".join(base_folder + [MIRROR_SUB])
    sync_parts = [p for p in re.split(r"[\\/]+", cfg.get("folder") or "FreeStickyNotes") if p] or ["FreeStickyNotes"]
    # Bilder: relativer Link von <Notes-Ordner>/FreeStickyNotes/ zum Bilderordner im Sync-Ordner (liegt im selben Nextcloud-Dateibaum)
    tparts = target.split("/")
    c = 0
    while c < len(tparts) and c < len(sync_parts) and tparts[c] == sync_parts[c]:
        c += 1
    img_rel = "../" * (len(tparts) - c) + "".join(urllib.parse.quote(p) + "/" for p in sync_parts[c:]) + "images/"      # kürzester relativer Weg von der .md zum Bilderordner
    return base_folder, target, img_rel


def norm_md(s):
    """Nur zum Vergleichen: Zeilenenden, Leerzeichen am Zeilenende, mehrfache Leerzeilen."""
    s = (s or "").replace("\r\n", "\n").replace("\r", "\n")
    s = "\n".join(l.rstrip() for l in s.split("\n"))
    return re.sub(r"\n{3,}", "\n\n", s).strip()


def squash(text):
    """Nur zum Vergleichen: ohne jede Art von Leerraum, damit Umformatierungen (Leerzeilen, Zeilenenden) nie als Änderung zählen."""
    return re.sub(r"\s+", "", re.sub(r"!\[[^\]]*\]\(", "![](", text or ""))     # Alt-Text von Bildern zählt nicht


def thash(text):
    return hashlib.sha1(squash(text).encode("utf-8")).hexdigest()


_TROW = re.compile(r"^\s*\|.*\|\s*$")
_TSEP = re.compile(r"^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$")


def md_from_text(text, img_rel):
    """Notiztext -> Inhalt der .md-Datei. Jede Zeile wird ein eigener Absatz (Leerzeile dazwischen), weil
    LibreOffice einfache Zeilenumbrueche sonst als Leerzeichen liest und beim Speichern zusammenzieht.
    Bild-Platzhalter werden als relativer Link geschrieben."""
    md = IMGREF_RE.sub(lambda m: "](" + img_rel + urllib.parse.quote(m.group(1)) + ")", text or "")
    md = md.replace("\r\n", "\n").strip("\n")
    md = re.sub(r"(?m)^([ \t]*)☐ ", r"\1- [ ] ", md)                  # Checkboxen und Listen der Haftnotiz -> Markdown
    md = re.sub(r"(?m)^([ \t]*)☑ ", r"\1- [x] ", md)
    md = re.sub(r"(?m)^([ \t]*)• ", r"\1- ", md)
    md = re.sub(r"\n+", lambda m: "\n" * (2 * len(m.group(0))), md)
    md = re.sub(r"(?m)^([ \t]*\|.*\|[ \t]*)\n\n(?=[ \t]*\|.*\|[ \t]*$)", r"\1\n", md)     # Tabellenzeilen bleiben zusammen
    out, L = [], md.split("\n")
    for k, l in enumerate(L):
        out.append(l)
        if (_TROW.match(l) and (k == 0 or not _TROW.match(L[k - 1])) and k + 1 < len(L) and _TROW.match(L[k + 1])
                and not (_TSEP.match(L[k + 1]) and "|" in L[k + 1])):
            out.append("| " + " | ".join(["---"] * len(_cells(l))) + " |")          # Markdown braucht eine Trennzeile unter dem Tabellenkopf
    return "\n".join(out) + "\n"


def text_from_md(md):
    """Inhalt der .md-Datei -> Notiztext (Umkehrung von md_from_text; einfache Umbrueche aus aelteren Dateien bleiben erhalten)."""
    md = (md or "").replace("\r\n", "\n").replace("\r", "\n")
    md = "\n".join(l.rstrip() for l in md.split("\n"))
    md = re.sub(r"\\([\\`*_#\[\]<>~])", r"\1", md)   # LibreOffice maskiert Sonderzeichen (\#, \*, \_ ...)
    md = RELIMG_RE.sub(lambda m: "](img:" + urllib.parse.unquote(m.group(1)) + ")", md)
    md = re.sub(r"\n{2,}", lambda m: "\n" * (len(m.group(0)) // 2), md)
    md = re.sub(r"(?m)^([ \t]*)[-*+] \[[xX]\] ?", r"\1☑ ", md)         # Markdown-Checkboxen und -Listen -> Zeichen der Haftnotiz
    md = re.sub(r"(?m)^([ \t]*)[-*+] \[ \] ?", r"\1☐ ", md)
    md = re.sub(r"(?m)^([ \t]*)[-*+] (?=\S)", r"\1• ", md)
    LL = md.split("\n")
    md = "\n".join(l for k, l in enumerate(LL) if not (k and _TSEP.match(l) and "|" in l and _TROW.match(LL[k - 1]) and not (_TSEP.match(LL[k - 1]) and "|" in LL[k - 1])))   # Tabellen-Trennzeile (z. B. | - | - |) gehört nicht zum Notiztext
    return md.strip("\n")


def md_ok(body):
    """Hat die Datei das Standardformat (Absätze durch Leerzeilen, keine harten Umbrüche mit Leerzeichen)? Listenpunkte dürfen direkt aufeinander folgen."""
    L = (body or "").replace("\r\n", "\n").split("\n")
    for i, l in enumerate(L):
        if l.strip() and l.endswith("  "):
            return False
        if i and l.strip() and L[i - 1].strip() and not re.match(r"\s*(?:[-*+]|\d+[.)])\s|\s*\|", l):
            return False
    return True


def _inline_html(line):
    """Eine Textzeile (Mini-Markdown wie in md.js: **fett**, *kursiv*, [Text](URL), ![](img:NAME)) -> Qt-HTML."""
    h = line.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    h = re.sub(r"!\[[^\]\n]*\]\(img:([^)\s]+)\)", lambda m: '<img src="' + TOKEN + m.group(1).replace('"', "%22") + '" />', h)
    h = re.sub(r"!\[[^\]\n]*\]\(([^)\s]+)\)", lambda m: '<img src="' + m.group(1).replace('"', "%22") + '" />', h)
    h = re.sub(r"\[([^\]\n]+)\]\(([^)\s]+)\)", lambda m: '<a href="' + m.group(2).replace('"', "%22") + '">' + m.group(1) + "</a>", h)
    codes = []
    h = re.sub(r"`([^`\n]+)`", lambda m: (codes.append('<span style=" font-family:monospace;">' + m.group(1) + "</span>") or "\x01%d\x02" % (len(codes) - 1)), h)
    h = re.sub(r"~~(\S(?:[^~]*\S)?)~~", r'<span style=" text-decoration: line-through;">\1</span>', h)
    h = re.sub(r"(?<![\w_])__(\S(?:[^_]*\S)?)__(?![\w_])", r"**\1**", h)
    h = re.sub(r"(?<![\w_])_(\S(?:[^_]*\S)?)_(?![\w_])", r"*\1*", h)
    h = re.sub(r"\*\*\*(\S(?:[^*]*\S)?)\*\*\*", r'<span style=" font-weight:700; font-style:italic;">\1</span>', h)
    h = re.sub(r"\*\*(\S(?:[^*]*\S)?)\*\*", r'<span style=" font-weight:700;">\1</span>', h)
    h = re.sub(r"(?<![*\w])\*(\S(?:[^*]*\S)?)\*(?![*\w])", r'<span style=" font-style:italic;">\1</span>', h)
    return re.sub("\x01(\\d+)\x02", lambda m: codes[int(m.group(1))], h)


def _cells(line):
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith("\\|"):
        s = s[:-1]
    return [c.strip().replace("\\|", "|") for c in re.split(r"(?<!\\)\|", s)]


def text_to_html(text, fs=15):
    """Notiztext -> HTML-Fassung der Notiz (Bilder in der Platzhalter-Form wie auf dem Server; # Überschriften und | Tabellen wie in der Haftnotiz)."""
    paras = []
    lines = (text or "").split("\n")
    i = 0
    while i < len(lines):
        line = lines[i]
        if _TROW.match(line) and i + 1 < len(lines) and _TROW.match(lines[i + 1]):
            head = _cells(line)
            j = i + 1
            body = []
            while j < len(lines) and _TROW.match(lines[j]):
                if not (_TSEP.match(lines[j]) and "|" in lines[j]):          # Trennzeile (---) ist keine Zeile
                    body.append(_cells(lines[j]))
                j += 1
            rows = ["<tr>" + "".join("<th>" + _inline_html(c) + "</th>" for c in head) + "</tr>"]
            for r in body:
                r = (r + [""] * len(head))[:len(head)]
                rows.append("<tr>" + "".join("<td>" + _inline_html(c) + "</td>" for c in r) + "</tr>")
            paras.append('<table border="1" cellspacing="0" cellpadding="4">' + "".join(rows) + "</table>")
            i = j
            continue
        i += 1
        hm = re.match(r"(#{1,6})\s+(.*\S)\s*$", line)
        if hm:
            sc = (1.5, 1.3, 1.15, 1.15, 1.15, 1.15)[len(hm.group(1)) - 1]
            paras.append('<p><span style=" font-size:%dpx; font-weight:700;">%s</span></p>' % (round(int(fs) * sc), _inline_html(hm.group(2))))
        elif line.strip():
            paras.append("<p>" + _inline_html(line) + "</p>")
        else:
            paras.append('<p><br /></p>')
    return ('<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.0//EN" "http://www.w3.org/TR/REC-html40/strict.dtd">'
            '<html><head><meta name="qrichtext" content="1" /><style type="text/css">p, li { white-space: pre-wrap; }</style></head>'
            "<body>" + "".join(paras) + "</body></html>")


def man_read(dav, target):
    """Gemeinsamer Stand (Notiz -> Datei) aus mirror.json im Sync-Ordner: (Einträge, ETag)."""
    st_, hd_, body_ = dav.request("GET", "mirror.json", ok=(200, 404))
    etag_ = (hd_.get("OC-ETag") or hd_.get("ETag") or "") if st_ == 200 else ""
    files_ = {}
    if st_ == 200:
        try:
            j = json.loads(body_.decode("utf-8"))
            if j.get("dir") == target and isinstance(j.get("files"), dict):
                files_ = j["files"]
        except ValueError:
            files_ = {}
    return files_, etag_


def man_store(dav, target, M, etag, touched):
    """mirror.json speichern; war ein anderer Rechner schneller, dessen Stand mit unseren Änderungen zusammenführen."""
    def store(e):
        dav.put("mirror.json", json.dumps({"v": 1, "dir": target, "files": M}, ensure_ascii=False).encode("utf-8"), e or None)
    try:
        store(etag)
    except SyncError as e:
        if e.code != "precondition":
            raise
        R2, etag2 = man_read(dav, target)
        for nid in touched:
            if nid in M:
                R2[nid] = M[nid]
            else:
                R2.pop(nid, None)
        M.clear()
        M.update(R2)
        store(etag2)


ATT_RE = re.compile(r"\]\((?:\./)?\.attachments\.(\d+)/([^)\s]+)\)")      # Bilder, die die Notes-App selbst einfügt (.attachments.<Datei-ID>/<Name>)


def pull_attachments(body, d, img_dir):
    """Bilder aus den Anhangsordnern der Notes-App in den lokalen Bilderordner holen; die Links zeigen danach auf images/<Name>."""
    def one(m):
        name = "att%s-%s" % (m.group(1), urllib.parse.unquote(m.group(2)))
        if img_dir is not None:
            f = Path(img_dir) / name
            if not f.exists():
                try:
                    Path(img_dir).mkdir(parents=True, exist_ok=True)
                    f.write_bytes(d.get(".attachments.%s/%s" % (m.group(1), m.group(2) if "%" in m.group(2) else urllib.parse.quote(m.group(2)))))
                except SyncError as e:
                    if e.code in ("auth", "network"):
                        raise
                    return m.group(0)
        return "](images/%s)" % urllib.parse.quote(name)
    return ATT_RE.sub(one, body)


def mirror_import(cfg, dav, local, skip, state, img_prefix, res, img_dir=None):
    """Änderungen aus der Notes-App zurück in die Haftnotizen. Ändert `local` an Ort und Stelle (wie eine lokale Bearbeitung, der normale
    Abgleich lädt sie hoch bzw. führt sie bei Konflikten zusammen). Gibt {id: Inhalt} der übernommenen Notizen zurück."""
    out = {}
    base_folder, target, img_rel = mirror_paths(cfg)
    M = state.get("mirror") or {}
    if state.get("mirror_dir") != target or state.get("mirror_shared") != 1 or not M:
        return out
    d = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), target)
    listing = d.listing_full("")
    if not listing:
        return out
    R, man_etag = man_read(dav, target)
    if not R:
        R = {k: dict(v) for k, v in M.items()}
    touched = set()
    used = {m.get("file") for m in R.values()}
    for nid, m in list(R.items()):
        n = local.get(nid)
        if n is None or nid in skip:
            continue
        f = m.get("file")
        renamed = False
        if f not in listing:                                       # Datei fehlt: von der Notes-App umbenannt (gleiche Datei-ID)?
            alt = [k for k, (e, i) in listing.items() if m.get("fid") and i == m["fid"] and k not in used]
            if not alt and not m.get("fid"):                       # noch keine Datei-ID gemerkt: unbelegte Dateien nach ähnlichem Text durchsuchen
                for k in listing:
                    if k in used or not k.lower().endswith(".md"):
                        continue
                    try:
                        cand = text_from_md(d.get(urllib.parse.quote(k)).decode("utf-8", "replace"))
                    except SyncError:
                        continue
                    if difflib.SequenceMatcher(None, squash(cand), squash(n.get("text") or "")).ratio() >= 0.6:
                        alt = [k]
                        break
            if not alt:
                continue                                           # gelöscht: nichts übernehmen
            f, renamed = alt[0], True
            used.add(f)
        etag, fid = listing[f]
        if etag == m.get("etag") and not renamed:
            if fid and m.get("fid") != fid:
                m["fid"] = fid
                touched.add(nid)
            continue
        body = pull_attachments(d.get(urllib.parse.quote(f)).decode("utf-8", "replace"), d, img_dir)
        ext = text_from_md(body)
        cur = n.get("text") or ""
        m_new = dict(m, file=f, etag=etag, fid=fid or m.get("fid") or "")
        if squash(ext) == squash(cur):                           # nur Umbenennung/Berührung, Text gleich
            if not md_ok(body):    # Datei (z. B. von LibreOffice) anders formatiert: danach im Standardformat neu schreiben
                m_new["h"] = ""
            R[nid] = m_new
            touched.add(nid)
            continue
        lc = content_of(n)
        rc = {"text": ext, "html": text_to_html(ext, lc["fs"]), "color": lc["color"], "fs": lc["fs"]}
        canon = md_from_text(ext, img_rel)
        relinks = [x.group(0) for x in RELIMG_RE.finditer(body)]
        bad_links = any(("](" + img_rel + urllib.parse.quote(urllib.parse.unquote(x[2:-1].rsplit("images/", 1)[1])) + ")") != x for x in relinks)
        if not m.get("th2") or thash(cur) == m.get("th2"):           # Haftnotiz seit der Kopie unverändert: Text aus der Notes-App übernehmen
            nc = rc
            m_new["h"] = "" if (bad_links or not md_ok(body)) else hashlib.sha1(canon.encode("utf-8")).hexdigest()      # abweichende Bild-Links: Datei danach sauber neu schreiben
            m_new["th2"] = thash(ext)
        else:                                                      # beides geändert: zusammenführen, Datei wird danach damit ersetzt
            se, sc = squash(ext), squash(cur)
            if se in sc or sc in se:                           # eine Fassung enthält die andere schon: die längere nehmen, nie doppeln
                nc = rc if len(se) >= len(sc) else lc
            else:
                nc = merge_content(rc, lc, "Notes App")
            m_new["h"] = ""
        R[nid] = m_new
        touched.add(nid)
        local[nid] = dict(n, text=nc["text"], html=localize(nc["html"], img_prefix))
        out[nid] = nc
        res["stats"]["mirror_in"] = res["stats"].get("mirror_in", 0) + 1
    fids = {m.get("fid") for m in R.values() if m.get("fid")}
    for fname, (etag, fid) in sorted(listing.items()):              # neue Dateien aus der Notes-App -> neue Haftnotizen
        if fname in used or fname.startswith(".") or not fname.lower().endswith((".md", ".txt")) or (fid and fid in fids):
            continue
        try:
            body = pull_attachments(d.get(urllib.parse.quote(fname)).decode("utf-8", "replace"), d, img_dir)
        except SyncError as e:
            if e.code in ("auth", "network"):
                raise
            continue
        text = text_from_md(body)
        if not text.strip():
            continue
        nid = _b36(int(time.time() * 1000)) + _b36(int.from_bytes(os.urandom(3), "big"))[:5]
        nc = {"text": text, "html": text_to_html(text, 15), "color": "#FFF59D", "fs": 15}
        local[nid] = {"id": nid, "text": nc["text"], "html": localize(nc["html"], img_prefix), "color": nc["color"], "fs": nc["fs"]}
        res["added"].append(dict(local[nid]))
        R[nid] = {"file": fname, "h": hashlib.sha1(md_from_text(text, img_rel).encode("utf-8")).hexdigest(), "etag": etag, "th2": thash(text), "fid": fid}
        used.add(fname)
        touched.add(nid)
        out[nid] = nc
        res["stats"]["mirror_new"] = res["stats"].get("mirror_new", 0) + 1
    if touched:
        man_store(dav, target, R, man_etag, touched)
        M.clear()
        M.update(R)
        state["mirror"] = M
    return out


_DATA = [None]


def _mirror_log(e):
    """Fehler des Notes-App-Abgleichs mit Ort in <Datenordner>/mirror-error.log festhalten (zur Fehlersuche)."""
    try:
        if _DATA[0]:
            with open(str(_DATA[0] / "mirror-error.log"), "a", encoding="utf-8") as f:
                f.write("%s  %s  %s\n" % (time.strftime("%Y-%m-%d %H:%M:%S"), e.code, e.detail))
    except Exception:
        pass


def mirror_notes(cfg, dav, contents, alive, state, res):
    """Spiegelt {id: text} als .md-Dateien in <Notes-Ordner>/FreeStickyNotes. Fehler landen in res["mirror_error"], der Abgleich bleibt ok.

    Der Stand (welche Datei gehört zu welcher Notiz) liegt zusätzlich als mirror.json im Sync-Ordner auf dem Server, damit mehrere Rechner
    dieselben Dateien verwenden statt jeder seine eigenen anzulegen. alive = alle Notizen, die es noch gibt (auch die ohne Abgleich auf diesem Rechner)."""
    base_folder, target, img_rel = mirror_paths(cfg)
    M = state.setdefault("mirror", {})                # lokaler Zwischenspeicher des Standes vom Server
    if state.get("mirror_dir") != target:             # anderer Zielordner: Stand vergessen (alte Dateien bleiben unangetastet liegen)
        M.clear()
        state["mirror_dir"] = target
        state.pop("mirror_shared", None)
    texts = {}
    for nid in contents:
        md = md_from_text(contents[nid], img_rel)
        texts[nid] = (md, hashlib.sha1(md.encode("utf-8")).hexdigest())

    def plan(M):
        """Dateinamen und Aufgaben anhand des Standes M: bisheriger Name bleibt, solange er zum Titel passt; sonst eindeutig durch Kürzel der Notiz-ID."""
        want = {}
        taken = {m.get("file") for k, m in M.items() if k not in contents and m.get("file")}
        for nid in sorted(contents):
            title = mirror_title(contents[nid])
            cur = M.get(nid, {}).get("file")
            ext = ".txt"                                                     # immer als .txt: die Notes-App sperrt .txt-Dateien nicht (anders als .md im Markdown-Editor)
            cands = [title + ext, "%s (%s)%s" % (title, nid[:6], ext)]
            name = cur if cur in cands and cur not in taken else next((c for c in cands if c not in taken), cands[1])
            taken.add(name)
            want[nid] = name
        ops = [("put", nid) for nid, name in want.items() if nid not in M or M[nid].get("file") != name or M[nid].get("h") != texts[nid][1]]
        ops += [("del", nid) for nid in M if nid not in alive]
        return want, ops

    want, ops = plan(M)
    if not ops and state.get("mirror_shared") == 1:
        return                                        # nichts zu tun: kein Netzwerkzugriff
    try:
        Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), "/".join(base_folder)).mkcol("")      # Notes-Ordner (falls neu)
        d = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), target)
        d.mkcol("")
        full = d.listing_full("")
        listing = {k: v[0] for k, v in full.items()}

        def ours(m, f):
            """Datei f ist noch so, wie wir sie geschrieben haben: gleicher ETag oder (bei geändertem ETag) gleicher Text."""
            if not m or f not in listing:
                return False
            if listing[f] == m.get("etag"):
                return True
            try:
                body = d.get(urllib.parse.quote(f)).decode("utf-8", "replace")
            except SyncError:
                return False
            if m.get("th2"):
                return thash(text_from_md(body)) == m["th2"]
            return hashlib.sha1(body.replace("\r\n", "\n").encode("utf-8")).hexdigest() == m.get("h")

        def same_content(f, md):
            """Datei f hat genau den Inhalt, den wir schreiben würden (z. B. von einem anderen Rechner im selben Moment angelegt)."""
            try:
                body = d.get(urllib.parse.quote(f))
            except SyncError:
                return None
            return listing[f] if body.replace(b"\r\n", b"\n") == md.encode("utf-8") else None

        R, man_etag = man_read(dav, target)
        touched = set()
        # eigene frühere Dateien, die der gemeinsame Stand anders führt (Doppelte aus der Zeit vor dem gemeinsamen Stand): wegräumen, sofern unverändert
        for nid, m in list(M.items()):
            f = m.get("file")
            if nid in R and R[nid].get("file") != f and ours(m, f):
                d.delete(urllib.parse.quote(f))
                listing.pop(f, None)
            elif nid not in R and f in listing:
                R[nid] = m                            # noch nicht im gemeinsamen Stand: übernehmen
        M.clear()
        M.update(R)
        want, ops = plan(M)
        locked = 0
        for op, nid in ops:
            m = M.get(nid)
            old = m.get("file") if m else None
            untouched = ours(m, old)                                    # Datei noch so, wie wir sie geschrieben haben
            if op == "del":
                if untouched:
                    try:
                        d.delete(urllib.parse.quote(old))
                    except SyncError as e:
                        if e.code != "locked":
                            raise
                        locked += 1
                        continue
                M.pop(nid, None)
                touched.add(nid)
                continue
            name = want[nid]
            md, h = texts[nid]
            if m and old in listing and not untouched:                  # in der Notes-App geändert (und noch nicht übernommen): nicht überschreiben
                res["stats"]["mirror_kept"] = res["stats"].get("mirror_kept", 0) + 1
                continue
            if m and old not in listing and m.get("h") == h:           # dort gelöscht, Inhalt unverändert: nicht neu anlegen
                continue
            if name in listing and not (m and old == name):            # Datei gleichen Namens, nicht in unserem Stand
                same = same_content(name, md)
                if same:                                                # identischer Inhalt: von einem anderen Rechner angelegt -> übernehmen
                    M[nid] = {"file": name, "h": h, "etag": same, "th2": thash(contents[nid]), "fid": full[name][1]}
                    touched.add(nid)
                    continue
                name = "%s (%s)%s" % (name[:-4], nid[:6], name[-4:])     # sonst fremde Datei: nie anfassen
                if name in listing and not (m and old == name):
                    same = same_content(name, md)
                    if same:
                        M[nid] = {"file": name, "h": h, "etag": same, "th2": thash(contents[nid]), "fid": full[name][1]}
                        touched.add(nid)
                    continue
            try:
                etag = d.put(urllib.parse.quote(name), md.encode("utf-8"), listing[name] if (m and old == name and name in listing) else None)
                if untouched and old != name:
                    d.delete(urllib.parse.quote(old))                   # umbenannt (Titel geändert)
            except SyncError as e:
                if e.code != "locked":
                    raise
                locked += 1                                             # Datei gesperrt (z. B. in LibreOffice offen): übergehen, beim nächsten Abgleich erneut
                _mirror_log(e)
                continue
            M[nid] = {"file": name, "h": h, "etag": etag, "th2": thash(contents[nid]), "fid": (m or {}).get("fid", "") if old == name else ""}
            touched.add(nid)
            res["stats"]["mirror"] = res["stats"].get("mirror", 0) + 1
        if touched or any(not m.get("fid") for m in M.values()):
            full2 = d.listing_full("")                                  # Datei-IDs nachtragen (für das Erkennen von Umbenennungen in der Notes-App)
            for nid, m in M.items():
                f = m.get("file")
                if f in full2 and not m.get("fid") and full2[f][0] == m.get("etag"):
                    m["fid"] = full2[f][1]
                    touched.add(nid)
        man_store(dav, target, M, man_etag, touched)
        if locked:
            res["mirror_error"] = "locked"
            res["stats"]["mirror_locked"] = locked
        state["mirror_shared"] = 1                    # gemeinsamer Stand ist angelegt (einmaliger Abgleich mit dem Server, danach nur bei Änderungen)
    except SyncError as e:
        res["mirror_error"] = e.code
        _mirror_log(e)

def load_state(path, key):
    try:
        s = json.loads(path.read_text("utf-8"))
        if s.get("key") == key and isinstance(s.get("notes"), dict):
            return s
    except Exception:
        pass
    return {"key": key, "notes": {}}


def save_state(path, state):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False, indent=1), encoding="utf-8")
    tmp.replace(path)


def sync(payload, data_dir, img_dir):
    """Führt den Abgleich aus. Gibt das Ergebnis als dict zurück (nie eine Ausnahme)."""
    res = {"ok": False, "error": "", "detail": "", "probe": bool(payload.get("probe")), "changed": False, "updated": [], "added": [], "removed": [],
           "stats": {"up": 0, "down": 0, "removed": 0, "conflicts": 0}}
    state = None
    state_file = None
    _DATA[0] = Path(data_dir)
    try:
        cfg = payload.get("cfg") or {}
        data_dir = Path(data_dir)
        img_dir = Path(img_dir)
        if not cfg.get("password"):
            # Plasmoid: kein Passwort im Payload (Prozessliste), stattdessen über die Instanz-Kennung
            # aus appletsrc lesen. Die Qt-App übergibt es direkt und überspringt diesen Zweig.
            pw = plasma_password(cfg.get("instanceTag") or "")
            if not pw:
                raise SyncError("config", "Nextcloud-Passwort nicht gefunden (Instanz-Kennung syncInstanceTag fehlt oder Plasma-Konfiguration nicht gespeichert)")
            cfg = dict(cfg, password=pw)
            settings_password(data_dir, pw)
        dav = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), cfg.get("folder"))
        key = hashlib.sha1(("%s|%s|%s" % (dav.base, cfg.get("user"), "v1")).encode("utf-8")).hexdigest()
        state_file = data_dir / "sync-state.json"
        state = load_state(state_file, key)
        if payload.get("probe"):                        # Schnellabfrage: hat sich auf dem Server etwas geändert? (nichts schreiben)
            tree = dav.folder_etag("notes")
            res["changed"] = bool(tree) and tree != state.get("tree")
            if cfg.get("notesApp") and state.get("mirror_dir") and not res["changed"]:       # auch Änderungen in der Notes-App erkennen
                try:
                    mt = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), state["mirror_dir"]).folder_etag("")
                    res["changed"] = bool(mt) and mt != state.get("mtree")
                except SyncError:
                    pass
            res["ok"] = True
            state = None
            return res
        img_prefix = img_dir.as_uri() + "/"
        local = {n["id"]: dict(n, text=home_tok(n.get("text") or ""), html=home_tok(n.get("html") or "")) for n in payload.get("notes", []) if n.get("id")}    # intern mit ~ statt Home-Pfad
        optout = {k for k, n in local.items() if n.get("na") is False}      # Notizen, die nicht mit der Notes-App abgeglichen werden sollen
        S = state["notes"]
        st = res["stats"]

        dav.mkcol("")
        dav.mkcol("notes")
        dav.mkcol("images")
        tree = dav.folder_etag("notes")                 # vor dem Auflisten merken: Änderungen währenddessen werden beim nächsten Mal erkannt
        remote = {k[:-5]: v for k, v in dav.listing("notes").items() if k.endswith(".json")}
        remote_imgs = set(dav.listing("images").keys())

        def fetch(nid):
            try:
                d = json.loads(dav.get("notes/%s.json" % urllib.parse.quote(nid)).decode("utf-8"))
            except ValueError:
                return None
            return {"text": d.get("text") or "", "html": d.get("html") or "", "color": d.get("color") or "", "fs": int(d.get("fs") or 15)}

        def upload(nid, c, if_match=None):
            for name in set(image_names(c["html"])):
                if name in remote_imgs:
                    continue
                f = img_dir / name
                if f.is_file():
                    dav.put("images/" + urllib.parse.quote(name), f.read_bytes())
                    remote_imgs.add(name)
            body = dict(c, v=1, id=nid)
            etag = dav.put("notes/%s.json" % urllib.parse.quote(nid), json.dumps(body, ensure_ascii=False).encode("utf-8"), if_match)
            S[nid] = {"h": content_hash(c), "etag": etag}
            st["up"] += 1

        def to_local(nid, c):
            for name in set(image_names(c["html"])):
                f = img_dir / name
                if not f.exists():
                    try:
                        img_dir.mkdir(parents=True, exist_ok=True)
                        f.write_bytes(dav.get("images/" + urllib.parse.quote(name)))
                    except SyncError as e:
                        if e.code in ("auth", "network"):
                            raise
            return {"id": nid, "text": c["text"], "html": localize(c["html"], img_prefix), "color": c["color"], "fs": c["fs"]}

        retry = False
        deleted_local = set()                           # lokal gelöscht und auf dem Server entfernt (für die Notes-App-Kopie)
        skip = set(payload.get("skip") or [])           # lokale Notizen ohne Abgleich: nichts hoch- oder herunterladen, Stand vergessen
        for nid in skip:
            S.pop(nid, None)
        fixed = set()
        for nid, n in local.items():                    # Bild-Pfade "images/NAME" (aus früheren Fassungen) auf den lokalen Bilderordner umbiegen
            if nid not in skip and 'src="images/' in (n.get("html") or ""):
                n["html"] = re.sub(r'src="images/([^"]+)"', lambda m: 'src="' + img_prefix + m.group(1) + '"', n["html"])
                fixed.add(nid)
        imported = {}
        if cfg.get("notesApp"):                         # Änderungen aus der Notes-App zuerst übernehmen (wie eine lokale Bearbeitung)
            try:
                imported = mirror_import(cfg, dav, local, skip | optout, state, img_prefix, res, img_dir)
            except SyncError as e:
                res["mirror_error"] = e.code
                _mirror_log(e)
        for nid in sorted((set(local) | set(remote) | set(S)) - skip):
            L = local.get(nid)
            retag = remote.get(nid)
            s = S.get(nid)
            lc = content_of(L) if L else None
            lh = content_hash(lc) if lc else None
            try:
                if L and retag is not None:
                    local_changed = s is None or lh != s["h"]
                    remote_changed = s is None or retag != s.get("etag")
                    if not local_changed and not remote_changed:
                        continue
                    rc = fetch(nid) if remote_changed else None
                    rh = content_hash(rc) if rc else None
                    if remote_changed and rc is None:
                        remote_changed = False
                    if remote_changed and s is not None and rh == s["h"]:
                        s["etag"] = retag                       # nur neu gespeichert, Inhalt gleich
                        remote_changed = False
                    if remote_changed and rh == lh:
                        S[nid] = {"h": lh, "etag": retag}      # beide Seiten gleich
                        continue
                    if local_changed and not remote_changed:
                        upload(nid, lc, retag if s else None)
                    elif remote_changed and not local_changed:
                        res["updated"].append(to_local(nid, rc))
                        S[nid] = {"h": rh, "etag": retag}
                        st["down"] += 1
                    elif remote_changed and local_changed:     # Konflikt: beide Fassungen in einer Notiz zusammenführen
                        sr, sl = squash(rc["text"]), squash(lc["text"])
                        if sr == sl:
                            mc = rc                             # nur Formatierung/Farbe/Leerraum anders: Serverfassung gewinnt
                        elif sr in sl or sl in sr:              # eine Fassung enthält die andere schon: die längere nehmen, nie doppeln
                            mc = rc if len(sr) >= len(sl) else lc
                        else:
                            mc = merge_content(rc, lc)
                        upload(nid, mc, retag)
                        res["updated"].append(to_local(nid, mc))
                        st["down"] += 1
                        st["conflicts"] += 1
                elif L and retag is None:
                    if s is not None and lh == s["h"]:         # auf dem Server gelöscht, lokal unverändert
                        res["removed"].append(nid)
                        S.pop(nid, None)
                        st["removed"] += 1
                    elif s is None and is_empty(lc):            # leere neue Notiz: erst hochladen, wenn etwas drinsteht
                        continue
                    else:                                       # neu oder lokal geändert: (wieder) hochladen
                        upload(nid, lc)
                elif retag is not None and not L:
                    if s is not None and retag == s.get("etag"):   # lokal gelöscht, auf dem Server unverändert
                        dav.delete("notes/%s.json" % urllib.parse.quote(nid))
                        deleted_local.add(nid)
                        S.pop(nid, None)
                        st["removed"] += 1
                    else:
                        rc = fetch(nid)
                        if rc is not None:
                            res["added"].append(to_local(nid, rc))
                            S[nid] = {"h": content_hash(rc), "etag": retag}
                            st["down"] += 1
                else:
                    S.pop(nid, None)
            except SyncError as e:
                if e.code == "precondition":                    # Notiz wurde währenddessen auf dem Server geändert: nächste Runde
                    retry = True
                    continue
                raise
        for nid in fixed:                               # korrigierte Notiz auch in der App anzeigen
            if nid in local and nid not in imported:
                imported[nid] = content_of(local[nid])
        have = {u["id"] for u in res["updated"]}
        for nid, c in imported.items():                 # übernommene Notes-App-Änderung auch lokal anzeigen (außer eine Zusammenführung hat sie schon ersetzt)
            if nid not in have:
                res["updated"].append(to_local(nid, c))
        if cfg.get("notesApp"):                         # Spiegelung in die Notes-App (nur Notizen mit Abgleich)
            cur = {k: (n.get("text") or "") for k, n in local.items() if k not in skip and k not in optout}
            for k in res["removed"]:
                cur.pop(k, None)
            for n in res["updated"] + res["added"]:
                cur[n["id"]] = n.get("text") or ""
            cur = {k: v for k, v in cur.items() if v.strip()}
            res["stats"]["mirror_on"] = 1
            alive = (set(remote) | {k for k in local if k not in skip}) - set(res["removed"]) - deleted_local - optout
            mirror_notes(cfg, dav, cur, alive, state, res)
            if res.get("mirror_error") == "locked":
                state["mtree"] = ""                       # gesperrte Datei: beim nächsten Probe-Durchgang (~20 s) erneut versuchen
            elif state.get("mirror_dir"):
                try:
                    state["mtree"] = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), state["mirror_dir"]).folder_etag("")
                except SyncError:
                    pass
        if st["up"] or st["removed"]:                   # eigene Änderungen auf dem Server: nicht als fremde Änderung melden
            tree = dav.folder_etag("notes")
        state["tree"] = "" if retry else tree           # leer: die nächste Schnellabfrage löst gleich wieder einen Abgleich aus
        for n in res["updated"] + res["added"]:         # zurück an diesen Rechner anpassen: ~ -> eigener Home-Ordner
            n["text"] = home_loc(n.get("text") or "")
            n["html"] = home_loc(n.get("html") or "")
        res["ok"] = True
    except SyncError as e:
        res["error"], res["detail"] = e.code, e.detail
    except Exception as e:                                      # unerwartet: nicht abstürzen, Meldung weitergeben
        res["error"], res["detail"] = "error", "%s: %s" % (type(e).__name__, e)
    finally:
        if state is not None and state_file is not None:
            try:
                state["time"] = int(time.time())
                save_state(state_file, state)
            except Exception:
                pass
    return res


def main():
    args = sys.argv[1:]
    data_dir = Path(args[args.index("--data-dir") + 1]) if "--data-dir" in args else Path.home() / ".local/share/freenotes"
    img_dir = Path(args[args.index("--img-dir") + 1]) if "--img-dir" in args else data_dir / "images"
    try:
        payload = json.loads(base64.b64decode(sys.stdin.read().strip()).decode("utf-8"))
    except Exception as e:
        payload = {}
        res = {"ok": False, "error": "error", "detail": "Eingabe: %s" % e}
    else:
        res = sync(payload, data_dir, img_dir)
    sys.stdout.write(base64.b64encode(json.dumps(res).encode("ascii")).decode("ascii") + "\n")      # reines ASCII (\uXXXX): unabhängig von der Base64-Behandlung in QML


if __name__ == "__main__":
    main()
