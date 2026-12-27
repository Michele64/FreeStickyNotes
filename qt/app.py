#!/usr/bin/env python3
"""Free Sticky Notes - eigenständige Qt-Version (Xfce, GNOME, KDE, ...). Version 1.45.12

Startet die QML-Oberfläche (qml/), stellt Einstellungen, Shell-Befehle und Übersetzungen bereit
und legt ein Symbol im Systemabschnitt an. Notizen liegen in ~/.local/share/freenotes-qt/.
"""
import base64, ctypes, json, locale, os, re, shlex, shutil, signal, subprocess, sys, threading, time
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "scripts"))
import nc_sync
import list_sync
import local_lists
import lyrics
from PySide6.QtCore import QLocale, QObject, QProcess, QProcessEnvironment, QFileInfo, QTimer, QUrl, Signal, Slot, QLockFile, QDir, QMetaObject, Qt, Property
from PySide6.QtGui import QColor, QGuiApplication, QIcon, QImage, QPainter, QPen
from PySide6.QtQml import QQmlApplicationEngine, QQmlPropertyMap
from PySide6.QtQuick import QQuickImageProvider
from PySide6.QtWidgets import QApplication, QFileIconProvider, QMenu, QSystemTrayIcon

APP_VERSION = "1.45.12"
HERE = Path(__file__).resolve().parent
DATA = Path.home() / ".local/share/freenotes-qt"      # auch unter macOS (versteckter Ordner im Benutzerordner)
MAC = sys.platform == "darwin"
# Windows (zum Testen auf anderen Systemen mit FSN_FAKE_WIN=1 nachstellbar): dort gibt es keine Unix-Shell,
# die Befehle der Oberfläche führt das Backend selbst in Python aus (siehe win_command)
WIN = sys.platform == "win32" or os.environ.get("FSN_FAKE_WIN") == "1"
NOQUIT_KEYS = {"notesData"}          # große Notizdaten nicht in die Einstellungsdatei schreiben (liegen in notes.json)


# Ersatznamen, falls das Symbolthema ein Symbol nicht kennt (der Name steht in den Notizen wie in Plasma: image://icon/NAME)
ICON_FALLBACKS = {
    "application-epub+zip": ["x-office-document", "text-x-generic"],
    "text-x-script": ["text-x-generic", "application-x-executable"],
    "x-office-presentation": ["x-office-document", "text-x-generic"],
    "x-office-spreadsheet": ["x-office-document", "text-x-generic"],
    "package-x-generic": ["application-x-archive", "application-zip", "text-x-generic"],
    "application-x-cd-image": ["media-optical", "text-x-generic"],
    "font-x-generic": ["application-x-font-ttf", "text-x-generic"],
    "applications-graphics": ["image-x-generic", "text-x-generic"],
}


# macOS: welche Dateiendung für welchen Symbolnamen (QFileIconProvider liefert das Finder-Symbol)
MAC_EXT = {
    "video-x-generic": "mp4", "application-pdf": "pdf", "x-office-document": "docx", "x-office-spreadsheet": "xlsx",
    "x-office-presentation": "pptx", "package-x-generic": "zip", "application-epub+zip": "epub", "text-x-script": "sh",
    "application-x-executable": "app", "application-x-cd-image": "iso", "font-x-generic": "ttf",
    "applications-graphics": "png", "application-octet-stream": "bin", "text-x-generic": "txt",
}


# Windows: abweichende Endungen (Programme, Skripte)
WIN_EXT = {"application-x-executable": "exe", "text-x-script": "bat"}


class IconProvider(QQuickImageProvider):
    """Liefert image://icon/NAME aus dem Symbolthema des Desktops (wie das Plasma-Gegenstück); ohne Thema ein einfaches Blatt."""

    def __init__(self):
        super().__init__(QQuickImageProvider.ImageType.Image)

    def requestImage(self, id, size, requestedSize):
        name = id.split("?")[0]
        edge = max(32, requestedSize.width() * 2 if requestedSize.width() > 0 else 32)
        if (MAC or WIN) and name in MAC_EXT:    # macOS/Windows: Dateisymbole des Systems nach Dateiendung
            ext = WIN_EXT.get(name, MAC_EXT[name]) if WIN else MAC_EXT[name]
            ic = QFileIconProvider().icon(QFileInfo(("C:/fsn_symbol." if WIN else "/tmp/x.") + ext))
            if not ic.isNull():
                img = ic.pixmap(edge, edge).toImage()
                if not img.isNull():
                    return img
        for n in [name] + ICON_FALLBACKS.get(name, ["text-x-generic"]) + ["unknown", "application-octet-stream"]:
            ic = QIcon.fromTheme(n)
            if not ic.isNull():
                img = ic.pixmap(edge, edge).toImage()
                if not img.isNull():
                    return img
        img = QImage(edge, edge, QImage.Format.Format_ARGB32_Premultiplied)
        img.fill(0)
        pt = QPainter(img)
        pt.setRenderHint(QPainter.RenderHint.Antialiasing)
        col = QGuiApplication.palette().text().color()
        pt.setPen(QPen(col, edge / 14))
        c2 = QColor(col)
        c2.setAlpha(30)
        pt.setBrush(c2)
        pt.drawRoundedRect(edge * 0.2, edge * 0.08, edge * 0.6, edge * 0.84, edge * 0.06, edge * 0.06)
        for i in range(3):
            y = edge * (0.35 + 0.15 * i)
            pt.drawLine(int(edge * 0.32), int(y), int(edge * 0.68), int(y))
        pt.end()
        return img


def detect_icon_theme():
    """Name des Symbolthemas des Desktops (GNOME, Xfce, KDE), wenn Qt keins vorgibt."""
    if MAC or WIN:
        return ""
    cmds = [["gsettings", "get", "org.gnome.desktop.interface", "icon-theme"],
            ["xfconf-query", "-c", "xsettings", "-p", "/Net/IconThemeName"],
            ["kreadconfig6", "--group", "Icons", "--key", "Theme"],
            ["kreadconfig5", "--group", "Icons", "--key", "Theme"]]
    for c in cmds:
        try:
            out = subprocess.run(c, capture_output=True, text=True, timeout=2).stdout.strip().strip("'\"")
        except Exception:
            continue
        if out:
            return out
    return ""


def find(*names):
    for n in names:
        for base in (HERE, HERE.parent):
            p = base / n
            if p.exists():
                return p
    return None


