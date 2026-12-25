"""Free Sticky Notes - bidirektionaler Abgleich einzelner Nextcloud-Textdateien.

Vom normalen Notizabgleich getrennter Kanal: Jede direct child-Datei mit .txt, .md oder .lst
wird eine Datei im Listen-Abgleich; die QML-Oberfläche gruppiert sie ab 1.44.0 als Tabs in
einem Fenster pro Ordner. Der Ordner muss bereits existieren. Gespeichert wird ein eigener
Zustand in list-sync-state.json; notes/, images/, mirror.json und der Notes-App-Spiegel bleiben
unberührt. Aufruf und Base64-JSON entsprechen nc_sync.py.
"""
import base64
import copy
import difflib
import hashlib
import json
import os
import sys
import time
import unicodedata
import urllib.parse
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path

import nc_sync

Dav = nc_sync.Dav
SyncError = nc_sync.SyncError
DAV = "{DAV:}"
OC = "{http://owncloud.org/ns}"
EXTENSIONS = (".txt", ".md", ".lst")
MAX_SIZE = 1024 * 1024


def norm_text(text):
    """Einheitliche Zeilenenden, aber keine anderweitige inhaltliche Veränderung."""
    return str(text).replace("\r\n", "\n").replace("\r", "\n")


def text_hash(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def norm_name(name):
    return unicodedata.normalize("NFC", name)


def make_note_id(base, name, fid):
    """Stabile ID über die Nextcloud-Datei-ID; nur ohne Datei-ID über den normalisierten Pfad."""
    ident = ("fid:" + str(fid)) if fid else ("path:" + norm_name(name))
    return "L" + hashlib.sha256((base + "|" + ident).encode("utf-8")).hexdigest()[:24]


def supported(name):
    return name.lower().endswith(EXTENSIONS)


def valid_name(name):
    return (bool(name) and name not in (".", "..") and "/" not in name and "\\" not in name
            and not any(ord(c) < 32 for c in name))


def _lines(text):
    return text.splitlines(True)


def _regions(base, other):
    """Geänderte Basisbereiche: (Start, Ende, Ersatzzeilen)."""
    a, b = _lines(base), _lines(other)
    out = []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag != "equal":
            out.append((i1, i2, b[j1:j2]))
    return out


def _overlaps(a, b):
    """Konservative Überlappung; auch mehrdeutige Einfügungen an Bereichsgrenzen konflikten."""
    ast, aen, _ = a
    bst, ben, _ = b
    if ast == aen and bst == ben:
        return ast == bst
    if ast == aen:
        return bst <= ast <= ben
    if bst == ben:
        return ast <= bst <= aen
    return max(ast, bst) < min(aen, ben)


def _apply_regions(base, start, end, regions):
    out, pos = [], start
    for rst, ren, repl in sorted(regions, key=lambda r: (r[0], r[1])):
        out.extend(base[pos:rst])
        out.extend(repl)
        pos = ren
    out.extend(base[pos:end])
    return out


def _boundary(out):
    if out and not out[-1].endswith("\n"):
        out[-1] += "\n"


def _conflict(local, remote):
    out = []
    _boundary(out)
    out.append("<<<<<<< LOCAL\n")
    out.extend(local)
    _boundary(out)
    out.append("=======\n")
    out.extend(remote)
    _boundary(out)
    out.append(">>>>>>> NEXTCLOUD\n")
    return out


def merge3(base_text, local_text, remote_text):
    """Zeilenbasierte 3-Wege-Zusammenführung; überlappende Änderungen bleiben als Marker erhalten."""
    if local_text == remote_text:
        return local_text
    if local_text == base_text:
        return remote_text
    if remote_text == base_text:
        return local_text
    base = _lines(base_text)
    tagged = ([(0, r) for r in _regions(base_text, local_text)]
              + [(1, r) for r in _regions(base_text, remote_text)])
    tagged.sort(key=lambda item: (item[1][0], item[1][1], item[0]))
    clusters = []
    for item in tagged:
        if clusters and any(_overlaps(item[1], other[1]) for other in clusters[-1]):
            clusters[-1].append(item)
        else:
            clusters.append([item])
    out, pos = [], 0
    for cluster in clusters:
        start = min(item[1][0] for item in cluster)
        end = max(item[1][1] for item in cluster)
        out.extend(base[pos:start])
        original = base[start:end]
        sides = []
        for side in (0, 1):
            regs = [item[1] for item in cluster if item[0] == side]
            sides.append(_apply_regions(base, start, end, regs))
        local, remote = sides
        if local == remote:
            out.extend(local)
        elif local == original:
            out.extend(remote)
        elif remote == original:
            out.extend(local)
        else:
            _boundary(out)
            out.extend(_conflict(local, remote))
        pos = end
    out.extend(base[pos:])
    return "".join(out)


def _prop(response, name):
    """Eigenschaft aus einem erfolgreichen propstat (oder ohne Statusangabe)."""
    for ps in response.iter(DAV + "propstat"):
        status = ps.findtext(DAV + "status") or ""
        if status and " 200 " not in status:
            continue
        prop = ps.find(DAV + "prop")
        if prop is not None:
            found = prop.find(name)
            if found is not None:
                return found
    return None


def listing(dav):
    """Alle direct children mit Metadaten; 404 wird ausdrücklich vom leeren Ordner unterschieden."""
    body = (b'<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns">'
            b'<d:prop><d:getetag/><d:getcontentlength/><d:resourcetype/><oc:fileid/></d:prop></d:propfind>')
    st, _, data = dav.request("PROPFIND", "", data=body,
                              headers={"Depth": "1", "Content-Type": "application/xml"}, ok=(207, 404))
    if st == 404:
        raise SyncError("folder_missing", urllib.parse.unquote(dav.base))
    try:
        root = ET.fromstring(data)
    except ET.ParseError as e:
        raise SyncError("server", "PROPFIND: %s" % e)
    base_path = urllib.parse.unquote(urllib.parse.urlparse(dav.base).path).rstrip("/")
    out = []
    for response in root.iter(DAV + "response"):
        raw_href = response.findtext(DAV + "href") or ""
        href_path = urllib.parse.unquote(urllib.parse.urlparse(raw_href).path).rstrip("/")
        if href_path == base_path:
            continue                                # der Ordner selbst
        prefix = base_path + "/"
        if not href_path.startswith(prefix):
            raise SyncError("server", "PROPFIND href außerhalb des Listen-Ordners: " + raw_href)
        name = href_path[len(prefix):]
        if "/" in name:
            raise SyncError("server", "PROPFIND liefert keinen direct child: " + raw_href)
        if not valid_name(name):
            continue
        collection = _prop(response, DAV + "resourcetype/" + DAV + "collection") is not None
        etag_el = _prop(response, DAV + "getetag")
        fid_el = _prop(response, OC + "fileid")
        size_el = _prop(response, DAV + "getcontentlength")
        try:
            size = int(size_el.text) if size_el is not None and size_el.text else None
        except ValueError:
            size = None
        etag = (etag_el.text or "") if etag_el is not None else ""
        fid = (fid_el.text or "") if fid_el is not None else ""
        out.append({"id": make_note_id(dav.base, name, fid), "path": name, "etag": etag,
                    "fid": fid, "size": size, "collection": collection})
    ids = [e["id"] for e in out]
    if len(ids) != len(set(ids)):
        raise SyncError("server", "Eindeutige Datei-IDs nicht feststellbar")
    return out


def remote_files(dav, entries=None):
    """Dateien vor jeder Schreiboperation vollständig lesen; ungültige Dateien werden ignoriert."""
    remote, ignored = {}, []
    for entry in listing(dav) if entries is None else entries:
        reason = None
        if entry["collection"]:
            reason = "collection"
        elif not supported(entry["path"]):
            reason = "extension"
        elif entry["size"] is not None and entry["size"] > MAX_SIZE:
            reason = "too_large"
        if reason:
            ignored.append(dict(entry, reason=reason))
            continue
        if not entry["etag"]:
            raise SyncError("precondition", "ETag fehlt für %s" % entry["path"])
        quoted = urllib.parse.quote(entry["path"], safe="")
        try:
            data = dav.get(quoted)                   # andere Netzwerkfehler brechen vor allen Schreibzugriffen ab
        except SyncError as e:
            if e.code != "locked":
                raise
            ignored.append(dict(entry, reason="locked"))
            continue
        if len(data) > MAX_SIZE:
            ignored.append(dict(entry, reason="too_large"))
            continue
        try:
            text = norm_text(data.decode("utf-8", "strict"))
        except UnicodeDecodeError:
            ignored.append(dict(entry, reason="utf8"))
            continue
        remote[entry["id"]] = dict(entry, text=text, hash=text_hash(text))
    return remote, ignored


def folder_etag(dav):
    body = b'<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>'
    st, _, data = dav.request("PROPFIND", "", data=body,
                              headers={"Depth": "0", "Content-Type": "application/xml"}, ok=(207, 404))
    if st == 404:
        raise SyncError("folder_missing", urllib.parse.unquote(dav.base))
    try:
        root = ET.fromstring(data)
        response = root.find(DAV + "response")
        el = _prop(response, DAV + "getetag") if response is not None else None
        return (el.text or "") if el is not None else ""
    except ET.ParseError:
        return ""


def put_file(dav, name, text, etag=None):
    """Nur mit ETag-Vorbedingung überschreiben; neue Dateien niemals ein bestehendes File ersetzen."""
    headers = {"If-Match": etag} if etag is not None else {"If-None-Match": "*"}
    if etag == "":
        raise SyncError("precondition", "ETag fehlt für %s" % name)
    _, hd, _ = dav.request("PUT", urllib.parse.quote(name, safe=""), data=text.encode("utf-8"),
                           headers=headers, ok=(200, 201, 204))
    return hd.get("OC-ETag") or hd.get("ETag") or ""


def delete_file(dav, name, etag):
    if not etag:
        raise SyncError("precondition", "ETag fehlt für %s" % name)
    dav.request("DELETE", urllib.parse.quote(name, safe=""), headers={"If-Match": etag}, ok=(200, 204, 404))


def load_state(path, key):
    if not path.exists():
        return {"key": key, "tree": "", "files": {}}, False
    try:
        state = json.loads(path.read_text("utf-8"))
        if not isinstance(state, dict) or not isinstance(state.get("files"), dict):
            raise ValueError("files fehlt")
    except Exception as e:
        raise SyncError("state", "list-sync-state.json: %s" % e)
    if state.get("key") != key:
        return {"key": key, "tree": "", "files": {}}, True
    return state, False


def save_state(path, state):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(json.dumps(state, ensure_ascii=False, indent=1))
    os.replace(str(tmp), str(path))
    os.chmod(str(path), 0o600)


def local_files(payload):
    out, paths = {}, {}
    for n in payload.get("notes", []):
        nid, name = str(n.get("id") or ""), str(n.get("path") or "")
        if not nid or not valid_name(name) or not supported(name):
            raise SyncError("config", "Ungültiger Listenpfad: %s" % name)
        if nid in out or norm_name(name) in paths:
            raise SyncError("config", "Doppelte Listen-ID oder doppelter Pfad: %s" % name)
        text = norm_text(n.get("text") or "")
        if len(text.encode("utf-8")) > MAX_SIZE:
            raise SyncError("too_large", name)
        out[nid] = {"id": nid, "path": name, "text": text, "hash": text_hash(text)}
        paths[norm_name(name)] = nid
    return out


def _base(fid, path, etag, text):
    return {"fid": fid or "", "path": path, "etag": etag or "", "baseHash": text_hash(text),
            "baseText": text, "seenLocal": text_hash(text)}


def _commit(old, remote, text, path, etag):
    """Lokal und remote stimmen überein; kein ausstehender QML-Schreibzug mehr nötig."""
    return _base(remote.get("fid", "") if remote else (old or {}).get("fid", ""), path, etag, text)


def _pending_state(old, kind, item, new_base, old_id=""):
    """Base bleibt bis zur ausdrücklichen QML-Bestätigung unverändert; newBase ist der staged Stand."""
    state = copy.deepcopy(old) if old else _base("", item.get("path", ""), "", "")
    op = uuid.uuid4().hex
    item = copy.deepcopy(item)
    item["op"] = op
    if old_id:
        item["oldId"] = old_id
    state["pending"] = {"op": op, "kind": kind, "item": copy.deepcopy(item),
                        "newBase": copy.deepcopy(new_base), "oldId": old_id}
    return state, item


def _commit_pending(state):
    return copy.deepcopy(state["pending"]["newBase"])


def _matches(local, item):
    return bool(local and local["path"] == item.get("path") and local["hash"] == text_hash(item.get("text", "")))


def _stage_upsert(S, res, nid, old, remote, text, added=False):
    item = {"id": nid, "path": remote["path"], "text": text}
    new_base = _base(remote.get("fid", ""), remote["path"], remote.get("etag", ""), text)
    S[nid], item = _pending_state(old, "upsert", item, new_base)
    res["added" if added else "updated"].append(item)
    return item


def _stage_remove(S, res, nid, old):
    item = {"id": nid}
    S[nid], item = _pending_state(old, "remove", item, None)
    res["removed"].append(item)
    return item


def _stage_identity(S, res, old_id, old, remote, text):
    """Neue Nextcloud-fileid atomar auf die bestehende Notiz abbilden (oder sie neu hinzufügen)."""
    new_id = remote["id"]
    item = {"id": new_id, "path": remote["path"], "text": text}
    new_base = _base(remote.get("fid", ""), remote["path"], remote.get("etag", ""), text)
    S.pop(old_id, None)
    S[new_id], item = _pending_state(old, "identity", item, new_base, old_id)
    res["updated"].append(item)
    return new_id


def _refresh_path(dav, path):
    matches = [e for e in listing(dav) if e["path"] == path and not e["collection"] and supported(path)]
    if len(matches) != 1:
        raise SyncError("identity", "Datei nach dem Anlegen nicht eindeutig gefunden: " + path)
    entry = matches[0]
    if not entry["etag"]:
        raise SyncError("precondition", "ETag fehlt für %s" % path)
    return entry


def _check_identity_transitions(entries, S):
    """Ein fehlender/neuer fileid-Wechsel darf nicht still die ID-Systematik wechseln."""
    by_path = {norm_name(e["path"]): e for e in entries if not e["collection"] and supported(e["path"])}
    refs = []
    for state in S.values():
        pending = state.get("pending") or {}
        ref = pending.get("newBase") if pending.get("kind") in ("upsert", "identity") and pending.get("newBase") else state
        refs.append(ref)
    uses_fid = any(bool(ref.get("fid")) for ref in refs)
    uses_path = any(not bool(ref.get("fid")) for ref in refs)
    for entry in by_path.values():
        # Auch Umbenennen plus fehlender fileid darf die Identität nicht still wechseln.
        if uses_fid and not entry.get("fid"):
            raise SyncError("identity", "Datei-ID fehlt für %s; Abgleich abgebrochen" % entry["path"])
        if uses_path and entry.get("fid"):
            raise SyncError("identity", "Datei-ID erschien für %s; Abgleich abgebrochen" % entry["path"])


def _overlap(a, b):
    return a == b or a.startswith(b.rstrip("/") + "/") or b.startswith(a.rstrip("/") + "/")


def _confirmed_match(nid, remote, old_id, confirmed):
    """Löschbestätigung gilt nur für genau den angezeigten Text und Pfad, nicht nur für die ID."""
    for key in (nid, old_id):
        ack = confirmed.get(key)
        if ack and ack.get("text") is not None and remote.get("text") == ack.get("text") and remote.get("path") == ack.get("path"):
            return True
    return False


def _check_channel_overlap(cfg, dav):
    """Listen-Ordner darf weder normaler Sync- noch Notes-App-Spiegelordner sein oder diese enthalten."""
    args = (cfg.get("url"), cfg.get("user"), cfg.get("password") or "x")
    normal = Dav(args[0], args[1], args[2], cfg.get("normalFolder") or "FreeStickyNotes").base
    bases = [normal, normal + "/notes", normal + "/images"]
    notes_folder = (cfg.get("notesAppFolder") or "Notes").rstrip("/")
    bases.append(Dav(args[0], args[1], args[2], notes_folder + "/FreeStickyNotes").base)
    for other in bases:
        if _overlap(dav.base, other):
            raise SyncError("config", "Listen-Ordner überschneidet sich mit dem normalen Abgleich oder Notes-App-Spiegel")


def _action_name(value):
    name = str(value or "")
    if not valid_name(name) or not supported(name):
        raise SyncError("config", "Ungültiger Listenpfad: %s" % name)
    return name


def _check_new_path(name, entries, local, remote, S, ignore_id=""):
    """Vor explizitigem Anlegen/Umbenennen darf der Zielpfad nirgends belegt sein."""
    wanted = norm_name(name)
    if any(norm_name(e.get("path", "")) == wanted for e in entries):
        raise SyncError("precondition", "Datei existiert bereits: %s" % name)
    for nid, item in list(local.items()) + list(remote.items()):
        if nid != ignore_id and norm_name(item.get("path", "")) == wanted:
            raise SyncError("precondition", "Datei existiert bereits: %s" % name)
    for nid, state in S.items():
        if nid == ignore_id:
            continue
        pending = state.get("pending") or {}
        refs = (state, pending.get("item") or {}, pending.get("newBase") or {})
        if any(norm_name(ref.get("path", "")) == wanted for ref in refs):
            raise SyncError("precondition", "Datei existiert bereits: %s" % name)


def _explicit_create(dav, action, entries, local, remote, S, res):
    """Nur auf ausdrücklichen Nutzerauftrag eine neue Datei ohne Überschreiben anlegen."""
    if not action:
        return None
    name = _action_name(action.get("path"))
    text = norm_text(action.get("text") or "")
    if len(text.encode("utf-8")) > MAX_SIZE:
        raise SyncError("too_large", name)
    _check_new_path(name, entries, local, remote, S)
    put_file(dav, name, text, None)                 # If-None-Match: * gegen Race und Doppelklick
    entry = _refresh_path(dav, name)
    nid = entry["id"]
    if nid in local or nid in remote or nid in S:
        raise SyncError("identity", "Neue Datei ist nicht eindeutig: %s" % name)
    nr = dict(entry, text=text, hash=text_hash(text))
    _stage_upsert(S, res, nid, None, nr, text, True)
    remote[nid] = nr
    res["stats"]["up"] += 1
    return nid


def _explicit_rename(dav, action, entries, local, remote, S, res):
    """Text zuerst sicher am Quellpfad speichern, dann mit ETag und Overwrite:F verschieben."""
    if not action:
        return None
    nid = str(action.get("id") or "")
    new_name = _action_name(action.get("path"))
    local_item, remote_item, state = local.get(nid), remote.get(nid), S.get(nid)
    if not local_item or not remote_item or (state and state.get("pending")):
        raise SyncError("precondition", "Umbenennen erst nach dem nächsten abgeschlossenen Abgleich: %s" % nid)
    source = remote_item["path"]
    if local_item["path"] != source or (state and state.get("path", source) != source):
        raise SyncError("path_conflict", "Quellpfad hat sich geändert: %s" % source)
    if norm_name(new_name) == norm_name(source):
        raise SyncError("config", "Neuer Dateiname entspricht dem alten: %s" % new_name)
    if not remote_item.get("fid"):
        raise SyncError("identity", "Umbenennen benötigt eine stabile Nextcloud-Datei-ID: %s" % source)
    _check_new_path(new_name, entries, local, remote, S, nid)

    current = remote_item
    if local_item["hash"] != remote_item["hash"]:
        put_file(dav, source, local_item["text"], remote_item["etag"])
        entry = _refresh_path(dav, source)
        if entry["id"] != nid or entry.get("fid") != remote_item.get("fid"):
            raise SyncError("identity", "Quelldatei hat ihre Identität geändert: %s" % source)
        current = dict(entry, text=local_item["text"], hash=local_item["hash"])
        res["stats"]["up"] += 1

    destination = dav.base + "/" + urllib.parse.quote(new_name, safe="")
    dav.request("MOVE", urllib.parse.quote(source, safe=""),
                headers={"Destination": destination, "If-Match": current["etag"], "Overwrite": "F"},
                ok=(200, 201, 204))
    entry = _refresh_path(dav, new_name)
    nr = dict(entry, text=current["text"], hash=current["hash"])
    if entry["id"] == nid:
        new_id = nid
        _stage_upsert(S, res, nid, state, nr, current["text"])
    else:
        new_id = _stage_identity(S, res, nid, state, nr, current["text"])
    remote.pop(nid, None)
    remote[new_id] = nr
    return nid, new_id


def sync(payload, data_dir, dav=None):
    """Abgleich mit expliziten QML-Acks; optionales dav ist für Fake-WebDAV-Tests."""
    res = {"ok": False, "error": "", "detail": "", "updated": [], "added": [], "removed": [],
           "warnings": [], "retry": False, "partial": False, "acceptedAck": [], "acceptedDeleted": [],
           "stats": {"up": 0, "down": 0, "removed": 0, "conflicts": 0, "skipped": 0}}
    state = None
    state_file = None
    dirty = False
    try:
        if not payload.get("probe") and not payload.get("complete", False):
            raise SyncError("incomplete", "Notizen werden noch geladen")
        cfg = payload.get("cfg") or {}
        data_dir = Path(data_dir)
        if dav is None:
            if not cfg.get("password"):
                pw = nc_sync.plasma_password(cfg.get("instanceTag") or "")
                if not pw:
                    raise SyncError("config", "Nextcloud-Passwort nicht gefunden")
                cfg = dict(cfg, password=pw)
                nc_sync.settings_password(data_dir, pw)
            dav = Dav(cfg.get("url"), cfg.get("user"), cfg.get("password"), cfg.get("listFolder") or "ShoppingLists")
            _check_channel_overlap(cfg, dav)
        key = hashlib.sha256((dav.base + "|" + str(cfg.get("user") or "") + "|list-v2").encode("utf-8")).hexdigest()
        state_file = data_dir / "list-sync-state.json"
        state, reset = load_state(state_file, key)
        if payload.get("probe"):
            tree = folder_etag(dav)
            res["changed"] = not tree or tree != state.get("tree", "")   # unbekannter ETag niemals "unverändert"
            res["ok"] = True
            state = None
            return res

        local = local_files(payload)
        entries = listing(dav)
        S = state["files"]
        _check_identity_transitions(entries, S)
        remote, ignored = remote_files(dav, entries)   # erst danach darf irgendetwas geschrieben werden
        if reset:
            res["removed"] = [{"id": nid, "op": ""} for nid in local]
            res["reset"] = True
            local = {}
            S = state["files"] = {}
            dirty = True
        st = res["stats"]
        ignored_ids = {e["id"]: e for e in ignored}
        ignored_paths = {norm_name(e["path"]): e for e in ignored}

        # HTTP 423 betrifft nur eindeutig zugeordnete Tabs. Bei Remote-Umbenennung plus Lock
        # darf eine fehlende alte ID nicht als Löschung interpretiert werden: Ist die Zuordnung
        # mehrdeutig, bricht der gesamte Durchgang vor dem ersten Schreibzugriff ab.
        locked_ids, unmatched_locked = set(), []
        for e in ignored:
            if e["reason"] != "locked":
                continue
            related = set()
            if e["id"] in S or e["id"] in local:
                related.add(e["id"])
            for nid, item in list(S.items()) + list(local.items()):
                pending = item.get("pending") or {}
                refs = (item, pending.get("item") or {}, pending.get("newBase") or {})
                if any(norm_name(ref.get("path", "")) == norm_name(e["path"]) for ref in refs):
                    related.add(nid)
            if related:
                locked_ids.update(related)
            else:
                unmatched_locked.append(e)
        known_missing = {nid for nid in set(S) | set(local)
                         if nid not in remote and nid not in locked_ids}
        if unmatched_locked and known_missing:
            raise SyncError("locked", "Gesperrte Datei mit unklarer Identität: %s" %
                            ", ".join(e["path"] for e in unmatched_locked))
        for e in ignored:
            if e["reason"] in ("utf8", "too_large", "locked"):
                res["warnings"].append(e["reason"] + ":" + e["path"])
                st["skipped"] += 1
                if e["reason"] == "locked":
                    res["retry"] = True
        deferred_ops = set()
        acks = {a.get("op"): a for a in payload.get("ack", []) if a.get("op")}
        deleted = set(payload.get("deleted", []))
        confirmed = {}
        for ack in acks.values():
            if ack.get("status") == "deleted_confirmed":
                confirmed[ack.get("id", "")] = ack
                if ack.get("oldId"):
                    confirmed[ack["oldId"]] = ack
                deleted.add(ack.get("id", ""))
                deleted.add(ack.get("oldId", ""))
        if res.get("reset"):
            res["acceptedDeleted"] = list(deleted)   # Journale des vorherigen Servers/Ordners nicht mitnehmen

        # Ausstehende Ergebnisse auflösen. Identitäten werden bei jeder Wiederholung aus dem
        # aktuellen Payload und frischen Remote-Stand neu zusammengeführt, nie mit altem Text gesendet.
        identity_recompute, identity_retries, identity_old, preserve_remote = set(), set(), {}, set()
        deleted_aliases = {}
        for nid, old in list(S.items()):
            pending = old.get("pending")
            if not pending:
                continue
            if nid in locked_ids:
                deferred_ops.add(pending.get("op", ""))
                continue                         # Lock: Pending, Base und Journale unverändert lassen
            ack = acks.get(pending["op"])
            status = (ack or {}).get("status", "")
            cur = local.get(nid)
            kind = pending["kind"]
            if kind == "identity":
                old_id = pending.get("oldId", "")
                if old_id:
                    identity_old[old_id] = nid
                    deleted_aliases[nid] = old_id
                if status in ("applied", "edited"):
                    S[nid] = _commit_pending(old)
                    dirty = True
                    continue
                if status in ("deleted", "deleted_confirmed"):
                    S[nid] = _commit_pending(old)
                    deleted.add(nid)
                    if old_id:
                        deleted.add(old_id)
                    dirty = True
                    continue
                if status not in ("failed", "failed_deleted") and cur is not None:
                    S[nid] = _commit_pending(old)   # neue ID vorhanden: Identitätswechsel angekommen, Text darf abweichen
                    dirty = True
                    continue
                if status in ("failed", "failed_deleted") and cur is not None and old_id not in local:
                    old.pop("pending", None)         # neue ID mit abweichendem Text: mit altem Base zusammenführen
                    dirty = True
                    continue
                identity_recompute.add(nid)
                continue
            if kind == "remove":
                if status in ("applied", "deleted_confirmed") or (not status and nid not in local):
                    S.pop(nid, None)
                    if nid in deleted:
                        res["acceptedDeleted"].append(nid)
                else:
                    old.pop("pending", None)
                dirty = True
                continue
            if status in ("applied", "edited", "deleted", "deleted_confirmed") or (not status and _matches(cur, pending["item"])):
                S[nid] = _commit_pending(old)
                if status in ("deleted", "deleted_confirmed"):
                    deleted.add(nid)
            else:
                old.pop("pending", None)
                if cur is None and nid not in deleted:
                    preserve_remote.add(nid)         # mehrdeutiges Fehlen niemals als Löschauftrag interpretieren
            dirty = True

        res["acceptedAck"] = [op for op in acks if op not in deferred_ops]  # gesperrte Pending-Acks bleiben erhalten
        for nid in list(identity_recompute):
            if nid in locked_ids:
                continue
            old = S.get(nid)
            if not old or not old.get("pending"):
                continue
            p = old["pending"]
            old_id = p.get("oldId", "")
            r = remote.get(nid)
            l = local.get(old_id) or local.get(nid)
            intentional = old_id in deleted or nid in deleted
            delete_conflict = False
            if r is None:
                S.pop(nid, None)
                if intentional:
                    for did in (old_id, nid):
                        if did in deleted and did not in res["acceptedDeleted"]:
                            res["acceptedDeleted"].append(did)
                dirty = True
                continue
            if intentional and l is None:
                common_hash = old.get("baseHash") or text_hash(old.get("baseText", ""))
                if _confirmed_match(nid, r, old_id, confirmed) or r["hash"] == common_hash:
                    delete_file(dav, r["path"], r["etag"])
                    S.pop(nid, None)
                    remote.pop(nid, None)            # nicht im selben Lauf als neue Remote-Datei wieder importieren
                    for did in (old_id, nid):
                        if did in deleted and did not in res["acceptedDeleted"]:
                            res["acceptedDeleted"].append(did)
                    st["removed"] += 1
                    dirty = True
                    continue
                delete_conflict = True               # Remote-Inhalt erst explizit als Konflikt zeigen
                res["warnings"].append("delete_conflict:" + r["path"])
                st["skipped"] += 1
            if l is None:
                merged = r["text"]
            else:
                base = old.get("baseText", "")
                base_hash = old.get("baseHash") or text_hash(base)
                if l["path"] != old.get("path", l["path"]) and l["path"] != r["path"]:
                    res["warnings"].append("path_conflict:" + l["path"])
                    st["skipped"] += 1
                    continue
                local_changed = l["hash"] != base_hash
                remote_changed = r["hash"] != base_hash
                merged = r["text"]
                if local_changed:
                    merged = merge3(base, l["text"], r["text"]) if remote_changed and l["hash"] != r["hash"] else l["text"]
                if local_changed and remote_changed and l["hash"] != r["hash"]:
                    st["conflicts"] += 1
            if merged != r["text"]:
                r = dict(r, etag=put_file(dav, r["path"], merged, r["etag"]), text=merged, hash=text_hash(merged))
                st["up"] += 1
            item = {"id": nid, "path": r["path"], "text": merged}
            new_base = _base(r.get("fid", ""), r["path"], r.get("etag", ""), merged)
            S[nid], item = _pending_state(old, "identity", item, new_base, old_id)
            if delete_conflict:
                item["deleteConflict"] = True
                S[nid]["pending"]["item"]["deleteConflict"] = True
            res["updated"].append(item)
            remote[nid] = r
            identity_retries.add(nid)
            dirty = True

        # Delete+recreate mit neuer fileid am exakt gleichen Pfad als Identitätswechsel erkennen.
        for old_id, old in list(S.items()):
            if old_id in locked_ids:
                continue
            if old_id in remote or old_id in identity_retries or old.get("pending"):
                continue
            path = old.get("path", "")
            candidates = [r for r in remote.values() if r["path"] == path and r["id"] != old_id
                          and old.get("fid") and r.get("fid") and r["fid"] != old["fid"]]
            if len(candidates) != 1:
                continue
            r = candidates[0]
            l = local.get(old_id)
            if l and l["path"] != path:
                res["warnings"].append("path_conflict:" + l["path"])
                st["skipped"] += 1
                continue
            base = old.get("baseText", "")
            base_hash = old.get("baseHash") or text_hash(base)
            local_changed = bool(l and l["hash"] != base_hash)
            remote_changed = r["hash"] != base_hash
            merged = r["text"]
            if local_changed:
                merged = merge3(base, l["text"], r["text"]) if remote_changed and l["hash"] != r["hash"] else l["text"]
            if merged != r["text"]:
                r = dict(r, etag=put_file(dav, r["path"], merged, r["etag"]), hash=text_hash(merged), text=merged)
                st["up"] += 1
            if remote_changed:
                st["down"] += 1
            if local_changed and remote_changed and l["hash"] != r["hash"]:
                st["conflicts"] += 1
            new_id = _stage_identity(S, res, old_id, old, r, merged)
            remote[new_id] = r
            identity_old[old_id] = new_id
            identity_retries.add(new_id)
            dirty = True

        # Ausdrückliche Tab-Aktionen erst nach der Auflösung alter Pending-Zustände.
        # Ihre IDs überspringt der normale Durchgang, damit kein staged Ergebnis überschrieben
        # oder eine gerade angelegte Datei wegen fehlendem lokalem Tab wieder gelöscht wird.
        explicit_done = set()
        created = _explicit_create(dav, payload.get("create"), entries, local, remote, S, res)
        if created:
            explicit_done.add(created)
        renamed = _explicit_rename(dav, payload.get("rename"), entries, local, remote, S, res)
        if renamed:
            explicit_done.update(renamed)

        retry = False
        fatal = None
        for nid in sorted(set(S) | set(local) | set(remote)):
            if nid in locked_ids or nid in identity_retries or nid in identity_old or nid in explicit_done:
                continue
            s, l, r = S.get(nid), local.get(nid), remote.get(nid)
            try:
                if r is None:
                    ig = ignored_ids.get(nid)
                    if ig is None and s:
                        ig = ignored_paths.get(norm_name(s.get("path", "")))
                    if ig is None and l:
                        ig = ignored_paths.get(norm_name(l["path"]))
                    if ig is not None:
                        continue
                if s is None and r is None:
                    if l is not None:
                        res["warnings"].append("orphan:" + l["path"])
                        st["skipped"] += 1
                    continue
                if s is None and l is None:
                    _stage_upsert(S, res, nid, None, r, r["text"], True)
                    st["down"] += 1
                    dirty = True
                    continue
                if s is None:                       # Zustand verloren: beide Fassungen zusammenführen
                    if l["hash"] == r["hash"] and l["path"] == r["path"]:
                        S[nid] = _commit(None, r, r["text"], r["path"], r["etag"])
                    elif l["hash"] == r["hash"]:
                        _stage_upsert(S, res, nid, None, r, r["text"])
                    else:
                        merged = merge3("", l["text"], r["text"])
                        r = dict(r, etag=put_file(dav, r["path"], merged, r["etag"]), text=merged, hash=text_hash(merged))
                        _stage_upsert(S, res, nid, None, r, merged)
                        st["up"] += 1
                        st["down"] += 1
                        st["conflicts"] += 1
                    dirty = True
                    continue

                base = s.get("baseText", "")
                base_hash = s.get("baseHash") or text_hash(base)
                if r is None and l is None:
                    S.pop(nid, None)
                    for did in (nid, deleted_aliases.get(nid, "")):
                        if did in deleted and did not in res["acceptedDeleted"]:
                            res["acceptedDeleted"].append(did)
                    dirty = True
                    continue
                if r is None:                       # remote gelöscht
                    if l["path"] != s.get("path", l["path"]):
                        res["warnings"].append("path_conflict:" + l["path"])  # lokale Umbenennung nicht stille löschen
                        st["skipped"] += 1
                        continue
                    if l["hash"] != base_hash:      # lokal geändert: mit If-None-Match neu anlegen
                        path = s.get("path") or l["path"]
                        put_file(dav, path, l["text"], None)
                        entry = _refresh_path(dav, path)
                        nr = dict(entry, text=l["text"], hash=l["hash"])
                        if nr["id"] != nid:
                            new_id = _stage_identity(S, res, nid, s, nr, l["text"])
                            remote[new_id] = nr
                            identity_old[nid] = new_id
                            identity_retries.add(new_id)
                        else:
                            S[nid] = _commit(s, nr, l["text"], path, nr["etag"])
                        st["up"] += 1
                    else:
                        _stage_remove(S, res, nid, s)   # Tombstein bleibt bis zur QML-Bestätigung erhalten
                        st["removed"] += 1
                    dirty = True
                    continue
                if l is None:                       # lokal gelöscht oder Übernahme mehrdeutig
                    remote_changed = r["hash"] != base_hash
                    if nid in deleted:
                        if _confirmed_match(nid, r, deleted_aliases.get(nid, ""), confirmed) or not remote_changed:
                            delete_file(dav, r["path"], r["etag"])
                            S.pop(nid, None)
                            for did in (nid, deleted_aliases.get(nid, "")):
                                if did in deleted and did not in res["acceptedDeleted"]:
                                    res["acceptedDeleted"].append(did)
                            st["removed"] += 1
                        else:
                            res["warnings"].append("delete_conflict:" + r["path"])
                            item = _stage_upsert(S, res, nid, s, r, r["text"], True)
                            item["deleteConflict"] = True
                            S[nid]["pending"]["item"]["deleteConflict"] = True
                            st["skipped"] += 1
                    elif nid in preserve_remote or remote_changed:
                        _stage_upsert(S, res, nid, s, r, r["text"], True)
                        st["down"] += 1
                    else:
                        delete_file(dav, r["path"], r["etag"])
                        S.pop(nid, None)
                        st["removed"] += 1
                    dirty = True
                    continue

                if nid in deleted and not _confirmed_match(nid, r, deleted_aliases.get(nid, ""), confirmed):
                    res["warnings"].append("delete_conflict:" + r["path"])
                    item = _stage_upsert(S, res, nid, s, r, r["text"], True)  # frische Op zum ausdrücklichen Bestätigen
                    item["deleteConflict"] = True
                    S[nid]["pending"]["item"]["deleteConflict"] = True
                    st["skipped"] += 1
                    dirty = True
                    continue
                local_changed = l["hash"] != base_hash
                remote_changed = r["hash"] != base_hash
                local_path_changed = l["path"] != s.get("path", l["path"])
                remote_path_changed = r["path"] != s.get("path", r["path"])
                if local_path_changed and (not remote_path_changed or l["path"] != r["path"]):
                    res["warnings"].append("path_conflict:" + l["path"])
                    st["skipped"] += 1
                    continue                        # competing/local rename: beide Seiten bleiben unangetastet
                path_needs_apply = l["path"] != r["path"]
                if not local_changed and not remote_changed:
                    if path_needs_apply:
                        _stage_upsert(S, res, nid, s, r, r["text"])
                    else:
                        S[nid] = _commit(s, r, r["text"], r["path"], r["etag"])
                        S[nid]["seenLocal"] = l["hash"]
                    dirty = True
                elif local_changed and not remote_changed:
                    etag = put_file(dav, r["path"], l["text"], r["etag"])
                    r = dict(r, etag=etag, text=l["text"], hash=l["hash"])
                    if path_needs_apply:
                        _stage_upsert(S, res, nid, s, r, l["text"])
                    else:
                        S[nid] = _commit(s, r, l["text"], r["path"], etag)
                        S[nid]["seenLocal"] = l["hash"]
                    st["up"] += 1
                    dirty = True
                elif remote_changed and not local_changed:
                    _stage_upsert(S, res, nid, s, r, r["text"])
                    st["down"] += 1
                    dirty = True
                elif l["hash"] == r["hash"]:
                    if path_needs_apply:
                        _stage_upsert(S, res, nid, s, r, r["text"])
                    else:
                        S[nid] = _commit(s, r, r["text"], r["path"], r["etag"])
                    dirty = True
                else:
                    merged = merge3(base, l["text"], r["text"])
                    etag = put_file(dav, r["path"], merged, r["etag"])
                    r = dict(r, etag=etag, text=merged, hash=text_hash(merged))
                    _stage_upsert(S, res, nid, s, r, merged)
                    st["up"] += 1
                    st["down"] += 1
                    st["conflicts"] += 1
                    dirty = True
            except SyncError as e:
                retry = True
                res["warnings"].append(e.code + ":" + ((l or r or s or {}).get("path", nid) if (l or r or s) else nid))
                st["skipped"] += 1
                if l is None and r is not None and s is not None and nid not in deleted:
                    _stage_upsert(S, res, nid, s, r, r["text"], True)  # Löschung nicht bestätigt: Notiz wieder anzeigen
                    dirty = True
                if e.code not in ("precondition", "locked"):
                    fatal = e
                    res["partial"] = bool(res["updated"] or res["added"] or res["removed"])
                    break

        res["retry"] = retry or bool(res.get("retry"))
        if fatal is not None:
            res["error"], res["detail"] = fatal.code, fatal.detail
        else:
            res["ok"] = True
        try:
            tree = "" if retry or fatal else folder_etag(dav)
            state["tree"] = tree
            if not tree:
                res["retry"] = True
            state["time"] = int(time.time())
            dirty = True
        except SyncError as e:
            state["tree"] = ""
            res["retry"] = True
            if res["ok"]:
                res["warnings"].append(e.code)
    except SyncError as e:
        res["error"], res["detail"] = e.code, e.detail
    except Exception as e:
        res["error"], res["detail"] = "error", "%s: %s" % (type(e).__name__, e)
    finally:
        if state is not None and state_file is not None and dirty:
            try:
                save_state(state_file, state)
            except Exception as e:
                res["ok"] = False
                res["error"], res["detail"] = "state", str(e)
                res["acceptedAck"] = []               # durabler Stand blieb alt: Journale auf keinen Fall freigeben
                res["acceptedDeleted"] = []
    return res


def main():
    args = sys.argv[1:]
    data_dir = Path(args[args.index("--data-dir") + 1]) if "--data-dir" in args else Path.home() / ".local/share/freenotes"
    try:
        payload = json.loads(base64.b64decode(sys.stdin.read().strip()).decode("utf-8"))
        res = sync(payload, data_dir)
    except Exception as e:
        res = {"ok": False, "error": "error", "detail": str(e), "updated": [], "added": [], "removed": []}
    sys.stdout.write(base64.b64encode(json.dumps(res).encode("ascii")).decode("ascii") + "\n")


if __name__ == "__main__":
    main()
