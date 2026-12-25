"""Free Sticky Notes - lokaler Listen-Ordner (Tab-Notizen ohne Nextcloud).

Paralleler Kanal zum Nextcloud-Listen-Abgleich (list_sync.py): Jede direct child-Datei mit
.txt, .md oder .lst in einem frei waehlbaren lokalen Ordner wird ein Tab in einem Fenster pro
Ordner. Statt WebDAV wird direkt ins Dateisystem geschrieben (atomar, tmp + rename); Aenderungen
von aussen werden ueber Inhalts-Hashes erkannt und mit merge3 aus list_sync zusammengefuehrt.
Aufruf und Base64-JSON entsprechen list_sync.py; der Zustand liegt getrennt in
local-lists-state.json. Notiz-IDs werden aus dem Dateinamen abgeleitet und im State als
stabiler Schluessel ueber App-Umbenennungen hinweg gefuehrt; ein Umbenennen von auss en
erscheint als Entfernen plus Hinzufuegen.
"""
import base64
import hashlib
import json
import os
import sys
from pathlib import Path

from list_sync import (MAX_SIZE, SyncError, merge3, norm_name, norm_text,
                       supported, text_hash, valid_name)

STATE_NAME = "local-lists-state.json"
CONFLICT_MARK = "<<<<<<< LOCAL"


def folder_path(cfg):
    """Normalisierter Ordnerpfad aus der Konfiguration (~ und relative Angaben aufgeloest)."""
    raw = str((cfg or {}).get("folder") or "").strip()
    if not raw:
        raise SyncError("config", "Lokaler Listen-Ordner nicht eingestellt")
    p = Path(raw).expanduser()
    if not p.is_absolute():
        p = Path.home() / p
    return Path(os.path.normpath(str(p)))


def note_id(folder, name):
    """ID aus Ordner und Dateiname; im State bleibt sie ueber App-Umbenennungen hinweg stabil."""
    return "L" + hashlib.sha256((str(folder) + "|" + norm_name(name)).encode("utf-8")).hexdigest()[:24]


def load_state(path, key):
    if not path.exists():
        return {"key": key, "files": {}}, False
    try:
        state = json.loads(path.read_text("utf-8"))
        if not isinstance(state, dict) or not isinstance(state.get("files"), dict):
            raise ValueError("files fehlt")
    except Exception as e:
        raise SyncError("state", STATE_NAME + ": %s" % e)
    if state.get("key") != key:
        return {"key": key, "files": {}}, True
    return state, False


def save_state(path, state):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(json.dumps(state, ensure_ascii=False, indent=1))
    os.replace(str(tmp), str(path))
    os.chmod(str(path), 0o600)


def read_text(path):
    """Datei lesen und pruefen; wirft SyncError bei zu gross / keinem UTF-8 / unlesbar."""
    try:
        data = path.read_bytes()
    except OSError as e:
        raise SyncError("unreadable", "%s: %s" % (path.name, e))
    if len(data) > MAX_SIZE:
        raise SyncError("too_large", path.name)
    try:
        return norm_text(data.decode("utf-8", "strict"))
    except UnicodeDecodeError:
        raise SyncError("utf8", path.name)


def disk_files(folder):
    """Direkte Kinder mit Inhalt; ungueltige Dateien werden als Warning uebersprungen."""
    files, warnings = {}, []
    try:
        entries = sorted(os.scandir(folder), key=lambda e: e.name)
    except FileNotFoundError:
        raise SyncError("folder_missing", str(folder))
    except OSError as e:
        raise SyncError("network", str(e))
    for e in entries:
        name = e.name
        if not valid_name(name) or not supported(name):
            continue
        try:
            if not e.is_file(follow_symlinks=True):
                continue
        except OSError:
            warnings.append("unreadable:" + name)
            continue
        try:
            text = read_text(Path(e.path))
        except SyncError as ex:
            warnings.append(ex.code + ":" + name)
            continue
        files[norm_name(name)] = {"path": name, "text": text, "hash": text_hash(text)}
    return files, warnings


