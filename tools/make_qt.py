#!/usr/bin/env python3
"""Erzeugt die QML-Dateien der eigenständigen Qt-Version (qt/qml) aus dem Plasmoid-Code.

Quelle ist immer plasmoid/contents/ui. NoteDialog.qml, AudioPlayer.qml und md.js werden
automatisch umgesetzt; main.qml wird aus dem Plasmoid-main.qml abgeleitet.
Aufruf:  python3 tools/make_qt.py
"""
import re, shutil, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "plasmoid/contents/ui"
OUT = ROOT / "qt/qml"
DATA_OLD, DATA_NEW = ".local/share/freenotes", ".local/share/freenotes-qt"


def find_block(s, start_idx):
    """Ende des mit { oder [ beginnenden Blocks ab dem ersten Klammerzeichen nach start_idx (Strings werden beachtet)."""
    i = start_idx
    while s[i] not in "{[":
        i += 1
    depth, q = 0, None
    while i < len(s):
        c = s[i]
        if q:
            if c == "\\":
                i += 1
            elif c == q:
                q = None
        elif c in "\"'":
            q = c
        elif c in "{[":
            depth += 1
        elif c in "}]":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    raise ValueError("Klammern unausgewogen")


def cut(s, marker, keep_trailing_newline=True):
    a = s.index(marker)
    b = find_block(s, a)
    # Zeilenanfang einbeziehen
    a = s.rfind("\n", 0, a) + 1
    if b < len(s) and s[b] == "\n":
        b += 1
    return s[:a] + s[b:]


def replace_function(s, name, new_body):
    m = re.search(r"\n(    function %s\([^)]*\) )\{" % re.escape(name), s)
    if not m:
        raise ValueError("Funktion fehlt: " + name)
    start = m.start() + 1
    end = s.index("\n    }\n", m.end()) + len("\n    }")
    return s[:start] + "    " + m.group(1).strip() + " {\n" + new_body.rstrip("\n") + "\n    }" + s[end:]


def i18n_to_T(s):
    s = re.sub(r"(?<![\w.])i18np\(", "T.i18np(", s)
    s = re.sub(r"(?<![\w.])i18n\(", "T.i18n(", s)
    return s


def common(s):
    s = i18n_to_T(s)
    s = s.replace(DATA_OLD, DATA_NEW)
    return s


def make_notedialog():
    s = (SRC / "NoteDialog.qml").read_text()
    s = s.replace("import org.kde.plasma.core as PlasmaCore\nimport org.kde.plasma.plasma5support as P5Support\n",
                  "import QtQuick.Window\n")
    s = s.replace('import "md.js" as MD', 'import "md.js" as MD\nimport "tr.js" as T')
    s = s.replace("PlasmaCore.Dialog {", "Window {", 1)
    s = re.sub(r"\n    location: PlasmaCore\.Types\.Floating\n    type: PlasmaCore\.Dialog\.Normal\n    backgroundHints: PlasmaCore\.Types\.NoBackground\n    hideOnWindowDeactivate: false\n",
               '''
    // ---- eigenständige Qt-Version: Fenster statt Plasma-Dialog ----
    color: "transparent"
    width: wrap.implicitWidth
    height: wrap.implicitHeight
    // Notizfenster ohne Rahmen und ohne Taskleisteneintrag; gepinnt = hinter anderen Fenstern, Vordergrund = immer oben
    flags: Qt.FramelessWindowHint | (Qt.platform.os === "osx" ? Qt.Window : Qt.Tool)     // macOS: Tool-Fenster verschwinden beim Wechsel in ein anderes Programm
           | (pinned ? Qt.WindowStaysOnBottomHint : 0) | (alwaysTop ? Qt.WindowStaysOnTopHint : 0)
    onXChanged: if (visible) controller.readPositionsSoon()
    onYChanged: if (visible) controller.readPositionsSoon()
''', s, count=1)
    s = s.replace("    mainItem: Item {", "    Item {", 1)
    s = s.replace("P5Support.DataSource {", "ExecSource {")
    # Windows: file:///C:/... -> C:/... (statt /C:/...); unter Linux/macOS unverändert
    for a, b in (('decodeURIComponent(homeUrl.replace(/^file:\\/\\//, ""))', 'urlToPath(homeUrl)'),
                 ('return decodeURIComponent(url.replace(/^file:\\/\\//, ""));', 'return urlToPath(url);'),
                 ('var path = decodeURIComponent(u.substring(7));', 'var path = urlToPath(u);')):
        assert a in s, a
        s = s.replace(a, b, 1)
    marker = "    function shq(str) {"
    assert marker in s
    s = s.replace(marker, '    function urlToPath(u) {\n        var p = decodeURIComponent(String(u).replace(/^file:\\/\\//, ""));\n        return /^\\/[A-Za-z]:[\\/\\\\]/.test(p) ? p.substring(1) : p;\n    }\n' + marker, 1)
    s = common(s)
    code = "\n".join(l for l in s.splitlines() if not l.strip().startswith("//"))
    assert "PlasmaCore" not in code and "P5Support" not in code and "Kirigami" not in code
    s = s.replace("Plasma positioniert Dialoge selbst (auch unter Wayland), daher können",
                  "Eigenständige Qt-Version (aus dem Plasmoid-Code generiert, tools/make_qt.py) - daher können")
    (OUT / "NoteDialog.qml").write_text("// GENERIERT von tools/make_qt.py - nicht von Hand ändern (Quelle: plasmoid/contents/ui/NoteDialog.qml)\n" + s)


