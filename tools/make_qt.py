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
    # ---- Liedtext-Funktion (nur Qt-App): Notensymbol in der Titelleiste ----
    anchor = "    property bool confirmDelete: false\n"
    assert anchor in s
    s = s.replace(anchor, anchor + '''    // ---- Liedtext-Funktion (nur Qt-App) ----
    property bool lyricsGuard: false
    readonly property bool lyricsActive: controller.lyricsNoteId === noteId
    onNoteColorChanged: if (lyricsActive) controller.lyricsSetColor(noteId, noteColor)   // Markierung folgt der Notizfarbe
    function toggleLyrics() {
        if (lyricsActive) { controller.lyricsToggle(noteId); return; }
        if (editor.getText(0, editor.length).trim() !== "") {
            showToast(i18n("Lyrics only start in an empty note"));
            return;
        }
        controller.lyricsToggle(noteId);
    }
    function applyLyrics(html, plain, lineOffset) {
        lyricsGuard = true;
        editor.text = html;
        lyricsGuard = false;
        titleLine = MD.titleLine(plain);   // Binding ist nach dem ersten syncNote gebrochen, daher explizit setzen
        if (lineOffset >= 0) {
            editor.cursorPosition = Math.min(lineOffset, editor.length);
            var y = editor.cursorRectangle.y;
            if (y - scroll.contentY > scroll.height / 3)
                scroll.contentY = Math.max(0, y - scroll.height / 3);
        }
    }
    function clearLyrics() {
        lyricsGuard = true;
        editor.text = "";
        lyricsGuard = false;
        titleLine = "";
    }
''', 1)
    anchor = """            Row {
                id: buttons
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 2
"""
    assert anchor in s
    s = s.replace(anchor, anchor + '''
                // Liedtext-Funktion (nur Qt-App): Notensymbol startet/stoppt die Liedtext-Anzeige in dieser Notiz
                Rectangle {
                    width: 20; height: 20; radius: 3
                    color: lrBtnArea.containsMouse ? Qt.darker(dlg.paperColor, 1.2) : "transparent"   // kein aktiver Hintergrund, nur Hover
                    Item {
                        anchors.centerIn: parent
                        width: 12; height: 12
                        Rectangle { x: 0.5; y: 7; width: 6; height: 4.5; radius: 2.2; color: dlg.textColor; rotation: -20 }
                        Rectangle { x: 5.6; y: 0.5; width: 1.4; height: 9; color: dlg.textColor }
                        Rectangle { x: 5.6; y: 0.5; width: 4.5; height: 1.4; color: dlg.textColor }
                        Rectangle { x: 8.7; y: 1.2; width: 1.4; height: 3.2; color: dlg.textColor }
                        // inaktiv: Symbol durchgestrichen, bei aktiver Liedtext-Anzeige normal
                        // Diagonale von oben links nach unten rechts: die Note selbst liest sich von
                        // unten links nach oben rechts, ein gegenlaeufiger Strich wuerde mit ihr verschmelzen
                        Rectangle {
                            objectName: "lrStrike"
                            x: -1; y: 5.35; width: 14; height: 1.3; radius: 0.65
                            color: dlg.textColor; rotation: 45
                            visible: !dlg.lyricsActive
                        }
                    }
                    MouseArea {
                        id: lrBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dlg.toggleLyrics()
                    }
                    QQC2.ToolTip.visible: lrBtnArea.containsMouse
                    QQC2.ToolTip.delay: 500
                    QQC2.ToolTip.text: dlg.lyricsActive ? i18n("Stop lyrics") : i18n("Show lyrics in this note (note must be empty)")
                }
''', 1)
    anchor = "                selectByMouse: true\n                persistentSelection: true\n"
    assert anchor in s
    s = s.replace(anchor, anchor + "                readOnly: dlg.lyricsActive   // Qt: während der Liedtext-Anzeige schreibgeschützt\n", 1)
    anchor = """                onTextChanged: {
                    if (!ready)
                        return;"""
    assert anchor in s
    s = s.replace(anchor, """                onTextChanged: {
                    if (dlg.lyricsGuard || !ready)   // Qt: programmatische Liedtext-Updates nicht zurückmelden
                        return;""", 1)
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
    # Liedtext-Funktion: der notiz-interne Player spricht kein MPRIS, deshalb meldet er seinen
    # Zustand (und während des Spielens alle 500 ms die Position) direkt an den Lyrics-Controller.
    anchor = "    property var hub: null                    // Controller (main.qml): nur ein Player spielt gleichzeitig\n"
    assert anchor in s
    s = s.replace(anchor, anchor + '''    property bool internalActive: false   // dieser Player hat den Lyrics-Controller zuletzt beliefert
    // Zustand an den Lyrics-Controller melden (JSON); Pause/Stop fremder Player verwirft er dort anhand der URL
    function pushInternal() {
        if (typeof lyrics === "undefined" || !lyrics) return;
        var st = player.playbackState;
        var state = st === MediaPlayer.PlayingState ? "playing"
                    : st === MediaPlayer.PausedState ? "paused" : "stopped";
        if (state === "stopped") {
            if (internalActive) {
                internalActive = false;
                lyrics.internalPlayer(JSON.stringify({ url: String(p.source), pos: 0, state: "stopped" }));
            }
            return;
        }
        internalActive = true;
        var artist = "", album = "";
        try { artist = player.metaData.stringValue(MediaMetaData.Artist); } catch (e) {}
        try { album = player.metaData.stringValue(MediaMetaData.Album); } catch (e) {}
        lyrics.internalPlayer(JSON.stringify({ url: String(p.source), pos: player.position, state: state,
            title: p.title, artist: artist, album: album, dur: player.duration }));
    }
    Timer {
        interval: 500; repeat: true
        running: p.playing
        onTriggered: p.pushInternal()
    }
    onPlayingChanged: pushInternal()
''', 1)
    # Beim Zerstoeren des Players (Notiz geschlossen) abmelden – in den vorhandenen Handler einfuegen
    anchor = "    Component.onDestruction: player.stop()\n"
    assert anchor in s
    s = s.replace(anchor, """    Component.onDestruction: {
        player.stop();
        if (internalActive && typeof lyrics !== "undefined" && lyrics)
            lyrics.internalPlayer(JSON.stringify({ url: String(p.source), pos: 0, state: "stopped" }));
    }
""", 1)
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
    # ---- Liedtext-Funktion (nur Qt-App): genau eine Notiz zeigt die Liedtexte des laufenden Players ----
    anchor = "    property bool syncAgain: false           // Änderung kam, während ein Abgleich lief: danach gleich noch einmal\n"
    assert anchor in s
    s = s.replace(anchor, anchor + '''    property string lyricsNoteId: ""
    property var lyricsPrevSync: ({})
    onLyricsNoteIdChanged: cfg["lyricsNote"] = lyricsNoteId   // aktiven Zustand über Neustarts hinweg merken
    function lyricsRestore() {
        // Gemerkte Liedtext-Notiz nach einem Neustart wieder aktivieren (ihr Inhalt wurde leer gespeichert).
        // Aufruf erfolgt aus importNotes() – die Qt-App holt die Notizen asynchron aus notes.json,
        // deshalb darf hier nichts verworfen werden, solange das Modell noch leer ist.
        if (lyricsNoteId !== "") return;                   // Funktion läuft bereits
        var id = String(cfg["lyricsNote"] || "");
        if (id === "") return;
        if (notesModel.count === 0) return;                 // Notizen noch nicht geladen: Eintrag stehen lassen
        var i = indexOfId(id);
        if (i < 0 || String(notesModel.get(i).text || "") !== "") { cfg["lyricsNote"] = ""; return; }
        lyricsPrevSync[id] = notesModel.get(i).sync === true;   // ursprüngliche Sync-Wahl steht in notes.json (sy)
        lyricsNoteId = id;
        updateNote(i, { sync: false });
        lyrics.setColor(id, String(notesModel.get(i).noteColor));
        lyrics.start(id);
    }
    function lyricsSetColor(noteId, color) {
        if (noteId === lyricsNoteId) lyrics.setColor(noteId, String(color));
    }
    function lyricsToggle(noteId) {
        if (lyricsNoteId === noteId) { lyrics.toggle(noteId); return; }   // Stop -> cleared-Signal räumt auf
        var i = indexOfId(noteId);
        if (i < 0) return;
        lyricsPrevSync[noteId] = notesModel.get(i).sync === true;
        lyrics.setColor(noteId, String(notesModel.get(i).noteColor));   // Markierung in Komplementärfarbe der Notiz
        lyricsNoteId = noteId;
        updateNote(i, { sync: false });                                   // aktive Liedtext-Notiz niemals synchronisieren
        lyrics.toggle(noteId);
    }
    function applyLyricsUpdate(noteId, html, plain, lineOffset) {
        if (noteId !== lyricsNoteId) return;
        var i = indexOfId(noteId);
        if (i < 0) { lyrics.toggle(noteId); return; }                     // Notiz gelöscht -> Funktion stoppen
        updateNote(i, { text: plain, html: html });
        var w = notesInst.objectAt(i);
        if (w) w.applyLyrics(html, plain, lineOffset);
    }
    function applyLyricsCleared(noteId) {
        var i = indexOfId(noteId);
        if (noteId === lyricsNoteId) lyricsNoteId = "";
        if (i < 0) return;
        updateNote(i, { text: "", html: "", sync: lyricsPrevSync[noteId] === true });
        delete lyricsPrevSync[noteId];
        var w = notesInst.objectAt(i);
        if (w) w.clearLyrics();
    }
    Connections {
        target: lyrics
        function onUpdated(noteId, html, plain, lineOffset) { root.applyLyricsUpdate(noteId, html, plain, lineOffset) }
        function onCleared(noteId) { root.applyLyricsCleared(noteId) }
    }
''', 1)
    # Liedtext-Notizen beim Speichern leer schreiben (flüchtiger Inhalt überlebt keinen Neustart)
    anchor = "                id: o.noteId, text: o.text, html: o.html, color: o.noteColor,\n"
    assert anchor in s
    s = s.replace(anchor, "                id: o.noteId, text: o.noteId === root.lyricsNoteId ? \"\" : o.text, html: o.noteId === root.lyricsNoteId ? \"\" : o.html, color: o.noteColor,\n", 1)
    # Ursprüngliche Sync-Wahl der Liedtext-Notiz in sy mitschreiben, damit lyricsRestore sie nach einem
    # Neustart aus dem Modell zurücklesen kann (der Sync-Payload baut separat aus dem Modell auf).
    anchor = "sy: o.sync === true, sn: o.notesFlag !== false"
    assert anchor in s
    s = s.replace(anchor, "sy: o.noteId === root.lyricsNoteId ? (root.lyricsPrevSync[o.noteId] === true) : (o.sync === true), sn: o.notesFlag !== false", 1)
    # Gemerkte Liedtext-Notiz erst reaktivieren, wenn die Notizen tatsaechlich geladen sind: Die Qt-App
    # holt notes.json asynchron (restoreBackup -> applyRestore -> importNotes), ein Aufruf zum
    # Component.onCompleted-Zeitpunkt laeufe ins leere Modell und wuerde den Eintrag verwerfen.
    anchor = """                notesFlag: o.sn !== false                                                        // Abgleich mit der Notes-App pro Notiz (Standard: an)
            });
        }
    }
"""
    assert anchor in s
    s = s.replace(anchor, """                notesFlag: o.sn !== false                                                        // Abgleich mit der Notes-App pro Notiz (Standard: an)
            });
        }
        lyricsRestore();   // Qt: gemerkte Liedtext-Notiz nach dem Laden der Notizen reaktivieren
    }
""", 1)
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