def atomic_write(path, text):
    """Atomares Schreiben (tmp + os.replace); der Modus einer bestehenden Datei bleibt erhalten."""
    tmp = path.with_name("." + path.name + ".fsn-tmp")
    mode = None
    try:
        mode = os.stat(path).st_mode & 0o777
    except OSError:
        pass
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode if mode is not None else 0o666)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(text.encode("utf-8"))
        os.replace(str(tmp), str(path))
    except Exception:
        try:
            os.unlink(str(tmp))
        except OSError:
            pass
        raise


def base_entry(path, text):
    return {"path": path, "baseHash": text_hash(text), "baseText": text}


def cmd_scan(payload, state, S, folder, res):
    """Tabs (QML), Disk und State dreiseitig abgleichen; schreibt Durchschreiben und Merges selbst."""
    disk, warnings = disk_files(folder)
    res["warnings"] = warnings
    res["written"] = []
    tabs, tab_paths = {}, set()
    for n in payload.get("notes", []):
        nid, name = str(n.get("id") or ""), str(n.get("path") or "")
        if not nid or not valid_name(name) or not supported(name):
            raise SyncError("config", "Ungueltiger Listenpfad: %s" % name)
        text = norm_text(n.get("text") or "")
        if len(text.encode("utf-8")) > MAX_SIZE:
            raise SyncError("too_large", name)
        if nid in tabs or norm_name(name) in tab_paths:
            raise SyncError("config", "Doppelte Listen-ID oder doppelter Pfad: %s" % name)
        tab_paths.add(norm_name(name))
        tabs[nid] = {"id": nid, "path": name, "text": text, "hash": text_hash(text),
                     "dirty": bool(n.get("dirty"))}   # QML bestätigt echte, ungespeicherte Änderungen
    st = res["stats"]
    touched = set()
    for nid, tab in tabs.items():
        key = norm_name(tab["path"])
        d = disk.get(key)
        base = S.get(nid)
        if base and norm_name(base.get("path", "")) != key:
            base = None                      # Pfad gewechselt (Rename lief schon): Base neu aufbauen
        touched.add(nid)
        if d is None:
            # Datei von aussen geloescht (oder noch nie geschrieben)
            if not tab["dirty"] and base and tab["hash"] == base.get("baseHash"):
                res["removed"].append({"id": nid})          # sauber und weg = bewusst geloescht
                S.pop(nid, None)
                st["removed"] += 1
            else:
                atomic_write(folder / tab["path"], tab["text"])   # dirty oder ohne Basis: Text retten
                S[nid] = base_entry(tab["path"], tab["text"])
                res["written"].append(nid)
                st["up"] += 1
            continue
        if tab["hash"] == d["hash"]:
            if not base or base.get("baseHash") != d["hash"]:
                S[nid] = base_entry(tab["path"], d["text"])
            if tab["dirty"]:
                res["written"].append(nid)       # konvergent: QML darf das Dirty-Flag loeschen
            continue
        if not tab["dirty"]:
            # Keine ungespeicherten Aenderungen laut QML: die Datei auf Disk hat Vorrang.
            # So kann ein veralteter Tab niemals eine externe Aenderung ueberschreiben.
            res["updated"].append({"id": nid, "path": d["path"], "text": d["text"], "conflict": False})
            S[nid] = base_entry(d["path"], d["text"])
            st["down"] += 1
            continue
        if base is None:
            # Dirty, aber keine Basis (z. B. State nach Ordnerwechsel verloren): Tab-Text hat Vorrang
            atomic_write(folder / tab["path"], tab["text"])
            S[nid] = base_entry(tab["path"], tab["text"])
            res["written"].append(nid)
            st["up"] += 1
            continue
        if tab["hash"] == base.get("baseHash"):
            # Als dirty markiert, aber textgleich mit der Basis: keine echte Aenderung, Disk hat Vorrang
            res["updated"].append({"id": nid, "path": d["path"], "text": d["text"], "conflict": False})
            S[nid] = base_entry(d["path"], d["text"])
            res["written"].append(nid)           # nichts zu schreiben: QML darf dirty loeschen
            st["down"] += 1
            continue
        if d["hash"] == base.get("baseHash"):
            atomic_write(folder / tab["path"], tab["text"])   # echte lokale Aenderung, Disk unveraendert: durchschreiben
            S[nid] = base_entry(tab["path"], tab["text"])
            res["written"].append(nid)
            st["up"] += 1
            continue
        merged = merge3(base.get("baseText", ""), tab["text"], d["text"])
        conflict = any(l.startswith(CONFLICT_MARK) for l in merged.splitlines())
        atomic_write(folder / tab["path"], merged)
        res["updated"].append({"id": nid, "path": d["path"], "text": merged, "conflict": conflict})
        S[nid] = base_entry(tab["path"], merged)
        res["written"].append(nid)
        st["up"] += 1
        st["down"] += 1
        if conflict:
            st["conflicts"] += 1
    # Neue Dateien von aussen (kein Tab dafuer): als Tab wiederauftauchen; eine vorhandene
    # State-Basis zum selben Pfad wird weiterverwendet (ID bleibt stabil).
    known_paths = {norm_name(t["path"]) for t in tabs.values()}
    state_by_path = {norm_name(b.get("path", "")): nid for nid, b in S.items()}
    for key, d in disk.items():
        if key in known_paths:
            continue
        nid = state_by_path.get(key) or note_id(folder, d["path"])
        while nid in tabs or (nid in S and norm_name(S[nid].get("path", "")) != key):
            nid += "x"                       # Kollision (praktisch unmöglich): eindeutig machen
        S[nid] = base_entry(d["path"], d["text"])
        res["added"].append({"id": nid, "path": d["path"], "text": d["text"]})
        touched.add(nid)
        st["down"] += 1
    # Verwaiste State-Eintraege (weder Tab noch Datei) still entfernen
    for nid in list(S.keys()):
        if nid not in touched and norm_name(S[nid].get("path", "")) not in disk:
            S.pop(nid, None)
    # Base-Hashes aller bekannten Dateien fuer die QML-Seite (Vorbedingung fürs Durchschreiben)
    res["files"] = [{"id": nid, "path": b.get("path", ""), "baseHash": b.get("baseHash", "")}
                    for nid, b in S.items()]
    res["ok"] = True
    return True                                # State hat sich geaendert