def make_audio():
    s = (SRC / "AudioPlayer.qml").read_text()
    s = common(s)
    s = s.replace("import QtQuick.Shapes\n", 'import QtQuick.Shapes\nimport "tr.js" as T\n', 1)
    (OUT / "AudioPlayer.qml").write_text("// GENERIERT von tools/make_qt.py - nicht von Hand ändern\n" + s)


def make_main():
    s = (SRC / "main.qml").read_text()
    s = re.sub(r"import org\.kde\.plasma\.plasmoid\nimport org\.kde\.plasma\.core as PlasmaCore\nimport org\.kde\.kirigami as Kirigami\nimport org\.kde\.plasma\.plasma5support as P5Support\n", "", s)
    s = s.replace('import "md.js" as MD', 'import "md.js" as MD\nimport "tr.js" as T')
    s = s.replace("PlasmoidItem {", "Item {\n    width: 0\n    height: 0", 1)
    s = re.sub(r"    function openSettings\(\) \{[^\n]*// FSN-OPENSETTINGS[^\n]*\n", "    signal settingsRequested()\n    function openSettings() { settingsRequested(); }\n", s, count=1)
    s = s.replace("Plasmoid.configuration", "cfg")
    s = s.replace("    UpdateNotifier { id: updater; appVersion: root.appVersion }   // nur Plasmoid (make_qt entfernt die Zeile)\n", "")
    for line in ('    Plasmoid.icon: "org.chesi.freenotes"\n',
                 "    Plasmoid.status: PlasmaCore.Types.ActiveStatus   // im Systemabschnitt immer sichtbar\n",
                 "    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground | PlasmaCore.Types.ConfigurableBackground\n",
                 "    preferredRepresentation: compactRepresentation\n"):
        assert line in s, line
        s = s.replace(line, "")
    s = re.sub(r"    toolTipMainText:[^\n]*\n    toolTipSubText:[^\n]*\n                    \+[^\n]*\n", "", s, count=1)
    s = s.replace("    onContextualActionsAboutToShow: updater.menuOpened()      // Rechtsklick auf das Plasmoid: Update-Stand erneuern (nur Plasmoid)\n\n", "")
    s = cut(s, "    Plasmoid.contextualActions: [")
    s = cut(s, "    fullRepresentation: Item {")
    s = cut(s, "    compactRepresentation: Item {")
    s = s.replace("P5Support.DataSource {", "ExecSource {")
    s = s.replace("readonly property bool hasIconProvider: false", "readonly property bool hasIconProvider: true")
    s = s.replace("Instantiator {\n        model: notesModel", "Instantiator {\n        id: notesInst\n        model: notesModel", 1)
    s = s.replace("readonly property bool asyncPositions: true", "readonly property bool asyncPositions: false")
    # Positionen: direkt aus den Fenstern lesen (kein KWin-Skript nötig)
    s = replace_function(s, "readPositions", '''        if (!loaded || notesModel.count === 0)
            return;
        var changed = false;
        for (var i = 0; i < notesModel.count; ++i) {
            var w = notesInst.objectAt(i);
            var o = notesModel.get(i);
            if (!w || !w.visible || o.pinned)
                continue;
            var x = Math.round(w.x), y = Math.round(w.y);
            if (o.nx !== x || o.ny !== y) {
                notesModel.setProperty(i, "nx", x);
                notesModel.setProperty(i, "ny", y);
                changed = true;
            }
        }
        if (changed)
            saveNow();''')
    s = replace_function(s, "pinNote", '''        readPositions();
        for (var i = 0; i < notesModel.count; ++i)
            if (notesModel.get(i).noteId === id) {
                notesModel.setProperty(i, "pinned", true);
                notesModel.countPinned();
                saveTimer.restart();
            }''')
    # Passwort beim Abgleich: Im Plasmoid steht es nicht im Payload (Shell-Kommandos sind in der
    # Prozessliste lesbar), dort liest nc_sync.py es über syncInstanceTag aus appletsrc. In der
    # Qt-Version läuft der Abgleich im eigenen Prozess (app.py), hier darf es direkt aus der Konfiguration
    # kommen. payloadCfg wird deshalb komplett ersetzt.
    s = replace_function(s, "payloadCfg", '''        // Qt: Abgleich läuft im eigenen Prozess, das Passwort kann direkt aus der Konfiguration kommen.
        return { url: cfg.syncUrl, user: cfg.syncUser, password: cfg.syncPassword,
                 folder: cfg.syncFolder, notesApp: cfg.syncNotesApp, notesFolder: cfg.syncNotesFolder };''')
    # Aufrufe aus dem Tray-Menü (Python)
    s = s.replace("    Component.onCompleted: loadNotes()", """    function trayNew() { addNote(); }
    function trayToggle() { toggleAll(); }
    function trayReset() { resetPositions(); }
    function traySync() { syncNow(true); }

    Component.onCompleted: loadNotes()""", 1)
    s = common(s)
    assert "Plasmoid" not in s and "PlasmaCore" not in s and "Kirigami" not in s, [l for l in s.splitlines() if "Plasmoid" in l or "PlasmaCore" in l or "Kirigami" in l]
    s = re.sub(r'    readonly property string appVersion: "[^"]*"\n', "", s)   # kommt aus dem Python-Startprogramm
    s = s.replace("für KDE Plasma 6 (Wayland/X11)", "- eigenständige Qt-Version")
    (OUT / "main.qml").write_text("// GENERIERT von tools/make_qt.py - nicht von Hand ändern (Quelle: plasmoid/contents/ui/main.qml)\n" + s)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    make_notedialog()
    make_audio()
    make_main()
    shutil.copy(SRC / "md.js", OUT / "md.js")
    shutil.copy(SRC / "ColorPicker.qml", OUT / "ColorPicker.qml")      # reines QtQuick, unverändert
    shutil.copy(ROOT / "plasmoid/contents/config/main.xml", OUT / "config.xml")
    shutil.copy(ROOT / "plasmoid/contents/scripts/paste_image.sh", ROOT / "qt/scripts/paste_image.sh")
    shutil.copy(ROOT / "plasmoid/contents/scripts/nc_sync.py", ROOT / "qt/scripts/nc_sync.py")      # Nextcloud-Abgleich (gemeinsamer Code)
    print("qt/qml erzeugt")


if __name__ == "__main__":
    main()