# ---------- Übersetzungen (.po) ----------
def parse_po(path):
    cat, mid, mplural, cur, forms = {}, None, None, None, {}
    def unq(s):
        return json.loads(s)
    def flush():
        nonlocal mid, mplural, forms
        if mid:
            if mplural is not None and forms:
                vals = [forms[k] for k in sorted(forms)]
                if any(vals):
                    cat[mid] = vals
            elif forms.get(0):
                cat[mid] = forms[0]
        mid, mplural, forms = None, None, {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.startswith("msgid_plural"):
            mplural, cur = unq(line[12:].strip()), "pl"
        elif line.startswith("msgid"):
            flush()
            mid, cur = unq(line[5:].strip()), "id"
        elif line.startswith("msgstr["):
            m = re.match(r"msgstr\[(\d+)\]\s*(.*)", line)
            cur = int(m.group(1))
            forms[cur] = unq(m.group(2))
        elif line.startswith("msgstr"):
            cur = 0
            forms[0] = unq(line[6:].strip())
        elif line.startswith('"') and cur is not None:
            t = unq(line)
            if cur == "id":
                mid += t
            elif cur == "pl":
                mplural += t
            else:
                forms[cur] = forms.get(cur, "") + t
    flush()
    cat.pop("", None)
    return cat


def load_catalog():
    """Wählt die Sprache aus LC_ALL/LC_MESSAGES/LANGUAGE/LANG bzw. der Systemsprache: erst z. B. pt_BR, dann pt (-> pt_BR); sonst Englisch."""
    raw = ""
    for var in ("LC_ALL", "LC_MESSAGES", "LANGUAGE", "LANG"):
        v = os.environ.get(var, "")
        if v and v != "C":
            raw = v
            break
    if not raw:
        raw = QLocale.system().name()                 # Windows/macOS: Systemsprache statt Umgebungsvariablen
    full = raw.split(":")[0].split(".")[0].split("@")[0]                 # z. B. pt_BR
    base = full.split("_")[0].lower()
    cands = [full, base] + {"pt": ["pt_BR"], "zh": [] if full in ("zh_TW", "zh_HK", "zh_MO") else ["zh_CN"]}.get(base, [])      # Traditionelles Chinesisch nicht mit vereinfachtem ersetzen
    lang, po = "en", None
    for c in cands:
        po = find("translate/%s.po" % c, "share/translate/%s.po" % c)
        if po:
            lang = c
            break
    cat = parse_po(po) if po else {}
    cat["__lang"] = lang
    return cat


def tr(cat, s):
    v = cat.get(s)
    return v if isinstance(v, str) else s


# ---------- Einstellungen ----------
def load_defaults():
    xml = find("qml/config.xml")
    defaults = {}
    for e in ET.parse(xml).getroot().iter("{http://www.kde.org/standards/kcfg/1.0}entry"):
        t = e.get("type")
        d = e.find("{http://www.kde.org/standards/kcfg/1.0}default")
        raw = d.text if d is not None and d.text is not None else ""
        defaults[e.get("name")] = (raw.lower() == "true") if t == "Bool" else (int(raw or 0) if t == "Int" else raw)
    return defaults


def win_command(cmd):
    """Windows-Ersatz für die Shell-Befehle der Oberfläche (Sicherungen schreiben/lesen, Bilder ablegen).
    Rückgabe: (Ausgabe, Exit-Code). Erkannt wird der Befehl am Marker "# FSN-..." bzw. an seiner Form."""
    tag = re.search(r"# FSN-(\w+)", cmd)
    tag = tag.group(1) if tag else ""
    if tag == "WRITE":                  # printf %s 'BASE64' | base64 -d > NAME.tmp
        m = re.search(r"printf %s '([A-Za-z0-9+/=]*)' \| base64 -d > (\S+?)\.tmp", cmd)
        if not m:
            return "ERR write", 1
        name = os.path.basename(m.group(2))
        DATA.mkdir(parents=True, exist_ok=True)
        target = DATA / name
        if name == "notes.json" and target.exists():
            shutil.copyfile(target, DATA / "notes.json.prev")       # vorheriger Stand
        tmp = DATA / (name + ".tmp")
        tmp.write_bytes(base64.b64decode(m.group(1)))
        tmp.replace(target)
        return "", 0
    if tag == "RESTORE":
        f = DATA / "notes.json"
        if f.is_file():
            return base64.b64encode(f.read_bytes()).decode("ascii"), 0
        if not (DATA / "sync-state.json").exists() and not (DATA / "list-sync-state.json").exists():
            return "FSN-FRESH-NO-STATE", 0
        return "FSN-RESTORE-ERROR", 1
    if tag == "RESTORESET":
        f = DATA / "settings.json"
        if not f.is_file():
            return "", 1
        return base64.b64encode(f.read_bytes()).decode("ascii"), 0
    if tag == "ICONS":                  # Symbole liefert unter Windows der IconProvider (Explorer-Symbole)
        return "", 0
    if tag == "IMG":
        toks = shlex.split(re.sub(r"\s*# FSN-IMG \d+\s*$", "", cmd), posix=True)
        if len(toks) >= 4 and toks[0] == "sh" and toks[1].endswith("paste_image.sh"):
            return win_paste_image(toks[2], toks[3])
        if toks[:2] == ["mkdir", "-p"] and "cp" in toks:                # Bild aus Drag & Drop in den Bilderordner kopieren
            i = toks.index("cp")
            args = [t for t in toks[i + 1:] if t != "--"]
            Path(toks[2]).mkdir(parents=True, exist_ok=True)
            shutil.copyfile(args[0], args[1])
            return "", 0
    return "ERR unbekannter Befehl", 1


def win_paste_image(folder, base):    # (heißt historisch so, wird auf allen Systemen genutzt)
    """Bild aus der Zwischenablage als PNG im Bilderordner ablegen: "OK <Datei>" oder "NOIMG"."""
    img = QGuiApplication.clipboard().image()
    if img.isNull():
        return "NOIMG", 0
    Path(folder).mkdir(parents=True, exist_ok=True)
    name = base + ".png"
    if not img.save(str(Path(folder) / name), "PNG"):
        return "NOIMG", 0
    return "OK " + name, 0


def _launch_args():
    """Befehl, mit dem die App gestartet wird (für Autostart): [Programm, app.py]."""
    exe = sys.executable
    if WIN and exe.lower().endswith("python.exe"):
        exe = exe[:-len("python.exe")] + "pythonw.exe"         # ohne Konsolenfenster
    return [exe, str(Path(__file__).resolve())]


def _autostart_paths():
    if sys.platform == "darwin":
        return [Path.home() / "Library/LaunchAgents/org.chesi.freenotes-qt.plist"]
    if WIN:
        startup = Path(os.environ.get("APPDATA", "")) / "Microsoft/Windows/Start Menu/Programs/Startup/Freie Haftnotizen.lnk"
        return [startup]
    return [Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "autostart/org.chesi.freenotes-qt.desktop"]


_RUN_KEY = r"Software\Microsoft\Windows\CurrentVersion\Run"


def autostart_enabled():
    if WIN and sys.platform == "win32":
        try:
            import winreg
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, _RUN_KEY) as k:
                winreg.QueryValueEx(k, "FreieHaftnotizen")
                return True
        except OSError:
            pass
    return any(p.exists() for p in _autostart_paths())