def cmd_write(payload, state, S, folder, res):
    """Durchschreiben geaenderter Tabs mit Hash-Vorbedingung; Konflikte werden gemeldet, nicht ueberschrieben."""
    written, conflicts = [], []
    for f in payload.get("files", []):
        nid, name = str(f.get("id") or ""), str(f.get("path") or "")
        if not nid or not valid_name(name) or not supported(name):
            raise SyncError("config", "Ungueltiger Listenpfad: %s" % name)
        text = norm_text(f.get("text") or "")
        if len(text.encode("utf-8")) > MAX_SIZE:
            raise SyncError("too_large", name)
        target = folder / name
        cur = None
        if target.exists():
            try:
                cur = read_text(target)
            except SyncError as ex:
                conflicts.append({"id": nid, "path": name, "error": ex.code})
                continue
        h = text_hash(text)
        if cur is not None and text_hash(cur) != str(f.get("baseHash") or "") and cur != text:
            conflicts.append({"id": nid, "path": name, "currentText": cur, "currentHash": text_hash(cur)})
            continue
        if cur != text:
            atomic_write(target, text)
        S[nid] = base_entry(name, text)
        written.append({"id": nid, "hash": h})
    res["written"] = written
    res["conflicts"] = conflicts
    res["ok"] = True
    return True


def cmd_create(payload, state, S, folder, res):
    name = str(payload.get("path") or "")
    if not valid_name(name) or not supported(name):
        raise SyncError("config", "Ungueltiger Dateiname: %s" % name)
    text = norm_text(payload.get("text") or "")
    target = folder / name
    if target.exists():
        raise SyncError("exists", name)
    atomic_write(target, text)
    nid = note_id(folder, name)
    S[nid] = base_entry(name, text)
    res.update({"ok": True, "id": nid, "path": name, "text": text, "hash": text_hash(text)})
    return True


