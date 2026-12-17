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
angelegt, geändert oder gelöscht (Stand in sync-state.json); vorhandene Notes-App-Notizen bleiben unberührt, und in der Notes-App
geänderte Dateien werden nicht überschrieben.

Aufruf (Plasmoid):  printf %s <base64-JSON> | python3 nc_sync.py --data-dir ORDNER
Eingabe:  {"cfg": {"url","user","password","folder"}, "notes": [{id,text,html,color,fs}, ...]}
Ausgabe:  Base64 von {"ok", "error", "detail", "updated", "added", "removed", "stats"}
"""
import base64
import hashlib
import json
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
IMG_RE = re.compile(r'(src=")([^"]*?/images/)([^"/]+)(")')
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
            if e.code == 403:
                raise SyncError("server", "HTTP 403")
            raise SyncError("http", "HTTP %d" % e.code) if e.code != 412 else SyncError("precondition")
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
def tokenize(html):
    """Lokale Bild-URLs (…/images/NAME) durch den Platzhalter ersetzen."""
    return IMG_RE.sub(lambda m: m.group(1) + TOKEN + m.group(3) + m.group(4), html or "")


def localize(html, img_prefix):
    return TOK_RE.sub(lambda m: m.group(1) + img_prefix + m.group(2) + m.group(3), html or "")


def image_names(html):
    return [urllib.parse.unquote(m.group(2)) for m in TOK_RE.finditer(html or "")]


def content_of(n):
    return {"text": n.get("text") or "", "html": tokenize(n.get("html") or ""),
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


def merge_content(rc, lc):
    """Konflikt: Serverfassung, darunter eine Trennlinie und die lokale Fassung (Farbe und Schrift vom Server)."""
    text = rc["text"].rstrip() + "\n\n---\n\n" + lc["text"].lstrip()
    m = re.search(r"<body[^>]*>(.*)</body>", lc["html"] or "", re.S)
    lbody = m.group(1) if m else (lc["html"] or "")
    rh = rc["html"] or ""
    i = rh.rfind("</body>")
    html = (rh[:i] + "<hr />" + lbody + rh[i:]) if i >= 0 else (rh + "<hr />" + lbody)
    return {"text": text, "html": html, "color": rc["color"], "fs": rc["fs"]}

# ---------------------------------------------------------------- Spiegelung in die Notes-App (einseitig)
MIRROR_SUB = "FreeStickyNotes"
IMGREF_RE = re.compile(r"\]\(img:([^)\s]+)\)")


def mirror_title(text):
    """Dateiname (ohne .md) aus der ersten nicht leeren Zeile der Notiz."""
    for line in (text or "").splitlines():
        line = re.sub(r"^[#>*\-\s]+", "", line).strip()
        if line:
            break
    else:
        line = ""
    line = re.sub(r'[\\/:*?"<>|\x00-\x1f]', " ", line)
    line = re.sub(r"\s+", " ", line).strip(" .")
    return line[:60].strip(" .") or "Notiz"


def mirror_notes(cfg, dav, contents, alive, state, res):
    """Spiegelt {id: text} als .md-Dateien in <Notes-Ordner>/FreeStickyNotes. Fehler landen in res["mirror_error"], der Abgleich bleibt ok.

    Der Stand (welche Datei gehört zu welcher Notiz) liegt zusätzlich als mirror.json im Sync-Ordner auf dem Server, damit mehrere Rechner
    dieselben Dateien verwenden statt jeder seine eigenen anzulegen. alive = alle Notizen, die es noch gibt (auch die ohne Abgleich auf diesem Rechner)."""
    base_folder = [p for p in re.split(r"[\\/]+", cfg.get("notesFolder") or "Notes") if p] or ["Notes"]
    target = "/".join(base_folder + [MIRROR_SUB])
    M = state.setdefault("mirror", {})                # lokaler Zwischenspeicher des Standes vom Server
    if state.get("mirror_dir") != target:             # anderer Zielordner: Stand vergessen (alte Dateien bleiben unangetastet liegen)
        M.clear()
        state["mirror_dir"] = target
    # Bilder: relativer Link von <Notes-Ordner>/FreeStickyNotes/ zum Bilderordner im Sync-Ordner (liegt im selben Nextcloud-Dateibaum)
    sync_parts = [p for p in re.split(r"[\\/]+", cfg.get("folder") or "FreeStickyNotes") if p] or ["FreeStickyNotes"]
    img_rel = "../" * (len(base_folder) + 1) + "/".join(urllib.parse.quote(p) for p in sync_parts) + "/images/"
    texts = {}
    for nid in contents:
        md = IMGREF_RE.sub(lambda m: "](" + img_rel + urllib.parse.quote(m.group(1)) + ")", contents[nid]).rstrip("\n") + "\n"
        texts[nid] = (md, hashlib.sha1(md.encode("utf-8")).hexdigest())

    def plan(M):
        """Dateinamen und Aufgaben anhand des Standes M: bisheriger Name bleibt, solange er zum Titel passt; sonst eindeutig durch Kürzel der Notiz-ID."""
        want = {}
        taken = {m.get("file") for k, m in M.items() if k not in contents and m.get("file")}
        for nid in sorted(contents):
            title = mirror_title(contents[nid])
            cands = [title + ".md", "%s (%s).md" % (title, nid[:6])]
            cur = M.get(nid, {}).get("file")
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
        listing = d.listing("")

        def ours(m, f):
            """Datei f ist noch so, wie wir sie geschrieben haben: gleicher ETag oder (bei geändertem ETag) gleicher Inhalt."""
            if not m or f not in listing:
                return False
            if listing[f] == m.get("etag"):
                return True
            try:
                body = d.get(urllib.parse.quote(f))
            except SyncError:
                return False
            return hashlib.sha1(body.replace(b"\r\n", b"\n")).hexdigest() == m.get("h")

        # gemeinsamen Stand vom Server holen (andere Rechner haben evtl. schon Dateien angelegt)
        def read_manifest():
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

        def same_content(f, md):
            """Datei f hat genau den Inhalt, den wir schreiben würden (z. B. von einem anderen Rechner im selben Moment angelegt)."""
            try:
                body = d.get(urllib.parse.quote(f))
            except SyncError:
                return None
            return listing[f] if body.replace(b"\r\n", b"\n") == md.encode("utf-8") else None

        R, man_etag = read_manifest()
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
        for op, nid in ops:
            m = M.get(nid)
            old = m.get("file") if m else None
            untouched = ours(m, old)                                    # Datei noch so, wie wir sie geschrieben haben
            if op == "del":
                if untouched:
                    d.delete(urllib.parse.quote(old))
                M.pop(nid, None)
                touched.add(nid)
                continue
            name = want[nid]
            md, h = texts[nid]
            if m and old in listing and not untouched:                  # in der Notes-App geändert: nicht überschreiben
                res["stats"]["mirror_kept"] = res["stats"].get("mirror_kept", 0) + 1
                continue
            if m and old not in listing and m.get("h") == h:           # dort gelöscht, Inhalt unverändert: nicht neu anlegen
                continue
            if name in listing and not (m and old == name):            # Datei gleichen Namens, nicht in unserem Stand
                same = same_content(name, md)
                if same:                                                # identischer Inhalt: von einem anderen Rechner angelegt -> übernehmen
                    M[nid] = {"file": name, "h": h, "etag": same}
                    touched.add(nid)
                    continue
                name = "%s (%s).md" % (name[:-3], nid[:6])             # sonst fremde Datei: nie anfassen
                if name in listing and not (m and old == name):
                    same = same_content(name, md)
                    if same:
                        M[nid] = {"file": name, "h": h, "etag": same}
                        touched.add(nid)
                    continue
            etag = d.put(urllib.parse.quote(name), md.encode("utf-8"), listing[name] if (m and old == name and name in listing) else None)
            if untouched and old != name:
                d.delete(urllib.parse.quote(old))                       # umbenannt (Titel geändert)
            M[nid] = {"file": name, "h": h, "etag": etag}
            touched.add(nid)
            res["stats"]["mirror"] = res["stats"].get("mirror", 0) + 1

        def store():
            return dav.put("mirror.json", json.dumps({"v": 1, "dir": target, "files": M}, ensure_ascii=False).encode("utf-8"), man_etag or None)
        try:
            store()
        except SyncError as e:
            if e.code != "precondition":
                raise
            R2, man_etag = read_manifest()                 # ein anderer Rechner war schneller: seinen Stand mit unseren Änderungen zusammenführen
            for nid in touched:
                if nid in M:
                    R2[nid] = M[nid]
                else:
                    R2.pop(nid, None)
            M.clear()
            M.update(R2)
            store()
        state["mirror_shared"] = 1                    # gemeinsamer Stand ist angelegt (einmaliger Abgleich mit dem Server, danach nur bei Änderungen)
    except SyncError as e:
        res["mirror_error"] = e.code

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
    try:
        cfg = payload.get("cfg") or {}
        dav = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), cfg.get("folder"))
        key = hashlib.sha1(("%s|%s|%s" % (dav.base, cfg.get("user"), "v1")).encode("utf-8")).hexdigest()
        data_dir = Path(data_dir)
        img_dir = Path(img_dir)
        state_file = data_dir / "sync-state.json"
        state = load_state(state_file, key)
        if payload.get("probe"):                        # Schnellabfrage: hat sich auf dem Server etwas geändert? (nichts schreiben)
            tree = dav.folder_etag("notes")
            res["changed"] = bool(tree) and tree != state.get("tree")
            res["ok"] = True
            state = None
            return res
        img_prefix = img_dir.as_uri() + "/"
        local = {n["id"]: n for n in payload.get("notes", []) if n.get("id")}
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
                        if rc["text"].strip() == lc["text"].strip():
                            mc = rc                             # nur Formatierung/Farbe anders: Serverfassung gewinnt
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
        if cfg.get("notesApp"):                         # einseitige Spiegelung in die Notes-App (nur Notizen mit Abgleich)
            cur = {k: (n.get("text") or "") for k, n in local.items() if k not in skip}
            for k in res["removed"]:
                cur.pop(k, None)
            for n in res["updated"] + res["added"]:
                cur[n["id"]] = n.get("text") or ""
            cur = {k: v for k, v in cur.items() if v.strip()}
            res["stats"]["mirror_on"] = 1
            alive = (set(remote) | {k for k in local if k not in skip}) - set(res["removed"]) - deleted_local
            mirror_notes(cfg, dav, cur, alive, state, res)
        if st["up"] or st["removed"]:                   # eigene Änderungen auf dem Server: nicht als fremde Änderung melden
            tree = dav.folder_etag("notes")
        state["tree"] = "" if retry else tree           # leer: die nächste Schnellabfrage löst gleich wieder einen Abgleich aus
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