def set_autostart(on):
    """Start beim Anmelden ein-/ausschalten (Linux: ~/.config/autostart, Windows: Registry Run, macOS: LaunchAgent)."""
    exe, script = _launch_args()
    if WIN and sys.platform == "win32":
        import winreg
        with winreg.CreateKey(winreg.HKEY_CURRENT_USER, _RUN_KEY) as k:
            if on:
                winreg.SetValueEx(k, "FreieHaftnotizen", 0, winreg.REG_SZ, '"%s" "%s"' % (exe, script))
            else:
                try:
                    winreg.DeleteValue(k, "FreieHaftnotizen")
                except OSError:
                    pass
        if not on:
            for p in _autostart_paths():                         # Verknüpfung aus install_win.ps1 -Autostart
                p.unlink(missing_ok=True)
        return
    path = _autostart_paths()[0]
    if not on:
        path.unlink(missing_ok=True)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if sys.platform == "darwin":
        path.write_text('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                        '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict>\n'
                        '<key>Label</key><string>org.chesi.freenotes-qt</string>\n'
                        '<key>ProgramArguments</key><array><string>%s</string><string>%s</string></array>\n'
                        '<key>RunAtLoad</key><true/>\n</dict></plist>\n' % (exe, script), encoding="utf-8")
    else:
        launcher = Path.home() / ".local/bin/freenotes-qt"
        cmd = '"%s"' % launcher if launcher.exists() else '"%s" "%s"' % (exe, script)
        path.write_text("[Desktop Entry]\nType=Application\nName=Free Sticky Notes\nName[de]=Freie Haftnotizen\n"
                        "Exec=%s\nIcon=org.chesi.freenotes\nX-GNOME-Autostart-enabled=true\nStartupNotify=false\n" % cmd, encoding="utf-8")


class _XClientMessage(ctypes.Structure):
    _fields_ = [("type", ctypes.c_int), ("serial", ctypes.c_ulong), ("send_event", ctypes.c_int),
                ("display", ctypes.c_void_p), ("window", ctypes.c_ulong), ("message_type", ctypes.c_ulong),
                ("format", ctypes.c_int), ("data", ctypes.c_long * 5)]


def x11_skip_taskbar(win_id):
    """Fenster aus Dock/Taskleiste und Fensterwechsler ausblenden (_NET_WM_STATE_SKIP_TASKBAR/SKIP_PAGER) - nur X11."""
    x = ctypes.CDLL("libX11.so.6")
    x.XOpenDisplay.restype = ctypes.c_void_p
    x.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x.XInternAtom.restype = ctypes.c_ulong
    x.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
    x.XDefaultRootWindow.restype = ctypes.c_ulong
    x.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
    x.XSendEvent.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_long, ctypes.c_void_p]
    x.XFlush.argtypes = [ctypes.c_void_p]
    x.XCloseDisplay.argtypes = [ctypes.c_void_p]
    d = x.XOpenDisplay(None)
    if not d:
        return
    try:
        ev = _XClientMessage()
        ev.type = 33                                             # ClientMessage
        ev.send_event = 1
        ev.display = d
        ev.window = int(win_id)
        ev.message_type = x.XInternAtom(d, b"_NET_WM_STATE", 0)
        ev.format = 32
        ev.data[0] = 1                                           # _NET_WM_STATE_ADD
        ev.data[1] = x.XInternAtom(d, b"_NET_WM_STATE_SKIP_TASKBAR", 0)
        ev.data[2] = x.XInternAtom(d, b"_NET_WM_STATE_SKIP_PAGER", 0)
        ev.data[3] = 1
        x.XSendEvent(d, x.XDefaultRootWindow(d), 0, (1 << 20) | (1 << 19), ctypes.byref(ev))   # SubstructureRedirect|Notify
        x.XFlush(d)
    finally:
        x.XCloseDisplay(d)


def hide_tool_windows_from_taskbar():
    """Alle Notizfenster (Qt.Tool) gelten als sichtbar-gewordene Fenster nur einmal pro Anzeige; Aufruf per Timer."""
    seen = hide_tool_windows_from_taskbar.seen
    alive = set()
    for w in QGuiApplication.topLevelWindows():
        if not w.isVisible() or (w.flags() & Qt.WindowType_Mask) != Qt.Tool:
            continue
        wid = int(w.winId())
        alive.add(wid)
        if wid not in seen:
            seen.add(wid)
            try:
                x11_skip_taskbar(wid)
            except Exception:
                pass
    seen.intersection_update(alive)                              # wieder ausgeblendet -> beim nächsten Anzeigen erneut setzen


hide_tool_windows_from_taskbar.seen = set()