def cmd_rename(payload, state, S, folder, res):
    nid = str(payload.get("id") or "")
    old = str(payload.get("from") or "")
    new = str(payload.get("to") or "")
    if not nid or not valid_name(old) or not valid_name(new) or not supported(new):
        raise SyncError("config", "Ungueltiger Rename-Auftrag")
    text = norm_text(payload.get("text") or "")
    src, dst = folder / old, folder / new
    if dst.exists():
        raise SyncError("exists", new)
    if src.exists():
        cur = read_text(src)
        if text_hash(cur) != str(payload.get("baseHash") or "") and cur != text:
            raise SyncError("conflict", old)
        if cur != text:
            atomic_write(src, text)
        os.rename(str(src), str(dst))
    else:
        atomic_write(dst, text)                 # Quelle von auss en geloescht: Text trotzdem retten
    S[nid] = base_entry(new, text)
    res.update({"ok": True, "id": nid, "path": new, "hash": text_hash(text)})
    return True


def cmd_delete(payload, state, S, folder, res):
    nid = str(payload.get("id") or "")
    name = str(payload.get("path") or "")
    if not nid or not valid_name(name):
        raise SyncError("config", "Ungueltiger Lösch-Auftrag")
    target = folder / name
    if target.exists():
        cur = read_text(target)
        if text_hash(cur) != str(payload.get("baseHash") or ""):
            raise SyncError("conflict", name)   # von auss en geaendert: nicht still löschen
        os.remove(str(target))
    S.pop(nid, None)
    res["ok"] = True
    return True


COMMANDS = {"scan": cmd_scan, "write": cmd_write, "create": cmd_create,
            "rename": cmd_rename, "delete": cmd_delete}


def handle(payload, data_dir):
    """Einstieg fuer QML (Subprozess) und Qt-App (direkt in Python)."""
    res = {"ok": False, "error": "", "detail": "", "updated": [], "added": [], "removed": [],
           "warnings": [], "stats": {"up": 0, "down": 0, "removed": 0, "conflicts": 0}}
    try:
        cmd = str(payload.get("cmd") or "")
        if cmd not in COMMANDS:
            raise SyncError("config", "Unbekanntes Kommando: %s" % cmd)
        if cmd == "scan" and not payload.get("complete", False):
            raise SyncError("incomplete", "Notizen werden noch geladen")   # wie list_sync: nichts löschen solange Tabs fehlen
        folder = folder_path(payload.get("cfg"))
        if not folder.is_dir():
            if cmd == "scan":
                # Ordner geloescht/nicht verfuegbar: der Kanal ist leer (Disk hat Vorrang).
                # State verfallen lassen, damit ein wieder auftauchender Ordner alles neu
                # einliest; die Tabs entfernt die QML-Seite anhand der folder_missing-Meldung.
                data_dir = Path(data_dir)
                key = hashlib.sha256(str(folder).encode("utf-8")).hexdigest()
                try:
                    state, reset = load_state(data_dir / STATE_NAME, key)
                except SyncError:
                    state, reset = {"key": key, "files": {}}, True   # kaputter State: nicht anfassen
                if not reset and state["files"]:
                    state["files"] = {}
                    state["key"] = key
                    save_state(data_dir / STATE_NAME, state)
                res.update({"ok": False, "error": "folder_missing", "detail": str(folder)})
                return res
            raise SyncError("folder_missing", str(folder))
        data_dir = Path(data_dir)
        key = hashlib.sha256(str(folder).encode("utf-8")).hexdigest()
        state, reset = load_state(data_dir / STATE_NAME, key)
        S = state["files"]
        if reset:
            S = state["files"] = {}             # Ordnerwechsel: alter State verfällt, Dateien bleiben unangetastet
        changed = COMMANDS[cmd](payload, state, S, folder, res)
        if changed or reset:
            state["key"] = key
            save_state(data_dir / STATE_NAME, state)
    except SyncError as e:
        res.update({"ok": False, "error": e.code, "detail": e.detail})
    except Exception as e:
        res.update({"ok": False, "error": "error", "detail": str(e)})
    return res


def main():
    args = sys.argv[1:]
    data_dir = Path(args[args.index("--data-dir") + 1]) if "--data-dir" in args else Path.home() / ".local/share/freenotes"
    try:
        payload = json.loads(base64.b64decode(sys.stdin.read().strip()).decode("utf-8"))
        res = handle(payload, data_dir)
    except Exception as e:
        res = {"ok": False, "error": "error", "detail": str(e)}
    sys.stdout.write(base64.b64encode(json.dumps(res).encode("ascii")).decode("ascii") + "\n")


if __name__ == "__main__":
    main()
