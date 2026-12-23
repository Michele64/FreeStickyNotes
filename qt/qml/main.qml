// GENERIERT von tools/make_qt.py - nicht von Hand ändern (Quelle: plasmoid/contents/ui/main.qml)
/*
 * Free Sticky Notes - frei verschiebbare Haftnotizen - eigenständige Qt-Version
 * Version 1.42.3
 */
import QtQuick
import QtQuick.Shapes
import QtQuick.Layouts
import QtQml.Models
import "md.js" as MD
import "tr.js" as T

Item {
    width: 0
    height: 0
    id: root

    readonly property var noteColors: ["#FFF59D", "#C5E1A5", "#81D4FA", "#F8BBD0", "#FFCC80", "#CE93D8", "#E0E0E0", "#FFFFFF"]
    property var currentPlayer: null          // gerade spielender Audio-Player (nur einer gleichzeitig)
    readonly property bool showCorner: cfg.showCorner
    readonly property real colorIntensity: cfg.colorIntensity / 100
    readonly property bool notesAppOn: cfg.syncEnabled && cfg.syncNotesApp
    readonly property real paperTransparency: cfg.paperTransparency / 100
    // Modifikatortaste für "immer im Vordergrund" (Klick auf die Nadel): 0 Strg, 1 Alt, 2 Umschalt, 3 Meta
    readonly property int topModifier: [Qt.ControlModifier, Qt.AltModifier, Qt.ShiftModifier, Qt.MetaModifier][Math.max(0, Math.min(3, cfg.topModifier))]
    readonly property string topModifierName: [T.i18n("Ctrl"), T.i18n("Alt"), T.i18n("Shift"), T.i18n("Meta")][Math.max(0, Math.min(3, cfg.topModifier))]
    // Dateisymbole: 0 = Textsymbole, 1 = Systemsymbole (image://icon/...)
    readonly property int fileIcons: cfg.fileIcons
    // Symboldateien des Themes (Name -> file://-URL), per resolve_icons.sh gesucht; in der Qt-Version liefert stattdessen image://icon/
    readonly property bool hasIconProvider: true
    property var iconPaths: ({})
    readonly property var iconNames: ["video-x-generic", "application-pdf", "x-office-document", "x-office-spreadsheet", "x-office-presentation", "package-x-generic", "application-epub+zip", "text-x-script", "application-x-executable", "application-x-cd-image", "font-x-generic", "applications-graphics", "application-octet-stream"]
    function resolveIcons() {
        if (hasIconProvider)
            return;
        var url = Qt.resolvedUrl("../scripts/resolve_icons.sh").toString();
        var path = decodeURIComponent(url.replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("sh '" + path.replace(/'/g, "'\\''") + "' '" + iconNames.join(" ") + "' # FSN-ICONS " + execCounter);
    }
    function applyIcons(out) {
        var m = {};
        out.split("\n").forEach(function (ln) {
            var i = ln.indexOf("=");
            if (i > 0)
                m[ln.substring(0, i)] = "file://" + encodeURI(ln.substring(i + 1).trim());
        });
        iconPaths = m;
    }
    readonly property bool showShadow: cfg.showShadow
    readonly property color textColor: /^#[0-9a-fA-F]{6}$/.test(cfg.textColor) ? cfg.textColor : "#070304"
    property bool notesVisible: true
    property int pinnedCount: 0
    property bool loaded: false
    property int resetCounter: 0
    property bool posFailed: false
    property int execCounter: 0
    property bool naturalScroll: backend.naturalScroll   // Geraetezustand vom Python-Backend
    property bool allowEmptyBackup: false


    ListModel {
        id: notesModel
        function countPinned() {
            var c = 0;
            for (var i = 0; i < count; ++i)
                if (get(i).pinned || get(i).alwaysTop)
                    ++c;
            root.pinnedCount = c;
        }
        onCountChanged: countPinned()
    }

    Timer {
        id: saveTimer
        interval: 600
        onTriggered: root.saveNow()
    }

    // Positionen regelmäßig sichern (Wayland meldet Fensterpositionen nicht von selbst)
    Timer {
        interval: 30000
        repeat: true
        running: root.loaded && root.notesVisible && notesModel.count > 0
        onTriggered: root.readPositions()
    }
    // gepinnte Notizen regelmäßig an ihre Position zurücksetzen lassen
    Timer {
        interval: 5000
        repeat: true
        running: root.loaded && root.notesVisible && root.pinnedCount > 0
        onTriggered: root.readPositions()
    }
    Timer {
        id: positionSoon
        interval: 1200
        onTriggered: root.readPositions()
    }

    ExecSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            var out = String(data["stdout"] || "").trim();
            if (source.indexOf("FSN-ICONS") !== -1)
                root.applyIcons(out);
            else if (source.indexOf("FSN-SYNC-PROBE") !== -1)
                root.applyProbe(out);
            else if (source.indexOf("FSN-SYNC") !== -1)
                root.applySync(out);
            else if (source.indexOf("FSN-RESTORESET") !== -1)
                root.applySettings(out);
            else if (source.indexOf("FSN-RESTORE") !== -1)
                root.applyRestore(out);
            else if (source.indexOf("read_positions.sh") !== -1)
                root.applyPositions(out);
            // Schreibbefehle (FSN-WRITE) liefern keine Ausgabe
        }
    }


    // ---------- Abgleich mit Nextcloud (WebDAV) ----------
    // Das eigentliche Abgleichen erledigt scripts/nc_sync.py (läuft als Skript bzw. direkt im Programm der Qt-App).
    // Es wird nur der Inhalt abgeglichen (Text, Formatierung, Farbe, Schriftgröße, Bilder); Position, Größe und Pin bleiben pro Rechner.
    readonly property bool syncOn: cfg.syncEnabled && cfg.syncUrl !== "" && cfg.syncUser !== ""
    readonly property int syncReq: cfg.syncRequest
    property bool syncBusy: false
    // Zustand für die Anzeige in der Titelleiste der Notizen: busy | ok | error
    readonly property string syncState: syncBusy ? "busy"
        : (["", "ok"].indexOf(String(cfg.syncStatus).split("|")[0]) >= 0 ? "ok" : "error")
    property bool applyingSync: false
    property var syncSnap: ({})
    signal externalNote(string id, string html, string plain)

    onSyncReqChanged: if (syncReq > 0) syncNow(true)

    function setSyncStatus(code, detail) {
        cfg.syncStatus = code + "|" + (detail || "") + "|" + Math.floor(Date.now() / 1000);
    }

    // JSON mit \uXXXX statt Nicht-ASCII-Zeichen, dann Base64: unabhängig davon, wie Qt.btoa()/atob() Zeichen > 127 behandeln
    function asciiBase64(obj) {
        return Qt.btoa(JSON.stringify(obj).replace(/[\u0080-\uffff]/g, function (c) {
            return "\\u" + ("0000" + c.charCodeAt(0).toString(16)).slice(-4);
        }));
    }

    function payloadCfg() {
        // Qt: Abgleich läuft im eigenen Prozess, das Passwort kann direkt aus der Konfiguration kommen.
        return { url: cfg.syncUrl, user: cfg.syncUser, password: cfg.syncPassword,
                 folder: cfg.syncFolder, notesApp: cfg.syncNotesApp, notesFolder: cfg.syncNotesFolder };
    }

    function noteKey(o) {
        return o.text + "\u0001" + o.html + "\u0001" + o.noteColor + "\u0001" + o.fontSize;
    }

    function indexOfId(id) {
        for (var i = 0; i < notesModel.count; ++i)
            if (notesModel.get(i).noteId === id)
                return i;
        return -1;
    }

    property bool syncAgain: false           // Änderung kam, während ein Abgleich lief: danach gleich noch einmal
    property string lyricsNoteId: ""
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
    function lyricsInternalPlayer(payload) { lyrics.internalPlayer(payload); }   // interner Player -> Python-Controller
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
        // Nur ins Modell schreiben, OHNE updateNote: Liedtext ist flüchtig und darf kein Speichern/Sync
        // auslösen (sonst läuft bei aktiver Anzeige ständig ein Abgleich).
        notesModel.setProperty(i, "text", plain);
        notesModel.setProperty(i, "html", html);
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

    function syncNow(manual) {
        if (!loaded)
            return;
        if (syncBusy) {
            syncAgain = true;
            return;
        }
        if (!syncOn) {
            if (manual)
                setSyncStatus("config", "");
            return;
        }
        syncBusy = true;
        setSyncStatus("running", "");
        var arr = [], skip = [], snap = {};
        for (var i = 0; i < notesModel.count; ++i) {
            var o = notesModel.get(i);
            if (o.sync === true)
                arr.push({ id: o.noteId, text: o.text, html: o.html, color: o.noteColor, fs: o.fontSize, na: o.notesFlag !== false });
            else
                skip.push(o.noteId);                       // nicht zum Abgleich vorgesehen: bleibt unberührt
            snap[o.noteId] = noteKey(o);
        }
        syncSnap = snap;
        var payload = { cfg: payloadCfg(), notes: arr, skip: skip };
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/nc_sync.py")).replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("printf %s '" + asciiBase64(payload) + "' | python3 \"" + script
            + "\" --data-dir \"$HOME/.local/share/freenotes-qt\" # FSN-SYNC " + execCounter);
        syncWatchdog.restart();
    }

    // Schnellabfrage: fragt nur den Ordner-ETag auf dem Server ab; hat sich dort etwas geändert, folgt gleich ein Abgleich.
    // So erscheinen Änderungen vom anderen Rechner nach wenigen Sekunden, ohne ständig alles abzugleichen.
    property bool probeBusy: false
    function probeNow() {
        if (!loaded || !syncOn || syncBusy || probeBusy)
            return;
        probeBusy = true;
        probeWatchdog.restart();
        var payload = { probe: true, cfg: payloadCfg() };
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/nc_sync.py")).replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("printf %s '" + asciiBase64(payload) + "' | python3 \"" + script
            + "\" --data-dir \"$HOME/.local/share/freenotes-qt\" # FSN-SYNC-PROBE " + execCounter);
    }

    function applyProbe(out) {
        probeWatchdog.stop();
        probeBusy = false;
        var res = null;
        try { res = JSON.parse(Qt.atob(out)); } catch (e) { res = null; }
        if (res && res.ok && res.changed && !syncBusy)
            syncNow(false);
    }

    function applySync(out) {
        syncWatchdog.stop();
        syncBusy = false;
        var res = null;
        try { res = JSON.parse(Qt.atob(out)); } catch (e) { res = null; }      // Antwort ist reines ASCII (\uXXXX)
        if (!res) {
            setSyncStatus("noscript", "");
            return;
        }
        if (!res.ok) {
            setSyncStatus(res.error || "error", res.detail || "");
            return;
        }
        applyingSync = true;
        var changed = false, k;
        for (k = 0; k < res.updated.length; ++k) {
            var u = res.updated[k], i = indexOfId(u.id);
            if (i < 0)
                continue;
            if (noteKey(notesModel.get(i)) !== syncSnap[u.id])
                continue;                                   // währenddessen lokal bearbeitet: im nächsten Durchgang
            notesModel.setProperty(i, "text", u.text);
            notesModel.setProperty(i, "html", u.html);
            notesModel.setProperty(i, "noteColor", u.color || noteColors[0]);
            notesModel.setProperty(i, "fontSize", u.fs || 15);
            root.externalNote(u.id, u.html, u.text);
            changed = true;
        }
        for (k = 0; k < res.added.length; ++k) {
            var a = res.added[k], n = notesModel.count;
            if (indexOfId(a.id) >= 0)
                continue;
            var pos = 200 + (n % 8) * 32;
            notesModel.append({
                noteId: a.id, text: a.text, html: a.html, noteColor: a.color || noteColors[0],
                nx: pos, ny: pos, nw: cfg.defaultWidth, nh: cfg.defaultHeight,
                fontSize: a.fs || 15, pinned: false, alwaysTop: false, sync: true, notesFlag: true
            });
            changed = true;
        }
        for (k = 0; k < res.removed.length; ++k) {
            var r = indexOfId(res.removed[k]);
            if (r >= 0 && noteKey(notesModel.get(r)) === syncSnap[res.removed[k]]) {
                notesModel.remove(r);
                changed = true;
            }
        }
        if (changed) {
            if (notesModel.count === 0)
                allowEmptyBackup = true;
            notesModel.countPinned();
            saveNow();
        }
        applyingSync = false;
        var st = res.stats || {};
        setSyncStatus("ok", (st.up || 0) + "," + (st.down || 0) + "," + (st.removed || 0) + "," + (st.conflicts || 0)
                      + "," + (st.mirror_on ? (st.mirror || 0) + ":" + (st.mirror_kept || 0) + ":" + (res.mirror_error || "") : "off"));
        if (syncAgain) {
            syncAgain = false;
            syncRetry.restart();
        }
    }

    Timer {                                  // nachgeholter Abgleich, wenn während des letzten Durchgangs etwas geändert wurde
        id: syncRetry
        interval: 3000
        onTriggered: root.syncNow(false)
    }
    Timer {                                  // Abgleich 45 s nach einer Änderung (gesammelt)
        id: syncSoon
        interval: 45000
        onTriggered: root.syncNow(false)
    }
    Timer {                                  // regelmäßiger Abgleich (0 = nur von Hand und nach Änderungen)
        interval: Math.max(1, cfg.syncInterval) * 60000
        running: root.syncOn && root.loaded && cfg.syncInterval > 0
        repeat: true
        triggeredOnStart: false
        onTriggered: root.syncNow(false)
    }
    Timer {                                  // Schnellabfrage auf Änderungen vom anderen Rechner (nur wenn ein Intervall eingestellt ist)
        interval: 20000
        running: root.syncOn && root.loaded && cfg.syncInterval > 0
        repeat: true
        onTriggered: root.probeNow()
    }
    Timer { id: probeWatchdog; interval: 60000; onTriggered: root.probeBusy = false }
    Timer {                                  // erster Abgleich kurz nach dem Start
        interval: 20000
        running: root.syncOn && root.loaded
        onTriggered: root.syncNow(false)
    }
    Timer {                                  // hängt der Abgleich (Skript ohne Antwort), wieder freigeben
        id: syncWatchdog
        interval: 300000
        onTriggered: { root.syncBusy = false; root.setSyncStatus("timeout", ""); }
    }

    // ---------- Steuerung ----------
    function newId() {
        return Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36);
    }

    function addNote(afterIndex) {
        var n = notesModel.count;
        var nx = 200 + (n % 8) * 32;
        var ny = 200 + (n % 8) * 32;
        var col = noteColors[n % 7];   // neue Notizen wechseln durch die ersten sieben Farben (Weiß nur manuell)
        if (afterIndex !== undefined && afterIndex >= 0 && afterIndex < n) {
            var o = notesModel.get(afterIndex);
            nx = o.nx + 36;
            ny = o.ny + 36;
            col = o.noteColor;
        }
        notesModel.append({
            noteId: newId(), text: "", html: "", noteColor: col,
            nx: nx, ny: ny, nw: cfg.defaultWidth, nh: cfg.defaultHeight, fontSize: 15,
            pinned: cfg.pinNew, alwaysTop: false, sync: false, notesFlag: true
        });
        root.notesVisible = true;
        saveTimer.restart();
    }

    function updateNote(i, props) {
        if (i < 0 || i >= notesModel.count)
            return;
        for (var k in props)
            notesModel.setProperty(i, k, props[k]);
        notesModel.countPinned();
        saveTimer.restart();
    }

    function removeNote(i) {
        Qt.callLater(function () {
            if (i >= 0 && i < notesModel.count) {
                notesModel.remove(i);
                allowEmptyBackup = true;
                saveNow();
            }
        });
    }

    // Fensterpositionen per KWin-Skript auslesen und speichern
    function readPositions() {
        if (!loaded || notesModel.count === 0)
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
            saveNow();
    }

    // Pinnen erst nach dem Lesen der aktuellen Position, damit die Notiz dort bleibt, wo sie liegt
    property var pendingPins: []
    function pinNote(id) {
        readPositions();
        for (var i = 0; i < notesModel.count; ++i)
            if (notesModel.get(i).noteId === id) {
                notesModel.setProperty(i, "pinned", true);
                notesModel.countPinned();
                saveTimer.restart();
            }
    }
    Timer { id: pendingPinTimer; interval: 4000; onTriggered: root.flushPendingPins() }
    function flushPendingPins() {
        var ids = pendingPins;
        pendingPins = [];
        for (var k = 0; k < ids.length; ++k)
            for (var i = 0; i < notesModel.count; ++i)
                if (notesModel.get(i).noteId === ids[k]) {
                    notesModel.setProperty(i, "pinned", true);
                    notesModel.countPinned();
                    saveTimer.restart();
                }
    }

    function readPositionsSoon() {
        positionSoon.restart();
    }

    function applyPositions(out) {
        var m = /FSNPOS\s*(.*)/.exec(out);
        if (!m) {
            flushPendingPins();
            finishHide();
            posFailed = true;
            console.warn("freenotes: Positionen nicht lesbar: " + out);
            return;
        }
        posFailed = false;
        var changed = false;
        var recs = m[1].split(";");
        for (var r = 0; r < recs.length; ++r) {
            var f = recs[r].split(",");
            if (f.length < 5)
                continue;
            var x = parseInt(f[1]), y = parseInt(f[2]);
            if (isNaN(x) || isNaN(y))
                continue;
            for (var i = 0; i < notesModel.count; ++i) {
                if (notesModel.get(i).noteId === f[0]) {
                    var o = notesModel.get(i);
                    if (!o.pinned && (o.nx !== x || o.ny !== y)) {
                        notesModel.setProperty(i, "nx", x);
                        notesModel.setProperty(i, "ny", y);
                        changed = true;
                    }
                    break;
                }
            }
        }
        flushPendingPins();
        if (changed)
            saveNow();
        finishHide();
    }

    function getNote(i) {
        return (i >= 0 && i < notesModel.count) ? notesModel.get(i) : null;
    }

    // Alle Notizen in eine sichtbare Kaskade zurücksetzen (z. B. wenn eine Notiz verschwunden ist)
    function resetPositions() {
        for (var i = 0; i < notesModel.count; ++i) {
            notesModel.setProperty(i, "nx", 200 + (i % 8) * 32);
            notesModel.setProperty(i, "ny", 200 + (i % 8) * 32);
        }
        resetCounter++;
        root.notesVisible = true;
        saveNow();
    }

    // Beim Ausblenden zuerst die Fensterpositionen lesen (unter Wayland melden die Fenster sie nicht von selbst),
    // sonst gehen Verschiebungen seit dem letzten Lesen verloren und die Notizen erscheinen an alter Stelle wieder.
    readonly property bool asyncPositions: false      // true: Lesen per KWin-Skript dauert (Qt-Version: false)
    property bool hidePending: false
    Timer { id: hideTimer; interval: 3000; onTriggered: root.finishHide() }
    function finishHide() {
        if (!hidePending)
            return;
        hidePending = false;
        hideTimer.stop();
        root.notesVisible = false;
        cfg.notesVisible = false;
    }

    function setAllVisible(v) {
        if (!v && root.notesVisible && loaded && notesModel.count > 0) {
            readPositions();
            if (asyncPositions) {
                hidePending = true;
                hideTimer.restart();
                return;
            }
        }
        hidePending = false;
        root.notesVisible = v;
        cfg.notesVisible = v;
    }

    function toggleAll() {
        if (notesModel.count === 0) {
            addNote();
            return;
        }
        setAllVisible(!root.notesVisible);
    }

    function snapshotJson() {
        var arr = [];
        for (var i = 0; i < notesModel.count; ++i) {
            var o = notesModel.get(i);
            arr.push({
                id: o.noteId, text: o.noteId === root.lyricsNoteId ? "" : o.text, html: o.noteId === root.lyricsNoteId ? "" : o.html, color: o.noteColor,
                x: o.nx, y: o.ny, w: o.nw, h: o.nh, fs: o.fontSize, pin: o.pinned, top: o.alwaysTop === true, sy: o.noteId === root.lyricsNoteId ? (root.lyricsPrevSync[o.noteId] === true) : (o.sync === true), sn: o.notesFlag !== false
            });
        }
        return JSON.stringify(arr);
    }

    function saveNow() {
        if (!loaded)
            return;
        var json = snapshotJson();
        cfg.notesData = json;
        cfg.notesVisible = root.notesVisible;
        // Zusätzliche Sicherung außerhalb der Plasma-Konfiguration (überlebt Neuinstallation/Entfernen des Widgets).
        // Eine leere Liste überschreibt die Sicherung nur, wenn der Nutzer selbst alle Notizen gelöscht hat.
        if (notesModel.count > 0 || allowEmptyBackup)
            writeBackup(json);
        if (syncOn && !applyingSync)
            syncSoon.restart();           // Änderung bald an Nextcloud melden
    }

    signal settingsRequested()
    function openSettings() { settingsRequested(); }

    function utf8Base64(str) {
        var bin = encodeURIComponent(str).replace(/%([0-9A-F]{2})/g, function (m, h) {
            return String.fromCharCode(parseInt(h, 16));
        });
        return Qt.btoa(bin);
    }

    // Sicherung: ~/.local/share/freenotes-qt/notes.json (+ notes.json.prev = vorheriger Stand)
    function writeBackup(json) {
        execCounter++;
        exec.connectSource("mkdir -p \"$HOME/.local/share/freenotes-qt\" && cd \"$HOME/.local/share/freenotes-qt\" && "
            + "{ [ -f notes.json ] && cp -f notes.json notes.json.prev; "
            + "printf %s '" + utf8Base64(json) + "' | base64 -d > notes.json.tmp && mv -f notes.json.tmp notes.json; } "
            + "# FSN-WRITE " + execCounter);
    }

    function restoreBackup() {
        execCounter++;
        exec.connectSource("base64 -w0 \"$HOME/.local/share/freenotes-qt/notes.json\" 2>/dev/null # FSN-RESTORE " + execCounter);
    }

    // Einstellungen zusätzlich außerhalb der Plasma-Konfiguration sichern: Legt Plasma das Widget beim Update/Neustart neu an
    // (z. B. im Systemabschnitt), wären sonst alle Einstellungen wieder auf Standard.
    readonly property var settingKeys: ["defaultWidth", "defaultHeight", "textColor", "colorIntensity", "paperTransparency", "syncEnabled", "syncUrl", "syncUser", "syncPassword", "syncFolder", "syncNotesApp", "syncNotesFolder", "syncInterval", "showShadow", "showCorner", "topModifier", "fileIcons", "pinNew", "showOnStart", "lyricsNote"]
    property bool freshInstance: false
    function writeSettings() {
        var o = {};
        for (var i = 0; i < settingKeys.length; ++i)
            if (settingKeys[i] !== "syncPassword")   // nicht über die Shell schreiben (Prozessliste), nc_sync.py ergänzt es lokal in settings.json
                o[settingKeys[i]] = cfg[settingKeys[i]];
        execCounter++;
        // Merge statt Komplett-Überschreiben (scripts/write_settings.py): ein von nc_sync.py
        // ergänztes syncPassword und unbekannte Schlüssel bleiben in settings.json erhalten
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/write_settings.py")).replace(/^file:\/\//, ""));
        exec.connectSource("python3 '" + script.replace(/'/g, "'\\''") + "' \"$HOME/.local/share/freenotes-qt/settings.json\" '"
            + utf8Base64(JSON.stringify(o)) + "' # FSN-WRITE " + execCounter);
    }
    function restoreSettings() {
        execCounter++;
        exec.connectSource("base64 -w0 \"$HOME/.local/share/freenotes-qt/settings.json\" 2>/dev/null # FSN-RESTORESET " + execCounter);
    }
    function applySettings(out) {
        var o = null;
        try { o = JSON.parse(decodeURIComponent(escape(Qt.atob(out)))); } catch (e) { o = null; }
        if (o) {
            for (var i = 0; i < settingKeys.length; ++i) {
                var k = settingKeys[i];
                if (o[k] !== undefined && o[k] !== null)
                    cfg[k] = o[k];
            }
        }
        freshInstance = false;
        writeSettings();
        // Die Wiederherstellung läuft asynchron: importNotes (und damit lyricsRestore) kann schon
        // vor dem Zurückschreiben von lyricsNote dran gewesen sein – hier noch einmal nachholen.
        if (typeof root.lyricsRestore === "function")
            root.lyricsRestore();
    }
    Timer { id: settingsTimer; interval: 800; onTriggered: if (!root.freshInstance) root.writeSettings() }
    Connections {
        target: cfg
        function onValueChanged(key, value) {
            if (root.settingKeys.indexOf(key) >= 0)
                settingsTimer.restart();
        }
    }

    function importNotes(arr) {
        for (var i = 0; i < arr.length; ++i) {
            var o = arr[i];
            notesModel.append({
                noteId: o.id || newId(),
                text: MD.demojibake(o.text || ""),
                html: MD.fixHtml(o.html || ""),
                noteColor: o.color || noteColors[0],
                nx: o.x !== undefined ? o.x : 200,
                ny: o.y !== undefined ? o.y : 200,
                nw: o.w || 280,
                nh: o.h || 260,
                fontSize: o.fs || 15,
                pinned: o.pin === true,
                alwaysTop: o.top === true,
                sync: o.sy === undefined ? cfg.syncEnabled : o.sy === true,      // ältere Notizen: synchronisiert, wenn der Abgleich schon an war
                notesFlag: o.sn !== false                                                        // Abgleich mit der Notes-App pro Notiz (Standard: an)
            });
        }
        lyricsRestore();   // Qt: gemerkte Liedtext-Notiz nach dem Laden der Notizen reaktivieren
    }

    // Ergebnis des Lesens der Sicherung (nur wenn die Widget-Konfiguration leer war)
    function applyRestore(out) {
        var arr = [];
        try {
            // Base64 -> UTF-8 (unabhängig von der Locale von plasmashell)
            arr = JSON.parse(decodeURIComponent(escape(Qt.atob(out))));
        } catch (e) {
            arr = [];
        }
        if (notesModel.count === 0 && arr.length > 0) {
            importNotes(arr);
            saveNow();
        } else if (notesModel.count === 0 && !cfg.initialized) {
            addNote();
        }
        cfg.initialized = true;
    }

    function loadNotes() {
        // Neue Widget-Instanz (Plasma hat die Konfiguration verworfen)? Dann Einstellungen aus der Sicherung holen
        resolveIcons();
        freshInstance = !cfg.initialized;
        if (freshInstance)
            restoreSettings();
        else
            writeSettings();
        var arr = [];
        try {
            arr = JSON.parse(cfg.notesData);
        } catch (e) {
            arr = [];
        }
        importNotes(arr);
        // Autostart: Notizen beim Start von Plasma anzeigen oder erst per Klick auf das Symbol
        root.notesVisible = cfg.showOnStart;
        loaded = true;
        if (notesModel.count === 0) {
            restoreBackup();            // Konfiguration leer -> Sicherung prüfen
        } else {
            cfg.initialized = true;
            writeBackup(snapshotJson());
        }
    }

    function trayNew() { addNote(); }
    function trayToggle() { toggleAll(); }
    function trayReset() { resetPositions(); }
    function traySync() { syncNow(true); }

    Component.onCompleted: loadNotes()
    Component.onDestruction: saveNow()


    // ---------- Panel-/Desktop-Symbol ----------
    // Der Systemabschnitt erwartet neben der kompakten auch eine volle Darstellung. Sie wird nicht
    // geöffnet (Klick auf das Symbol blendet die Notizen ein/aus), muss aber existieren.


    // ---------- Die Notizfenster ----------
    Instantiator {
        id: notesInst
        model: notesModel
        delegate: NoteDialog {
            controller: root
            noteIndex: index
            noteId: model.noteId
            noteColor: model.noteColor
            fontSize: model.fontSize
            pinned: model.pinned
            alwaysTop: model.alwaysTop
            syncFlag: model.sync
            notesFlag: model.notesFlag !== false
            noteW: model.nw
            noteH: model.nh
            startText: model.text
            startHtml: model.html
            x: model.nx
            y: model.ny
            visible: root.notesVisible
        }
    }
}