def desktop_notify(title, text, action_label, on_action):
    """Benachrichtigung direkt über org.freedesktop.Notifications (per gdbus) - unabhängig davon, ob der Systemabschnitt
    Meldungen kann (Xfce, Plank, ...). Klick auf die Meldung oder die Schaltfläche ruft on_action() (aus einem Hintergrund-Thread).
    Gibt False zurück, wenn kein Benachrichtigungsdienst erreichbar ist."""
    gdbus = shutil.which("gdbus")
    if not gdbus:
        return False
    try:
        r = subprocess.run([gdbus, "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications",
                            "--method", "org.freedesktop.Notifications.Notify", "Free Sticky Notes", "0", "org.chesi.freenotes", title, text,
                            "['default','%s']" % action_label.replace("\\", "\\\\").replace("'", "\\'"), "{}", "20000"],
                           capture_output=True, text=True, timeout=10)
    except Exception as e:
        print("Benachrichtigung:", e)
        return False
    m = re.search(r"uint32 (\d+)", r.stdout or "")
    if r.returncode != 0 or not m:
        print("Benachrichtigung:", (r.stderr or r.stdout or "").strip())
        return False
    nid = m.group(1)

    def watch():
        try:
            p = subprocess.Popen([gdbus, "monitor", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications"],
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
            timer = threading.Timer(600, p.kill)
            timer.start()
            for line in p.stdout:
                if ("uint32 %s," % nid) in line:
                    if "ActionInvoked" in line:
                        on_action()
                        break
                    if "NotificationClosed" in line:
                        break
            timer.cancel()
            p.kill()
        except Exception as e:
            print("Benachrichtigung:", e)
    threading.Thread(target=watch, daemon=True).start()
    return True


RELEASES_URL = "https://github.com/Michele64/FreeStickyNotes/releases/latest"
RELEASES_API = os.environ.get("FSN_RELEASE_API") or "https://api.github.com/repos/Michele64/FreeStickyNotes/releases?per_page=30"


def _vtuple(v):
    return tuple(int(x) for x in re.findall(r"\d+", v)[:3])


def latest_qt_release():
    """Neueste veröffentlichte Version der Qt-App (Release-Tag qt-vX.Y.Z mit ZIP-Datei) oder None."""
    import urllib.request
    if not os.environ.get("FSN_RELEASE_API"):
        # Zuerst der Atom-Feed der Release-Seite: zählt nicht gegen das Anfragelimit der GitHub-API (60 pro Stunde ohne Anmeldung)
        try:
            feed = RELEASES_API.split("/releases")[0].replace("api.github.com/repos", "github.com") + "/releases.atom"
            with urllib.request.urlopen(urllib.request.Request(feed, headers={"User-Agent": "freenotes-update"}), timeout=15) as r:
                vs = [m.group(1) for m in re.finditer(r"/releases/tag/qt-v(\d+\.\d+\.\d+)", r.read().decode("utf-8", "replace"))]
            if vs:
                return max(vs, key=_vtuple)
            # GitHub führt die qt-v-Releases im Feed teils nicht auf: dann die v-Versionen durchgehen und per HEAD prüfen,
            # ob es dazu die Qt-Datei gibt (Plasmoid und Qt-App tragen immer dieselbe Versionsnummer)
            with urllib.request.urlopen(urllib.request.Request(feed, headers={"User-Agent": "freenotes-update"}), timeout=15) as r:
                pv = sorted({m.group(1) for m in re.finditer(r"/releases/tag/v(\d+\.\d+\.\d+)", r.read().decode("utf-8", "replace"))}, key=_vtuple, reverse=True)
            base = feed.rsplit("/releases.atom", 1)[0]
            for v in pv[:6]:
                try:
                    url = "%s/releases/download/qt-v%s/FreeStickyNotes-Qt-%s.zip" % (base, v, v)
                    with urllib.request.urlopen(urllib.request.Request(url, method="HEAD", headers={"User-Agent": "freenotes-update"}), timeout=15):
                        return v
                except Exception:
                    continue
        except Exception:
            pass
    req = urllib.request.Request(RELEASES_API, headers={"User-Agent": "freenotes-update", "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=15) as r:
        rels = json.load(r)
    best = None
    for rel in rels:
        if rel.get("draft") or rel.get("prerelease"):
            continue
        m = re.fullmatch(r"qt-v(\d+\.\d+\.\d+)", rel.get("tag_name", ""))
        if m and any(a.get("name") == "FreeStickyNotes-Qt-%s.zip" % m.group(1) for a in rel.get("assets", [])):
            if best is None or _vtuple(m.group(1)) > _vtuple(best):
                best = m.group(1)
    if best is None and not os.environ.get("FSN_RELEASE_API"):
        # Die Release-Liste von GitHub enthält die qt-v-Releases nicht immer (Sortierung nach Commit-Datum): Tags direkt abfragen
        base = RELEASES_API.split("/releases")[0]
        def get(url):
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "freenotes-update", "Accept": "application/vnd.github+json"}), timeout=15) as r:
                return json.load(r)
        tags = sorted({m.group(1) for t in get(base + "/tags?per_page=100") for m in [re.fullmatch(r"qt-v(\d+\.\d+\.\d+)", t.get("name", ""))] if m},
                      key=_vtuple, reverse=True)
        for v in tags[:5]:
            try:
                rel = get(base + "/releases/tags/qt-v" + v)
            except Exception:
                continue
            if not rel.get("draft") and not rel.get("prerelease") and any(a.get("name") == "FreeStickyNotes-Qt-%s.zip" % v for a in rel.get("assets", [])):
                return v
    return best


class Backend(QObject):
    """Führt Shell-Befehle für die QML-Oberfläche aus (Bilder kopieren, Sicherungen schreiben, ...)."""
    finished = Signal(str, str, int)
    _sync_done = Signal(str, str)                  # Ergebnis des Nextcloud-Abgleichs (aus dem Hintergrund-Thread)

    naturalScrollChanged = Signal()               # Geraetzustand "Natuerliches Scrollen" hat sich geaendert

    def _get_natural_scroll(self):
        return self._natural_scroll

    naturalScroll = Property(bool, _get_natural_scroll, notify=naturalScrollChanged)

    def __init__(self):
        super().__init__()
        self._procs = set()
        self._natural_scroll = False
        self._sync_done.connect(lambda cmd, out: self.finished.emit(cmd, out, 0))

    def setup_natural_scroll(self):
        """Fragt alle 15 s den Geraetezustand "Natuerliches Scrollen" ab (Skript scripts/natural-scroll.sh).

        Hintergrund: Die Lautstaerke-Scrollrichtung des notiz-internen Players soll unabhaengig von der
        Systemeinstellung sein (Scroll nach oben = lauter). Unter X11 invertiert libinput die Scrollwerte,
        ohne dass Qt das ueber event.inverted meldet – die xinput-Abfrage ist die Ground Truth."""
        if not sys.platform.startswith("linux"):
            return

        def work():
            val = False
            try:
                script = Path(__file__).resolve().parent / "scripts" / "natural-scroll.sh"
                out = subprocess.run(["sh", str(script)], capture_output=True, text=True, timeout=10).stdout.strip()
                val = (out == "true")
            except Exception:
                pass
            if val != self._natural_scroll:
                self._natural_scroll = val
                self.naturalScrollChanged.emit()

        self._ns_timer = QTimer(self)
        self._ns_timer.setInterval(15000)
        self._ns_timer.timeout.connect(lambda: threading.Thread(target=work, daemon=True).start())
        self._ns_timer.start()
        threading.Thread(target=work, daemon=True).start()

    updateInfo = Signal(str, bool, str)            # neueste Version, ist neuer als die laufende, Fehlertext

    updateAvailable = Signal(str)                  # nur von der automatischen Prüfung: neue Version, noch nicht gemeldet
    updateClicked = Signal()                       # Klick auf die Benachrichtigung (aus dem Hintergrund-Thread)
    updateFailed = Signal(str)                     # Update-Skript endete mit Fehler: letzte Zeilen des Protokolls
    updateFinished = Signal()                      # Update-Skript endete ohne Fehler, aber ohne Neustart (z. B. „bereits aktuell“)

    def setup_auto_update(self, cfg, tray, cat, save, tray_action=None, show_about=None):
        """Automatische Prüfung: 15 s nach dem Start und danach alle 12 Stunden; jede Version wird nur einmal gemeldet."""
        self._cfg, self._tray, self._cat, self._save, self._pending = cfg, tray, cat, save, None
        self._tray_action, self._show_about = tray_action, show_about
        self._upd_state, self._upd_latest = "unknown", ""      # unknown | newer | current | failed (für den Tray-Eintrag)
        self._refresh_tray_action()
        if tray_action is not None:
            tray_action.triggered.connect(self._tray_action_clicked)
        self.updateInfo.connect(self._on_update_info)
        self.updateFailed.connect(self._on_update_failed)
        self.updateFinished.connect(self._on_update_finished)
        self._last_check = 0.0
        menu = tray.contextMenu()
        if menu is not None:                        # Tray-Menü geöffnet: Update-Stand erneuern, wenn die letzte Prüfung länger als 5 Minuten her ist
            menu.aboutToShow.connect(self._menu_shown)
        self._notified = set()                     # pro Programmstart wird jede Version einmal gemeldet (nach einem Neustart wieder)
        self.updateAvailable.connect(self._notify_update)
        self.updateClicked.connect(self._message_clicked)
        tray.messageClicked.connect(self._message_clicked)
        self._first = QTimer(self)
        self._first.setSingleShot(True)
        self._first.setInterval(int(os.environ.get("FSN_UPDATE_DELAY", "15000")))
        self._first.timeout.connect(self.auto_check)
        self._first.start()
        self._again = QTimer(self)
        self._again.setInterval(12 * 3600 * 1000)
        self._again.timeout.connect(self.auto_check)
        self._again.start()

    @Slot()
    def _menu_shown(self):
        if self._upd_state in ("current", "unknown", "failed") and time.time() - self._last_check > 300:
            self.checkUpdate()

    def auto_check(self, retries=0):
        if retries == 0 and not self._cfg.value("autoUpdateCheck"):
            return
        self._last_check = time.time()
        def work():
            try:
                latest = latest_qt_release()
                if not latest:
                    self.updateInfo.emit("", False, "no release")
                    return
                newer = _vtuple(latest) > _vtuple(APP_VERSION)
                self.updateInfo.emit(latest, newer, "")
                if newer and latest not in self._notified:
                    self.updateAvailable.emit(latest)
            except Exception as e:
                print("Update-Prüfung:", e)
                if retries < 3:                     # noch kein Netz (Autostart)? nach 60 s erneut versuchen
                    t = threading.Timer(60, self.auto_check, args=(retries + 1,))
                    t.daemon = True
                    t.start()
        threading.Thread(target=work, daemon=True).start()

    def _refresh_tray_action(self):
        a = self._tray_action
        if a is None:
            return
        st, v = self._upd_state, self._upd_latest
        if st == "newer":
            a.setText(tr(self._cat, "Update available: version %1 – install now").replace("%1", v))
        elif st == "current":
            a.setText(tr(self._cat, "Up to date – version %1").replace("%1", APP_VERSION))
        elif st == "failed":
            a.setText(tr(self._cat, "Update failed – try again"))
        elif st == "checking":
            a.setText(tr(self._cat, "Checking for updates …"))
        else:
            a.setText(tr(self._cat, "Check for updates …"))

    @Slot(str, bool, str)
    def _on_update_info(self, latest, newer, error):
        if self._upd_state == "running":
            return
        self._upd_state, self._upd_latest = ("unknown", "") if error else (("newer" if newer else "current"), latest)
        self._refresh_tray_action()

    @Slot(str)
    def _on_update_failed(self, tail):
        self._upd_state = "failed"
        self._refresh_tray_action()
        self._show_message(tr(self._cat, "Update failed"), tr(self._cat, "Details: %1").replace("%1", "/tmp/fsn-update.log") + ("\n" + tail if tail else ""))

    @Slot()
    def _on_update_finished(self):
        # update.sh endete mit rc 0, aber ohne die App neu zu starten (z. B. „bereits die neueste Version“):
        # nicht in „running“ hängen bleiben, sondern zurück zur Prüfung
        if self._upd_state == "running":
            self._upd_state = "checking"
            self._refresh_tray_action()
            self.checkUpdate()

    @Slot()
    def _tray_action_clicked(self):
        if self._upd_state in ("newer", "failed"):
            self._upd_state = "running"
            if not self.startUpdate():       # Skript fehlt o. ä. (Release-Seite wurde bereits geöffnet): nicht in „running“ hängen bleiben
                self._upd_state = "unknown"
                self._refresh_tray_action()
        elif self._upd_state == "current":
            if self._show_about:
                self._show_about()
        elif self._upd_state != "checking":         # noch nicht geprüft / Prüfung fehlgeschlagen: nur suchen, Ergebnis erscheint im Tray-Eintrag
            self._upd_state = "checking"
            self._refresh_tray_action()
            self.checkUpdate()

    def _show_message(self, title, text, action=False):
        """Zeigt eine Meldung: direkt über den Benachrichtigungsdienst, sonst Tray-Meldung, sonst notify-send."""
        if not WIN and sys.platform != "darwin" and desktop_notify(title, text, tr(self._cat, "Install now") if action else "", self.updateClicked.emit if action else (lambda: None)):
            return
        if self._tray.isVisible() and QSystemTrayIcon.supportsMessages():
            self._tray.showMessage(title, text, QSystemTrayIcon.MessageIcon.Information, 20000)
        elif not WIN and shutil.which("notify-send"):
            subprocess.Popen(["notify-send", "-i", "org.chesi.freenotes", title, text], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            print("Update-Meldung: keine Möglichkeit, eine Benachrichtigung anzuzeigen")

    @Slot(str)
    def _notify_update(self, latest):
        self._notified.add(latest)
        title = tr(self._cat, "Free Sticky Notes")
        if latest == "test":                        # --notify-test: Diagnose, ein Klick tut nichts
            text, self._pending = "Test", None
        else:
            text = tr(self._cat, "Version %1 is available.").replace("%1", latest) + " " + tr(self._cat, "Click to install.")
            self._pending = latest
        print("Update-Meldung:", text)
        self._show_message(title, text, action=True)

    @Slot()
    def _message_clicked(self):
        if self._pending:
            self._pending = None
            self.startUpdate()

    @Slot()
    def checkUpdate(self):
        """Fragt im Hintergrund GitHub nach der neuesten Version (Ergebnis: Signal updateInfo)."""
        self._last_check = time.time()
        def work():
            try:
                latest = latest_qt_release()
                if not latest:
                    self.updateInfo.emit("", False, "no release")
                else:
                    self.updateInfo.emit(latest, _vtuple(latest) > _vtuple(APP_VERSION), "")
            except Exception as e:
                self.updateInfo.emit("", False, str(e) or "error")
        threading.Thread(target=work, daemon=True).start()

    @Slot(result=bool)
    def startUpdate(self):
        """Startet update.sh --download qt (Windows: update_win.ps1 -Silent) losgelöst von der App (sie wird dabei beendet und neu gestartet).
        Gibt False zurück, wenn das nicht geht (Skript fehlt) - dann wird die Release-Seite im Browser geöffnet."""
        script = HERE / ("update_win.ps1" if WIN else "update.sh")
        print("Update: starte", script)
        if not script.exists():
            from PySide6.QtGui import QDesktopServices
            QDesktopServices.openUrl(QUrl(RELEASES_URL))
            return False
        if WIN:                         # PowerShell ohne Fenster, losgelöst von der App (der Installer beendet sie und startet sie neu)
            try:
                subprocess.Popen(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", str(script), "-Silent"],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, close_fds=True,
                                 creationflags=0x08000000 | 0x00000200)      # CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP
                return True
            except Exception as e:
                print("Update:", e)
                return False
        try:
            log = open("/tmp/fsn-update.log", "w")
            proc = subprocess.Popen(["bash", str(script), "--download", "qt"], stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT,
                                    start_new_session=True, close_fds=True)
            def watch():                    # bei Erfolg beendet der Installer die App; Fehler werden gemeldet, ein Ende ohne Neustart (rc 0) zurückgemeldet
                rc = proc.wait()
                if rc != 0:
                    try:
                        lines = [l.strip() for l in open("/tmp/fsn-update.log", errors="replace").read().splitlines() if l.strip()]
                        tail = lines[-1] if lines else ""
                    except Exception:
                        tail = ""
                    self.updateFailed.emit(tail)
                else:
                    self.updateFinished.emit()
            threading.Thread(target=watch, daemon=True).start()
            return True
        except Exception as e:
            print("Update:", e)
            return False

    @Slot(result=bool)
    def autostartEnabled(self):
        try:
            return autostart_enabled()
        except Exception:
            return False

    @Slot(bool)
    def setAutostart(self, on):
        try:
            set_autostart(on)
        except Exception as e:
            print("Autostart:", e)

    @Slot(str)
    def run(self, cmd):
        if "# FSN-SYNC" in cmd or "# FSN-LIST-SYNC" in cmd or "# FSN-LIST-PROBE" in cmd or "# FSN-LOCAL-" in cmd:   # direkt in Python, auf allen Systemen ohne Shell
            m = re.search(r"printf %s '([^']*)'", cmd)

            def work(b64=m.group(1) if m else ""):
                try:
                    payload = json.loads(base64.b64decode(b64).decode("utf-8"))
                    if "# FSN-LOCAL-" in cmd:
                        res = local_lists.handle(payload, DATA)
                    elif "# FSN-LIST-" in cmd:
                        res = list_sync.sync(payload, DATA)
                    else:
                        res = nc_sync.sync(payload, DATA, DATA / "images")
                except Exception as e:
                    res = {"ok": False, "error": "error", "detail": str(e)}
                out = base64.b64encode(json.dumps(res).encode("ascii")).decode("ascii")
                self._sync_done.emit(cmd, out)
            threading.Thread(target=work, daemon=True).start()
            return
        if WIN:                         # Windows: kein /bin/sh - die bekannten Befehle direkt in Python ausführen
            try:
                out, code = win_command(cmd)
            except Exception as e:
                out, code = "ERR %s" % e, 1
            QTimer.singleShot(0, lambda: self.finished.emit(cmd, out, code))
            return
        if "paste_image.sh" in cmd and "# FSN-IMG" in cmd:       # Bild aus der Zwischenablage: erst direkt über Qt (ohne wl-clipboard/xclip)
            try:
                toks = shlex.split(re.sub(r"\s*# FSN-IMG \d+\s*$", "", cmd), posix=True)
                out, code = win_paste_image(toks[2], toks[3])
            except Exception:
                out, code = "NOIMG", 0
            if out.startswith("OK "):
                QTimer.singleShot(0, lambda: self.finished.emit(cmd, out + "\n", 0))
                return
        p = QProcess(self)
        if MAC:                         # macOS: Ersatz-Programme (z. B. base64 ohne -w) vor den System-Programmen
            env = QProcessEnvironment.systemEnvironment()
            env.insert("PATH", str(HERE / "macos" / "bin") + ":" + env.value("PATH", "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"))
            p.setProcessEnvironment(env)
        p.setProgram("/bin/sh")
        p.setArguments(["-c", cmd])
        self._procs.add(p)

        def done(code, status, p=p, cmd=cmd):
            out = bytes(p.readAllStandardOutput()).decode("utf-8", "replace")
            self._procs.discard(p)
            p.deleteLater()
            self.finished.emit(cmd, out, int(code))

        p.finished.connect(done)
        p.start()


def main():
    DATA.mkdir(parents=True, exist_ok=True)
    if WIN:
        # Der native Windows-Stil zeichnet Schaltflächen/Auswahlfelder selbst (hell, ignoriert die Palette) - im Dark Mode weiße Schrift auf weiß.
        # "Basic" richtet sich nach der Palette und sieht auf allen Systemen gleich aus.
        from PySide6.QtQuickControls2 import QQuickStyle
        QQuickStyle.setStyle("Basic")
    # Vor QApplication setzen: Sonst kann Qt unter Debian/Portal zuerst eine andere Application-ID registrieren.
    QApplication.setApplicationName("freenotes-qt")
    QApplication.setDesktopFileName("org.chesi.freenotes-qt")
    app = QApplication(sys.argv)
    app.setApplicationDisplayName("Free Sticky Notes")
    app.setQuitOnLastWindowClosed(False)

    lock = QLockFile(str(DATA / "app.lock"))
    lock.setStaleLockTime(0)
    if not lock.tryLock(100):
        print("Free Sticky Notes läuft bereits.")
        return 0

    icon_path = find("icons/org.chesi.freenotes.svg", "org.chesi.freenotes.svg")
    icon = QIcon(str(icon_path)) if icon_path else QIcon()
    app.setWindowIcon(icon)

    cat = load_catalog()
    defaults = load_defaults()
    conf_file = DATA / "config.json"
    values = dict(defaults)
    if conf_file.exists():
        try:
            for k, v in json.loads(conf_file.read_text("utf-8")).items():
                if k in defaults and k not in NOQUIT_KEYS:
                    values[k] = type(defaults[k])(v)
        except Exception as e:
            print("config.json nicht lesbar:", e)

    cfg = QQmlPropertyMap()
    for k, v in values.items():
        cfg.insert(k, v)

    save_timer = QTimer()
    save_timer.setSingleShot(True)
    save_timer.setInterval(500)

    def save_conf():
        data = {k: cfg.value(k) for k in defaults if k not in NOQUIT_KEYS}
        tmp = conf_file.with_suffix(".tmp")
        tmp.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
        tmp.replace(conf_file)
        try:
            os.chmod(conf_file, 0o600)
        except OSError:
            pass

    save_timer.timeout.connect(save_conf)
    cfg.valueChanged.connect(lambda k, v: save_timer.start() if k not in NOQUIT_KEYS else None)

    backend = Backend()
    backend.setup_natural_scroll()   # Geraetezustand "Natuerliches Scrollen" fuer die Scrollrichtung des internen Players
    dirs = [] if WIN else [str(Path.home() / ".local/share/icons"), str(Path.home() / ".icons")] + \
           [d + "/icons" for d in os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":") if d]
    QIcon.setThemeSearchPaths(list(dict.fromkeys(QIcon.themeSearchPaths() + [d for d in dirs if os.path.isdir(d)])))
    if not QIcon.themeName() or QIcon.themeName() == "hicolor":
        th = os.environ.get("FSN_ICON_THEME") or detect_icon_theme()
        if th:
            QIcon.setThemeName(th)
    engine = QQmlApplicationEngine()
    engine.addImageProvider("icon", IconProvider())
    engine.addImportPath(str(HERE / "qml"))
    ctx = engine.rootContext()
    ctx.setContextProperty("cfg", cfg)
    ctx.setContextProperty("backend", backend)
    ctx.setContextProperty("catalogJson", json.dumps(cat, ensure_ascii=False))
    ctx.setContextProperty("appVersion", APP_VERSION)
    ctx.setContextProperty("iconUrl", QUrl.fromLocalFile(str(icon_path)) if icon_path else QUrl())
    lyrics_ctl = lyrics.LyricsController(cfg, lambda s: tr(cat, s), app)   # Liedtext-Funktion in Notizen (Notensymbol in der Titelleiste)
    ctx.setContextProperty("lyrics", lyrics_ctl)

    qml = HERE / "qml"
    engine.load(QUrl.fromLocalFile(str(qml / "Init.qml")))           # Übersetzungen zuerst laden
    engine.load(QUrl.fromLocalFile(str(qml / "Settings.qml")))
    engine.load(QUrl.fromLocalFile(str(qml / "main.qml")))
    roots = engine.rootObjects()
    if len(roots) < 3:
        print("QML konnte nicht geladen werden.", file=sys.stderr)
        return 1
    settings_win, main_root = roots[1], roots[2]

    def call(name):
        QMetaObject.invokeMethod(main_root, name, Qt.DirectConnection)

    # ---------- Symbol im Systemabschnitt ----------
    # Symbol im Systemabschnitt: wie beim Plasmoid das einfarbige Umriss-Symbol (Anwendungssymbol bleibt das bunte).
    # Farbe = Textfarbe des Themes (FSN_TRAY_COLOR=#rrggbb überschreibt, z. B. für dunkle Leisten bei hellem Theme).
    mode_file = DATA / "tray-color.txt"            # auto | white | black (Qt-eigene Einstellung, Menü im Tray-Symbol)
    try:
        tray_mode = [mode_file.read_text("utf-8").strip() or "auto"]
    except OSError:
        tray_mode = ["auto"]

    panel_dark = [None]                         # None = unbekannt, True/False = Leiste dunkel/hell
    panel_edge = [None]                         # gemerkter Rand der Leiste: (Bildschirmname, "top"/"bottom")

    def _lum(img, pts):
        vals = [0.299 * img.pixelColor(x, y).red() + 0.587 * img.pixelColor(x, y).green() + 0.114 * img.pixelColor(x, y).blue() for x, y in pts]
        return sum(vals) / len(vals)

    def detect_panel_dark():
        """Helligkeit der Leiste (nur X11, Bildschirminhalt lesen). Erst direkt hinter dem Tray-Symbol; liefert das Tray keine Position
        (Statusnotifier), dann an dem Bildschirmrand, an dem die Leiste Platz reserviert (Differenz Bildschirm/verfügbarer Bereich)."""
        try:
            scr = QApplication.primaryScreen()
            if scr is None or scr.name().startswith("wayland") or os.environ.get("XDG_SESSION_TYPE") == "wayland":
                return None
            g = tray.geometry()
            if not g.isEmpty():
                scr = QApplication.screenAt(g.center()) or scr
                img = scr.grabWindow(0, g.x(), g.y(), g.width(), g.height()).toImage()
                if not img.isNull() and img.width() >= 4:
                    return _lum(img, [(1, 1), (img.width() - 2, 1), (1, img.height() - 2), (img.width() - 2, img.height() - 2)]) < 128
            def measure(sc, edge):
                geo = sc.geometry()
                strip = (geo.x(), geo.y() + 3, geo.width(), 1) if edge == "top" else (geo.x(), geo.bottom() - 3, geo.width(), 1)
                img = sc.grabWindow(0, *strip).toImage()
                if img.isNull():
                    return None
                vals = sorted(v for v in (_lum(img, [(int(strip[2] * k / 24), 0)]) for k in range(1, 24)) if v >= 2)   # reines Schwarz = nicht lesbar
                if len(vals) < 6:
                    return None
                med = vals[len(vals) // 2]
                return sum(1 for v in vals if abs(v - med) <= 12) / len(vals), med
            # Die Leiste einmal finden und den Rand merken (mit mehreren Bildschirmen und wechselndem Hintergrundbild sonst springt die Wahl)
            if panel_edge[0]:
                sc = next((x for x in QApplication.screens() if x.name() == panel_edge[0][0]), None)
                m = measure(sc, panel_edge[0][1]) if sc else None
                if m and m[0] >= 0.5:
                    return m[1] < 128
                panel_edge[0] = None
            best = None
            for sc in QApplication.screens():
                geo, av = sc.geometry(), sc.availableGeometry()
                edges = ["top", "bottom"]
                if av.top() > geo.top():                 # Leiste reserviert Platz: Rand ist bekannt
                    edges = ["top"]
                elif av.bottom() < geo.bottom():
                    edges = ["bottom"]
                for e in edges:
                    m = measure(sc, e)
                    if m and m[0] >= 0.8 and (best is None or m[0] > best[0]):
                        best = (m[0], m[1], sc.name(), e)
            if best is None:
                return None
            panel_edge[0] = (best[2], best[3])
            return best[1] < 128
        except Exception:
            return None

    def make_tray_icon():
        from PySide6.QtGui import QColor
        col = QColor(os.environ.get("FSN_TRAY_COLOR") or {"white": "#ffffff", "black": "#000000"}.get(tray_mode[0], ""))
        if not col.isValid():
            dark = panel_dark[0]                # automatisch: Helligkeit der Leiste hinter dem Symbol (X11), sonst Textfarbe des Themes
            col = QColor("#ffffff" if dark else "#000000") if dark is not None else app.palette().color(app.palette().ColorRole.WindowText)
        c = col.name()
        svg = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><g fill="none" stroke="%s" stroke-width="9" stroke-linejoin="round" '
               'stroke-linecap="round"><path d="M14 8H86V92H38L14 68Z"/>'
               '<path d="M14 68L38 92V76Q38 68 30 68Z" fill="%s" fill-opacity="0.35"/>'
               '<path d="M28 28H72M28 42H72M28 56H52"/></g></svg>') % (c, c)
        # echte SVG-Datei als Symbol (vom Tray in jeder Größe selbst gerendert, kein vorgerechnetes Pixelbild)
        path = DATA / ("tray-icon-%s.svg" % c.lstrip("#"))
        DATA.mkdir(parents=True, exist_ok=True)
        text = svg.replace("<svg ", '<svg width="64" height="64" ', 1)
        try:
            if not path.exists() or path.read_text("utf-8") != text:      # Dateien bleiben liegen (nie löschen): der Tray liest sie womöglich verzögert
                path.write_text(text, "utf-8")
        except OSError:
            pass
        return QIcon(str(path))
    try:
        tray_icon = make_tray_icon()
    except Exception as e:                      # QtSvg fehlt o. ä.: buntes Anwendungssymbol
        print("Tray-Symbol:", e)
        tray_icon = icon
    tray = QSystemTrayIcon(tray_icon, app)
    tray.setToolTip("%s %s" % (tr(cat, "Free Sticky Notes"), APP_VERSION))
    menu = QMenu()
    upd_action = menu.addAction(tr(cat, "Check for updates …"))
    menu.addSeparator()
    menu.addAction(tr(cat, "New note")).triggered.connect(lambda: call("trayNew"))
    sync_action = menu.addAction(tr(cat, "Sync now"))
    sync_action.triggered.connect(lambda: call("traySync"))
    def update_sync_entry(*_):
        # Sichtbarkeit schon vorher setzen, nicht erst beim Öffnen: Qt misst die Größe des Tray-Menüs vor "aboutToShow";
        # ein dann eingeblendeter Eintrag führte dazu, dass das Menü zu klein war und scrollen musste
        sync_action.setVisible((bool(cfg.value("syncEnabled")) or bool(cfg.value("syncListsEnabled"))) and bool(cfg.value("syncUrl")) and bool(cfg.value("syncUser")))
    update_sync_entry()
    cfg.valueChanged.connect(lambda key, _v: update_sync_entry() if str(key).startswith("sync") else None)
    menu.addAction(tr(cat, "Show or hide notes")).triggered.connect(lambda: call("trayToggle"))
    menu.addAction(tr(cat, "Reset note positions")).triggered.connect(lambda: call("trayReset"))
    menu.addSeparator()
    from PySide6.QtGui import QActionGroup
    col_menu = menu.addMenu(tr(cat, "Tray icon colour"))
    col_group = QActionGroup(col_menu)
    def set_tray_mode(mode):
        tray_mode[0] = mode
        try:
            mode_file.write_text(mode, "utf-8")
        except OSError:
            pass
        try:
            if mode == "auto":
                panel_dark[0] = detect_panel_dark()
            tray.setIcon(make_tray_icon())
        except Exception as e:
            print("Tray-Symbol:", e)
    for mode, label in (("auto", "Automatic"), ("white", "White"), ("black", "Black")):
        act = col_menu.addAction(tr(cat, label))
        act.setCheckable(True)
        act.setChecked(tray_mode[0] == mode)
        col_group.addAction(act)
        act.triggered.connect(lambda _c=False, m=mode: set_tray_mode(m))
    def show_settings(*_):
        settings_win.setProperty("visible", True)
        if hasattr(settings_win, "raise_"):
            settings_win.raise_()
        if hasattr(settings_win, "requestActivate"):
            settings_win.requestActivate()
    main_root.settingsRequested.connect(show_settings)     # Klick auf die Sync-Wolke in der Titelleiste
    menu.addAction(tr(cat, "Settings")).triggered.connect(show_settings)
    menu.addSeparator()
    menu.addAction(tr(cat, "Quit")).triggered.connect(app.quit)
    tray.setContextMenu(menu)
    tray.activated.connect(lambda reason: call("trayToggle") if reason == QSystemTrayIcon.ActivationReason.Trigger else None)
    tray.show()
    pending_dark = [None]

    def refresh_tray_icon():
        if tray_mode[0] != "auto" or os.environ.get("FSN_TRAY_COLOR"):
            return
        d = detect_panel_dark()
        if d is None or d == panel_dark[0]:
            pending_dark[0] = None
        elif panel_dark[0] is None or pending_dark[0] == d:     # Wechsel erst nach zwei gleichen Messungen hintereinander
            panel_dark[0] = d
            pending_dark[0] = None
            tray.setIcon(make_tray_icon())
        else:
            pending_dark[0] = d
    from PySide6.QtCore import QTimer as _QT
    panel_timer = _QT(app)
    panel_timer.timeout.connect(refresh_tray_icon)
    panel_timer.start(30000)                    # Leistenfarbe gelegentlich neu prüfen (Themenwechsel)
    _QT.singleShot(1500, refresh_tray_icon)
    def show_about():
        settings_win.setProperty("visible", True)
        QMetaObject.invokeMethod(settings_win, "showAbout")
        if hasattr(settings_win, "raise_"):
            settings_win.raise_()
    backend.setup_auto_update(cfg, tray, cat, save_conf, upd_action, show_about)
    if "--notify-test" in sys.argv:                  # Testhilfe: zeigt sofort eine Test-Benachrichtigung (Ausgabe im Terminal)
        QTimer.singleShot(1500, lambda: backend.updateAvailable.emit("test"))

    # Testhilfe: --screenshot DATEI speichert nach 2 s ein Bild des ersten Notizfensters und beendet das Programm
    if "--screenshot" in sys.argv:
        out = sys.argv[sys.argv.index("--screenshot") + 1]
        def shot():
            from PySide6.QtGui import QGuiApplication
            wins = [w for w in QGuiApplication.allWindows() if w.property("noteId")]
            print("Notizfenster:", len(wins))
            print("Tray-Eintrag:", upd_action.text())
            if os.environ.get("FSN_TEST_TRAYCLICK"):                 # Testhilfe: Klick auf den Tray-Eintrag, danach erneut ausgeben
                upd_action.trigger()
                QTimer.singleShot(1500, lambda: print("Tray-Eintrag nach Klick:", upd_action.text()))
            if wins:
                wins[0].screen().grabWindow(wins[0].winId()).save(out)
            settings_win.setProperty("visible", True)
            if "--about" in sys.argv:
                QMetaObject.invokeMethod(settings_win, "showAbout")
            if "--sync" in sys.argv:
                QMetaObject.invokeMethod(settings_win, "showSync")
            def shot2():
                settings_win.screen().grabWindow(settings_win.winId()).save(out.replace(".png", "_settings.png"))
                app.quit()
            QTimer.singleShot(6000 if os.environ.get("FSN_TEST_TRAYCLICK") else 800, shot2)
        QTimer.singleShot(2500, shot)

    app.aboutToQuit.connect(lambda: (save_conf(), lock.unlock()))
    # SIGTERM/SIGINT (z. B. vom Installer bei einem Update) wie "Beenden" behandeln, damit alles gespeichert wird
    signal.signal(signal.SIGTERM, lambda *a: app.quit())
    signal.signal(signal.SIGINT, lambda *a: app.quit())
    sig_timer = QTimer()
    sig_timer.setInterval(200)
    sig_timer.timeout.connect(lambda: None)         # lässt den Python-Interpreter regelmäßig Signale verarbeiten
    sig_timer.start()
    if QGuiApplication.platformName() == "xcb":      # X11 (Plank, Xfce-Taskleiste, ...): Notizfenster nicht in Dock/Taskleiste zeigen
        skip_timer = QTimer()
        skip_timer.setInterval(1000)
        skip_timer.timeout.connect(hide_tool_windows_from_taskbar)
        skip_timer.start()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
