/*
 * Free Sticky Notes - frei verschiebbare Haftnotizen für KDE Plasma 6 (Wayland/X11)
    * Version 1.47.2
 */
import QtQuick
import QtQuick.Shapes
import QtQuick.Layouts
import QtQml.Models
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support
import "md.js" as MD
// FSN-PLASMOID-LYRICS-BEGIN
import "lyrics.js" as Lyrics
// FSN-PLASMOID-LYRICS-END

PlasmoidItem {
    id: root

    readonly property string appVersion: "1.47.2"
    readonly property var noteColors: ["#FFF59D", "#C5E1A5", "#81D4FA", "#F8BBD0", "#FFCC80", "#CE93D8", "#E0E0E0", "#FFFFFF"]
    property var currentPlayer: null          // gerade spielender Audio-Player (nur einer gleichzeitig)
    readonly property bool showCorner: Plasmoid.configuration.showCorner
    readonly property real colorIntensity: Plasmoid.configuration.colorIntensity / 100
    readonly property bool notesAppOn: Plasmoid.configuration.syncEnabled && Plasmoid.configuration.syncNotesApp
    readonly property real paperTransparency: Plasmoid.configuration.paperTransparency / 100
    // Modifikatortaste für "immer im Vordergrund" (Klick auf die Nadel): 0 Strg, 1 Alt, 2 Umschalt, 3 Meta
    readonly property int topModifier: [Qt.ControlModifier, Qt.AltModifier, Qt.ShiftModifier, Qt.MetaModifier][Math.max(0, Math.min(3, Plasmoid.configuration.topModifier))]
    readonly property string topModifierName: [i18n("Ctrl"), i18n("Alt"), i18n("Shift"), i18n("Meta")][Math.max(0, Math.min(3, Plasmoid.configuration.topModifier))]
    // Dateisymbole: 0 = Textsymbole, 1 = Systemsymbole (image://icon/...)
    readonly property int fileIcons: Plasmoid.configuration.fileIcons
    // Symboldateien des Themes (Name -> file://-URL), per resolve_icons.sh gesucht; in der Qt-Version liefert stattdessen image://icon/
    readonly property bool hasIconProvider: false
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
    readonly property bool showShadow: Plasmoid.configuration.showShadow
    readonly property color textColor: /^#[0-9a-fA-F]{6}$/.test(Plasmoid.configuration.textColor) ? Plasmoid.configuration.textColor : "#070304"
    property bool notesVisible: true
    property int pinnedCount: 0
    property bool loaded: false
    property bool backupRestorePending: false       // notes.json wird noch gelesen; keine leeren Snapshots/Syncs
    property bool restoreFailed: false              // Restore fehlgeschlagen: beide Sync-Kanäle bleiben gesperrt
    property bool saveAfterRestore: false
    property int resetCounter: 0
    property bool posFailed: false
    property int execCounter: 0
    property bool naturalScroll: false   // FSN-NATSCROLL-PROPERTY: Geraetzustand "Natuerliches Scrollen" (Plattform-Code pflegt den Wert)
    property bool gnomeMenu: false       // Qt/GNOME: Anwendungsmenü in den Notizen statt Tray (make_qt setzt den Wert)
    property bool allowEmptyBackup: false

    Plasmoid.icon: "org.chesi.freenotes"
    Plasmoid.status: PlasmaCore.Types.ActiveStatus   // im Systemabschnitt immer sichtbar
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground | PlasmaCore.Types.ConfigurableBackground
    preferredRepresentation: compactRepresentation
    toolTipMainText: i18n("Free Sticky Notes")
    toolTipSubText: i18np("%1 note", "%1 notes", notesModel.count) + " · v" + appVersion
                    + (posFailed ? " · " + i18n("Reading positions failed") : "")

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

    // Dateien der Listen-Container. notesModel enthaelt nur noch das Fenster pro Ordner;
    // listFilesModel speist weiterhin den bewährten dateiweisen Abgleich und seine Journale.
    ListModel { id: listFilesModel }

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

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            var out = String(data["stdout"] || "").trim();
            if (source.indexOf("FSN-ICONS") !== -1)
                root.applyIcons(out);
            else if (source.indexOf("FSN-LIST-PROBE") !== -1)
                root.applyListProbe(out);
            else if (source.indexOf("FSN-LIST-SYNC") !== -1)
                root.applyListSync(out);
            else if (source.indexOf("FSN-LOCAL-SCAN") !== -1)
                root.applyLocalScan(out);
            else if (source.indexOf("FSN-LOCAL-WRITE") !== -1)
                root.applyLocalWrite(out);
            else if (source.indexOf("FSN-LOCAL-ACTION") !== -1)
                root.applyLocalAction(out);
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
            // FSN-PLASMOID-LYRICS-BEGIN
            else if (source.indexOf("FSN-LYRICS") !== -1)
                root.lyricsExecResult(source, out);
            // FSN-PLASMOID-LYRICS-END
            // FSN-PLASMOID-LYRICS-BEGIN
            else if (source.indexOf("FSN-NATSCROLL") !== -1)
                root.applyNaturalScroll(out);
            // FSN-PLASMOID-LYRICS-END
            // Schreibbefehle (FSN-WRITE) liefern keine Ausgabe
        }
    }

    // FSN-PLASMOID-LYRICS-BEGIN
    // Geraetzustand "Natuerliches Scrollen" abfragen (X11: libinput-Property per xinput,
    // Skript scripts/natural-scroll.sh). Der notiz-interne Player normalisiert damit die
    // Lautstaerke-Scrollrichtung unabhaengig von der Systemeinstellung (Scroll nach oben = lauter).
    function refreshNaturalScroll() {
        var path = decodeURIComponent(String(Qt.resolvedUrl("../scripts/natural-scroll.sh")).replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("sh '" + path.replace(/'/g, "'\\''") + "' # FSN-NATSCROLL " + execCounter);
    }
    function applyNaturalScroll(out) {
        root.naturalScroll = (out === "true");
    }
    Timer {
        interval: 15000; repeat: true; running: true
        onTriggered: root.refreshNaturalScroll()
        Component.onCompleted: root.refreshNaturalScroll()
    }
    // FSN-PLASMOID-LYRICS-END

    // ---------- Abgleich mit Nextcloud (WebDAV) ----------
    // Das eigentliche Abgleichen erledigt scripts/nc_sync.py (läuft als Skript bzw. direkt im Programm der Qt-App).
    // Es wird nur der Inhalt abgeglichen (Text, Formatierung, Farbe, Schriftgröße, Bilder); Position, Größe und Pin bleiben pro Rechner.
    readonly property bool syncOn: Plasmoid.configuration.syncEnabled && Plasmoid.configuration.syncUrl !== "" && Plasmoid.configuration.syncUser !== ""
    readonly property int syncReq: Plasmoid.configuration.syncRequest
    property bool syncBusy: false
    // Zustand für die Anzeige in der Titelleiste der Notizen: busy | ok | error
    readonly property string syncState: syncBusy ? "busy"
        : (["", "ok"].indexOf(String(Plasmoid.configuration.syncStatus).split("|")[0]) >= 0 ? "ok" : "error")
    property bool applyingSync: false
    property var syncSnap: ({})
    // Eigener Kanal für Textdateien (z. B. ShoppingLists): niemals über nc_sync.py oder den Notes-App-Spiegel.
    readonly property bool listSyncOn: Plasmoid.configuration.syncListsEnabled && Plasmoid.configuration.syncUrl !== "" && Plasmoid.configuration.syncUser !== ""
    property bool listSyncBusy: false
    readonly property string listSyncState: listSyncBusy ? "busy"
        : (["", "ok"].indexOf(String(Plasmoid.configuration.syncListsStatus).split("|")[0]) >= 0 ? "ok" : "error")
    property bool applyingListSync: false
    property bool listSnapshotComplete: false       // asynchrones Wiederherstellen ist abgeschlossen
    property bool listDirty: false
    property bool listAgain: false
    property var listSnap: ({})
    property string listPayloadFolderKey: ""         // Ordnerstand des laufenden Payloads, nicht erst bei der Antwort
    property var listAck: []                         // Bestätigungen bleiben bis acceptedAck erhalten
    property var listDeleted: []                     // Löschabsichten bleiben bis acceptedDeleted erhalten
    property var listCreate: null                    // einmaliger, ausdrücklicher Neu-Anlege-Auftrag
    property var listRename: null                    // einmaliger, ausdrücklicher MOVE-Auftrag
    signal externalNote(string id, string html, string plain)

    // ---- Lokaler Listen-Ordner (paralleler Kanal ohne Nextcloud, Backend: scripts/local_lists.py) ----
    readonly property bool localListSyncOn: Plasmoid.configuration.localListsEnabled
        && String(Plasmoid.configuration.localListsFolder || "").trim() !== ""
    property bool localBusy: false                  // ein Kommando (write/action) läuft
    property bool localScanBusy: false              // ein Scan läuft
    property bool localFolderMissing: false         // letzter Scan: Ordner fehlt – kein Fenster vorhalten
    property var localDirty: ({})                   // noteId -> true: Tab hat ungespeicherte Änderungen
    property string localPayloadFolderKey: ""       // Ordnerstand des laufenden Scans
    property var localPendingAction: null           // { cmd, folderKey, ... } des laufenden create/rename/delete

    onSyncReqChanged: if (syncReq > 0) { syncNow(true); listSyncNow(true); localSyncNow(true); }
    onListSyncOnChanged: if (listSyncOn && loaded && !backupRestorePending && !restoreFailed) {
        ensureListContainer(currentListFolderKey());
        saveTimer.restart();
    }
    onLocalListSyncOnChanged: if (localListSyncOn && loaded && !backupRestorePending && !restoreFailed) {
        ensureListContainer(currentLocalListFolderKey());
        localSyncNow(false);
    }

    function setSyncStatus(code, detail) {
        Plasmoid.configuration.syncStatus = code + "|" + (detail || "") + "|" + Math.floor(Date.now() / 1000);
    }
    function setListStatus(code, detail) {
        Plasmoid.configuration.syncListsStatus = code + "|" + (detail || "") + "|" + Math.floor(Date.now() / 1000);
    }

    // JSON mit \uXXXX statt Nicht-ASCII-Zeichen, dann Base64: unabhängig davon, wie Qt.btoa()/atob() Zeichen > 127 behandeln
    function asciiBase64(obj) {
        return Qt.btoa(JSON.stringify(obj).replace(/[\u0080-\uffff]/g, function (c) {
            return "\\u" + ("0000" + c.charCodeAt(0).toString(16)).slice(-4);
        }));
    }

    function payloadCfg() {
        // Das Passwort wird hier bewusst NICHT übergeben: Der Befehl landet als Shell-Kommando in der
        // Prozessliste und wäre dort für alle lokalen Benutzer lesbar. nc_sync.py liest es stattdessen
        // selbst aus der Plasma-Konfiguration (appletsrc), gefunden über die Instanz-Kennung
        // syncInstanceTag. Nur die Qt-Version reicht es direkt durch (Abgleich im eigenen Prozess,
        // siehe tools/make_qt.py).
        if (!Plasmoid.configuration.syncInstanceTag)
            Plasmoid.configuration.syncInstanceTag = "fsn-" + Date.now().toString(36) + "-" + Math.floor(Math.random() * 1073741824).toString(36);
        return { url: Plasmoid.configuration.syncUrl, user: Plasmoid.configuration.syncUser,
                 folder: Plasmoid.configuration.syncFolder, notesApp: Plasmoid.configuration.syncNotesApp,
                 notesFolder: Plasmoid.configuration.syncNotesFolder,
                 instanceTag: Plasmoid.configuration.syncInstanceTag };
    }

    function listPayloadCfg() {
        var c = payloadCfg();                       // Qt ergänzt hier das Passwort direkt im eigenen Prozess
        c.normalFolder = c.folder;
        c.notesAppFolder = c.notesFolder;
        c.listFolder = Plasmoid.configuration.syncListsFolder || "ShoppingLists";
        c.notesApp = false;
        delete c.folder;
        delete c.notesFolder;
        return c;
    }

    function noteKey(o) {
        return o.text + "\u0001" + o.html + "\u0001" + o.noteColor + "\u0001" + o.fontSize;
    }
    function listNoteKey(o) {
        var path = o.path !== undefined ? o.path : o.listPath;
        return o.text + "\u0001" + (path || "");
    }
    function listQuote(value, keepSlash) {
        var encoded = encodeURIComponent(String(value)).replace(/[!'()*]/g, function (c) {
            return "%" + c.charCodeAt(0).toString(16).toUpperCase();
        });
        return keepSlash ? encoded.replace(/%2F/g, "/") : encoded;
    }
    function currentListFolderKey() {
        // Entspricht nc_sync.Dav(): dieselbe kanonische Basis wie der Backend-State,
        // damit äquivalente URL-/Ordner-Schreibweisen nicht verschiedene Container erzeugen.
        var url = String(Plasmoid.configuration.syncUrl || "").trim().replace(/\/+$/, "");
        var user = String(Plasmoid.configuration.syncUser || "");
        var base = (url.indexOf("/remote.php/") >= 0 || (url + "/").indexOf("/dav/") >= 0)
                ? url : url + "/remote.php/dav/files/" + listQuote(user, true);
        var parts = String(Plasmoid.configuration.syncListsFolder || "ShoppingLists")
                .split(/[\\/]+/).filter(function (part) { return part !== ""; });
        if (parts.length === 0)
            parts = ["FreeStickyNotes"];
        var encoded = [];
        for (var i = 0; i < parts.length; ++i)
            encoded.push(listQuote(parts[i], false));
        return base + "/" + encoded.join("/") + "|" + user + "|list-v2";
    }
    function isListSrc(src) {
        return src === "nc-list-folder" || src === "local-list-folder";
    }
    function isLocalListKey(key) {
        return String(key || "").indexOf("local|") === 0;
    }
    function currentLocalListFolderKey() {
        // Bewusst einfach: der Backend-State normalisiert den Pfad selbst; der Schlüssel muss
        // nur stabil und vom Nextcloud-Schlüssel unterscheidbar sein.
        var p = String(Plasmoid.configuration.localListsFolder || "").trim().replace(/\/+$/, "");
        return "local|" + p;
    }
    function localFolderCfg() {
        return { folder: String(Plasmoid.configuration.localListsFolder || "").trim() };
    }
    function setLocalStatus(code, detail) {
        Plasmoid.configuration.localListsStatus = code + "|" + String(detail || "").replace(/\|/g, "/") + "|" + Math.floor(Date.now() / 1000);
    }
    function indexOfListFile(id, folderKey) {
        for (var i = 0; i < listFilesModel.count; ++i) {
            var o = listFilesModel.get(i);
            if (o.noteId === id && (folderKey === undefined || folderKey === "" || o.folderKey === folderKey))
                return i;
        }
        return -1;
    }
    function listTabsJson(folderKey) {
        var tabs = [];
        for (var i = 0; i < listFilesModel.count; ++i) {
            var o = listFilesModel.get(i);
            if (o.folderKey === folderKey)
                tabs.push({ id: o.noteId, path: o.path, text: o.text, baseHash: o.baseHash || "" });
        }
        return JSON.stringify(tabs);
    }
    function rebuildListFiles() {
        listFilesModel.clear();
        for (var i = 0; i < notesModel.count; ++i) {
            var o = notesModel.get(i);
            if (!isListSrc(o.src))
                continue;
            var tabs = [];
            try { tabs = JSON.parse(o.listTabs || "[]"); } catch (e) { tabs = []; }
            if (!Array.isArray(tabs))
                tabs = [];
            for (var k = 0; k < tabs.length; ++k) {
                var t = tabs[k];
                if (!t || !t.id || !t.path)
                    continue;
                listFilesModel.append({ noteId: String(t.id), path: String(t.path),
                                        text: String(t.text || ""), baseHash: String(t.baseHash || ""),
                                        folderKey: o.listFolderKey });
            }
        }
    }
    function refreshListContainer(folderKey) {
        var json = listTabsJson(folderKey);
        for (var i = 0; i < notesModel.count; ++i) {
            var o = notesModel.get(i);
            if (isListSrc(o.src) && o.listFolderKey === folderKey && o.listTabs !== json)
                notesModel.setProperty(i, "listTabs", json);
        }
    }
    function ensureListContainer(folderKey) {
        var key = folderKey || currentListFolderKey();
        for (var i = 0; i < notesModel.count; ++i)
            if (isListSrc(notesModel.get(i).src) && notesModel.get(i).listFolderKey === key)
                return i;
        var local = isLocalListKey(key);
        var n = notesModel.count, pos = 200 + (n % 8) * 32;
        notesModel.append({
            noteId: newId(), text: "", html: "", noteColor: noteColors[0],
            nx: pos, ny: pos, nw: Plasmoid.configuration.defaultWidth, nh: Plasmoid.configuration.defaultHeight,
            fontSize: 15, pinned: false, alwaysTop: false, sync: false, notesFlag: false,
            src: local ? "local-list-folder" : "nc-list-folder", listFolderKey: key,
            listPath: local ? String(Plasmoid.configuration.localListsFolder || "").trim()
                            : (Plasmoid.configuration.syncListsFolder || "ShoppingLists"), listTabs: "[]"
        });
        return notesModel.count - 1;
    }
    function syncListContainers() {
        if (backupRestorePending || restoreFailed)
            return false;                            // Restore nicht durch einen leeren Container „erledigt“ melden
        var changed = false, keys = {}, localKey = currentLocalListFolderKey();
        for (var i = listFilesModel.count - 1; i >= 0; --i) {
            var fk = listFilesModel.get(i).folderKey;
            if (localListSyncOn && isLocalListKey(fk) && fk !== localKey) {
                // Lokaler Ordner gewechselt: Tabs des alten Ordners verwerfen (Dateien auf Disk bleiben unangetastet)
                delete localDirty[listFilesModel.get(i).noteId];
                listFilesModel.remove(i);
                changed = true;
            } else {
                keys[fk] = true;
            }
        }
        if (listSyncOn)
            keys[currentListFolderKey()] = true;       // auch ein leerer Ordner braucht ein Fenster für den ersten Tab
        if (localListSyncOn && !localFolderMissing)
            keys[localKey] = true;                  // fehlender Ordner: kein Fenster vorhalten (wird entfernt)
        for (var r = notesModel.count - 1; r >= 0; --r) {
            var old = notesModel.get(r);
            if (isListSrc(old.src) && !keys[old.listFolderKey]) {
                notesModel.remove(r);
                changed = true;
            }
        }
        for (var key in keys) {
            var before = notesModel.count;
            ensureListContainer(key);
            if (notesModel.count !== before)
                changed = true;
            var json = listTabsJson(key);
            for (var k = 0; k < notesModel.count; ++k) {
                var o = notesModel.get(k);
                if (isListSrc(o.src) && o.listFolderKey === key && o.listTabs !== json) {
                    notesModel.setProperty(k, "listTabs", json);
                    changed = true;
                }
            }
        }
        return changed;
    }
    function saveListAck() {
        Plasmoid.configuration.syncListsAck = JSON.stringify(listAck);
    }
    function saveListDeleted() {
        Plasmoid.configuration.syncListsDeleted = JSON.stringify(listDeleted);
    }
    function markListAck(noteId, status, text, path) {
        var changed = false;
        for (var i = 0; i < listAck.length; ++i) {
            var a = listAck[i];
            if (a.id !== noteId && a.oldId !== noteId)
                continue;
            if (text !== undefined)
                a.text = text;                      // Bestätigung bezieht sich auf genau diesen Inhalt
            if (path !== undefined)
                a.path = path;
            if (status === "edited") {
                if (a.status === "applied")
                    a.status = "edited";           // failed bleibt failed: alter Base bleibt erhalten
            } else if (status === "deleted_confirmed") {
                a.status = "deleted_confirmed";    // ausdrückliches zweites Löschen nach einem Konflikt
            } else if (status === "deleted") {
                a.status = (a.status === "failed" || a.status === "failed_deleted") ? "failed_deleted" : "deleted";
            }
            changed = true;
        }
        if (changed)
            saveListAck();
    }

    function indexOfId(id) {
        for (var i = 0; i < notesModel.count; ++i)
            if (notesModel.get(i).noteId === id)
                return i;
        return -1;
    }

    property bool syncAgain: false           // Änderung kam, während ein Abgleich lief: danach gleich noch einmal
    // FSN-PLASMOID-LYRICS-BEGIN
    // ---- Liedtext-Funktion (Plasmoid): QML/JS-Engine, MPRIS per gdbus-Exec, Tags per lyrics_tags.py ----
    // Die Qt-App nutzt stattdessen den Python-Controller (scripts/lyrics.py, von make_qt.py injiziert);
    // die Notiz-Dialog-UI in NoteDialog.qml ist gemeinsam und ruft hier wie dort controller.lyrics* auf.
    property string lyricsNoteId: ""
    property var lyricsPrevSync: ({})
    property var lyricsColors: ({})          // noteId -> Notizfarbe (für die Komplementär-Markierung)
    property var lyricsLocalCache: ({})      // path -> {text, synced, file, sidecar}
    property var lyricsOnlineCache: ({})      // tkey -> {text, synced} (auch Negative: text null)
    property var lyricsFTagsCache: ({})       // path -> {artist, title, album, length_ms} aus der Datei (Fallback)
    property string lyricsLastKey: ""
    property var lyricsChain: null           // laufende Async-Kette: {meta, path, tkey, status, pos, head}
    property var lyricsDisplay: null          // letzte Anzeige-Grundlage {head, text, synced, words, bg,
                                              //   status, posMs, posTime, tkey, suffix} fuer die Zwischenablesung
    property bool lyricsBusy: false
    property double lyricsBusySince: 0
    property int lyricsReq: 0                 // Ketten-Generation; veraltete Antworten werden verworfen
    property var lyricsInternal: null         // Zustand des notiz-internen Players (Direktmeldung, kein MPRIS)
    property bool lyricsClearedOnStop: false  // nach Player-Stop: Notiz leer halten statt Hinweis (Funktion bleibt aktiv)

    onLyricsNoteIdChanged: Plasmoid.configuration.lyricsNote = lyricsNoteId   // Zustand über Neustarts hinweg

    Timer {
        id: lyricsPoll
        interval: 1000                     // MPRIS-Abtastung (externe Player); interner Player meldet alle 250 ms direkt
        repeat: true
        onTriggered: root.lyricsTick()
    }

    // Zwischenablesung: MPRIS liefert die Position nur 1×/s, Wortwechsel passieren aber alle
    // 200–400 ms. Die Position wird aus der letzten Probe hochgerechnet und nur die Anzeige
    // neu gebaut (kein gdbus-Aufruf) – Wörter werden dadurch nicht mehr uebersprungen.
    Timer {
        id: lyricsWordPoll
        interval: 100
        repeat: true
        running: !!root.lyricsDisplay && root.lyricsDisplay.status === "Playing" && root.lyricsNoteId !== ""
        onTriggered: root.lyricsRenderWords()
    }

    function lyricsRenderWords() {
        var d = lyricsDisplay;
        if (!d || !d.text || !d.synced) return;
        var age = Date.now() - d.posTime;
        if (age > 2500) {                  // keine frischen Proben mehr (Player weg, MPRIS stumm):
            lyricsDisplay = null;          // Zwischenablesung einstellen statt weiterzulaufen
            return;
        }
        var pos = d.posMs;
        if (pos === null || pos === undefined) return;
        pos += Math.max(0, age);                          // Position seit der letzten Probe
        var disp = Lyrics.buildLyrics(d.head, d.text, d.synced, d.status, pos, d.bg, d.words);
        var key = JSON.stringify([d.tkey, d.suffix, disp.offset, d.status, disp.word]);
        if (key === lyricsLastKey) return;
        lyricsLastKey = key;
        applyLyricsUpdate(lyricsNoteId, disp.html, disp.plain, disp.offset);
    }

    function lyricsShellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    function lyricsTagsScript() {
        return decodeURIComponent(String(Qt.resolvedUrl("../scripts/lyrics_tags.py")).replace(/^file:\/\//, ""));
    }

    // Namen + PlaybackStatus aller MPRIS-Player in einem Rutsch:
    //   == org.mpris.MediaPlayer2.vlc\n('Playing',)\n== ...
    function lyricsNamesCmd() {
        return "gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus " +
               "--method org.freedesktop.DBus.ListNames 2>/dev/null | tr ',' '\\n' | " +
               "grep -o 'org\\.mpris\\.MediaPlayer2\\.[A-Za-z0-9._-]*' | " +
               "while read -r n; do echo \"== $n\"; gdbus call --session --dest \"$n\" " +
               "--object-path /org/mpris/MediaPlayer2 --method org.freedesktop.DBus.Properties.Get " +
               "org.mpris.MediaPlayer2.Player PlaybackStatus 2>/dev/null; " +
               // zusaetzlich URL + Content-Type je Player fuer die Audio-Erkennung (nur eindeutiges Audio)
               "gdbus call --session --dest \"$n\" --object-path /org/mpris/MediaPlayer2 " +
               "--method org.freedesktop.DBus.Properties.Get org.mpris.MediaPlayer2.Player Metadata 2>/dev/null | " +
               "grep -oE \"'xesam:(url|contentType)': *<.[^>]*>\"; done";
    }

    function lyricsMetaCmd(dest) {
        var base = "gdbus call --session --dest " + lyricsShellQuote(dest) + " --object-path /org/mpris/MediaPlayer2 " +
                   "--method org.freedesktop.DBus.Properties.Get org.mpris.MediaPlayer2.Player ";
        return "echo '==META'; " + base + "Metadata 2>/dev/null; echo '==POS'; " + base + "Position 2>/dev/null; " +
               "echo '==STATUS'; " + base + "PlaybackStatus 2>/dev/null";
    }

    // Tags der Audiodatei (python3/mutagen) + Sidecar-Datei (.lrc/.txt daneben, base64)
    function lyricsLocalCmd(path) {
        var noext = path.replace(/\.[^.\/]+$/, "");
        return "python3 " + lyricsShellQuote(lyricsTagsScript()) + " read " + lyricsShellQuote(path) + " 2>/dev/null; " +
               "echo '==SIDECAR'; for ext in lrc txt; do f=" + lyricsShellQuote(noext) + ".$ext; " +
               "[ -f \"$f\" ] && { echo \"FILE $ext\"; base64 -w0 \"$f\"; break; }; done";
    }

    function lyricsOnlineCmd(meta) {
        // Online-Suche komplett im Helfer lyrics_online.py (get + Such-Fallback + Plausibilitaetspruefung,
        // gemeinsames Modul mit der Qt-App); Parameter als Base64-JSON, Antwort: RESULT <base64(json)>.
        var params = { artist: meta.artist || "", title: meta.title || "",
                       album: meta.album || "", duration_ms: meta.length_ms || 0 };
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/lyrics_online.py")).replace(/^file:\/\//, ""));
        return "python3 " + lyricsShellQuote(script) + " '" + utf8Base64(JSON.stringify(params)) + "' 2>/dev/null";
    }

    function lyricsEmbedCmd(mode, path, text, info) {
        var cmd = "python3 " + lyricsShellQuote(lyricsTagsScript()) + " " + mode + " " + lyricsShellQuote(path) +
               " '" + utf8Base64(text) + "'";
        if (info) cmd += " '" + utf8Base64(JSON.stringify(info)) + "'";
        return cmd + " 2>/dev/null";
    }

    // ---- Async-Kette: NAMES -> META -> (LOCAL) -> (ONLINE) -> Anzeige ----
    // (get + Such-Fallback + Plausibilitaet laufen im Helfer lyrics_online.py)
    function lyricsTick() {
        if (!lyricsNoteId) return;
        // Spielender interner Player hat Vorrang vor MPRIS (wie im Python-Controller _source())
        if (lyricsInternal && lyricsInternal.state === "playing" && !lyricsBusy) { lyricsInternalChain(); return; }
        if (lyricsBusy) {
            // Watchdog: hängen gebliebene Kette nach 10 s abbrechen
            if (Date.now() - lyricsBusySince > 10000) { lyricsBusy = false; lyricsChain = null; lyricsReq++; }
            else return;
        }
        if (indexOfId(lyricsNoteId) < 0) { lyricsStop(lyricsNoteId); return; }   // Notiz gelöscht
        lyricsBusy = true;
        lyricsBusySince = Date.now();
        lyricsReq++;
        exec.connectSource(lyricsNamesCmd() + " # FSN-LYRICS-NAMES " + lyricsReq);
    }

    function lyricsExecResult(source, out) {
        var m = /FSN-LYRICS-(\w+) (\d+)/.exec(source);
        if (!m) return;
        var kind = m[1];
        if (kind === "EMBED") { lyricsApplyEmbed(source, out); return; }   // Embed-Antworten immer annehmen
        if (parseInt(m[2], 10) !== lyricsReq) return;                      // veraltete Antwort
        if (kind === "NAMES") lyricsApplyNames(out);
        else if (kind === "META") lyricsApplyMeta(out);
        else if (kind === "LOCAL") lyricsApplyLocal(out);
        else if (kind === "ONLINE") lyricsApplyOnline(out);
        else if (kind === "FTAGS") lyricsApplyFTags(out);
    }

    function lyricsApplyNames(out) {
        var list = Lyrics.parseNamesStatuses(out);
        var dest = "", i;
        // Nur eindeutiges Audio verarbeiten (isAudio): erst spielende, dann beliebige
        for (i = 0; i < list.length; i++)
            if (list[i].status === "Playing" && Lyrics.isAudio(list[i].url, list[i].contentType)) { dest = list[i].name; break; }
        if (!dest)
            for (i = 0; i < list.length; i++)
                if (Lyrics.isAudio(list[i].url, list[i].contentType)) { dest = list[i].name; break; }
        if (!dest) {
            // Kein Audio-Player: pausierter interner Player friert die Anzeige ein, sonst Hinweis
            if (lyricsInternal) { lyricsInternalChain(); return; }
            if (lyricsClearedOnStop) {
                // Interner Player gestoppt und kein anderer Audio-Player: Notiz leer halten statt Hinweis
                lyricsBusy = false;
                lyricsChain = null;
                lyricsDisplay = null;      // Zwischenablesung einstellen (sonst schreibt sie weiter)
                if (lyricsLastKey !== "cleared") {
                    lyricsLastKey = "cleared";
                    applyLyricsUpdate(lyricsNoteId, "", "", -1);
                }
                return;
            }
            if (list.length) {
                // es liefen nur Videos oder unklare Quellen
                lyricsDisplay = null;
                lyricsFinishDisplay(Lyrics.buildNoPlayer(i18n("No audio player found"),
                                    i18n("Only clear audio is processed - videos and unknown sources are ignored.")), "noaudio", null);
                return;
            }
            lyricsDisplay = null;
            lyricsFinishDisplay(Lyrics.buildNoPlayer(i18n("No player found"),
                                i18n("No media player on the session bus (MPRIS).")), "noplayer", null);
            return;
        }
        lyricsClearedOnStop = false;                          // Quelle gefunden: normal anzeigen
        exec.connectSource(lyricsMetaCmd(dest) + " # FSN-LYRICS-META " + lyricsReq);
    }

    function lyricsApplyMeta(out) {
        // Abschnitte ==META / ==POS / ==STATUS auseinanderhalten
        var sections = {}, cur = null;
        var lines = String(out).split("\n");
        for (var i = 0; i < lines.length; i++) {
            if (lines[i].indexOf("==") === 0) { cur = lines[i].substring(2); sections[cur] = ""; }
            else if (cur) sections[cur] += lines[i] + "\n";
        }
        var meta = Lyrics.parseMetadata(sections["META"] || "");
        if (!Lyrics.isAudio(meta.url, meta.contentType)) {
            // Sicherheit: zwischen Namen- und Metadaten-Abfrage auf Nicht-Audio gewechselt -> Kette abbrechen
            lyricsBusy = false; lyricsChain = null; return;
        }
        var pos = Lyrics.parsePosition(sections["POS"] || "");
        var m = /'(\w+)'/.exec(sections["STATUS"] || "");
        var status = m ? m[1] : "";
        var url = meta.url;
        var path = url.indexOf("file://") === 0 ? decodeURIComponent(url.replace(/^file:\/\//, "")) : null;
        meta = Lyrics.cleanMeta(meta, path);   // Platzhalter ('Unknown Artist' u. ä.) als leer behandeln
        var head = (meta.artist ? meta.artist + " – " : "") + (meta.title || "(?)");
        lyricsChain = { meta: meta, path: path, status: status, pos: pos, posTime: Date.now(), head: head,
                        tkey: [meta.artist, meta.title, meta.album, meta.length_ms].join("|") };
        lyricsContinueChain();
    }

    function lyricsFTagsCmd(path) {
        // Künstler/Titel/Album/Dauer direkt aus der Audiodatei (Fallback für Player,
        // die per MPRIS keine Metadaten melden); Antwort: FTAGS <base64(json)>
        return "python3 " + lyricsShellQuote(lyricsTagsScript()) + " tags " + lyricsShellQuote(path) + " 2>/dev/null";
    }

    // Kettenfortsetzung nach der Meta-Bestimmung: fehlen Künstler/Titel, erst die Datei-Tags
    // nachladen (einmalig pro Datei), dann lokale Lyrics lesen und entscheiden.
    function lyricsContinueChain() {
        var c = lyricsChain;
        if (!c) { lyricsBusy = false; return; }
        if (c.path && (!c.meta.artist || !c.meta.title || c.meta.title === Lyrics.fileStem(c.path))
                && lyricsFTagsCache[c.path] === undefined) {
            exec.connectSource(lyricsFTagsCmd(c.path) + " # FSN-LYRICS-FTAGS " + lyricsReq);
            return;
        }
        lyricsAfterMeta();
    }

    function lyricsAfterMeta() {
        var c = lyricsChain;
        if (!c) { lyricsBusy = false; return; }
        if (c.path && lyricsLocalCache[c.path] === undefined) {
            exec.connectSource(lyricsLocalCmd(c.path) + " # FSN-LYRICS-LOCAL " + lyricsReq);
            return;
        }
        lyricsChainDecision();
    }

    function lyricsApplyFTags(out) {
        var c = lyricsChain;
        if (!c || !c.path) { lyricsBusy = false; return; }
        var ft = null, lines = String(out).split("\n");
        for (var i = 0; i < lines.length; i++) {
            if (lines[i].indexOf("FTAGS ") === 0) {
                try { ft = JSON.parse(utf8FromBase64(lines[i].substring(6))); } catch (e) {}
                break;
            }
        }
        lyricsFTagsCache[c.path] = ft || {};   // auch leere Ergebnisse cachen (kein Dauer-Exec)
        var m = c.meta, stem = Lyrics.fileStem(c.path || "");
        if (ft) {
            // Leere Felder und Platzhalter ergänzen – vorhandene echte Angaben bleiben maßgeblich
            if (!m.artist && ft.artist) m.artist = ft.artist;
            if ((!m.title || m.title === stem) && ft.title) m.title = ft.title;
            if (!m.album && ft.album) m.album = ft.album;
            if (!m.length_ms && ft.length_ms) m.length_ms = ft.length_ms;
        }
        // Letzte Quelle: Dateiname als Titel (tag-lose Dateien ohne Muster)
        if (c.path && !m.title) m.title = stem;
        c.head = (m.artist ? m.artist + " – " : "") + (m.title || "(?)");
        c.tkey = [m.artist, m.title, m.album, m.length_ms].join("|");
        lyricsAfterMeta();
    }

    function lyricsApplyLocal(out) {
        var c = lyricsChain;
        if (!c || !c.path) { lyricsBusy = false; lyricsChain = null; return; }
        var lines = String(out).split("\n");
        var tags = null, sidecarB64 = null, i;
        for (i = 0; i < lines.length; i++) {
            if (lines[i].indexOf("TAGS ") === 0) {
                try { tags = JSON.parse(utf8FromBase64(lines[i].substring(5))); } catch (e) {}
            } else if (lines[i].indexOf("FILE ") === 0) {
                if (i + 1 < lines.length) sidecarB64 = lines[i + 1];
            }
        }
        var local = { text: null, synced: null, file: false, sidecar: false };
        if (tags && tags.text) {
            local.text = tags.text; local.synced = tags.synced; local.file = !!tags.file;
        } else if (sidecarB64) {
            try {
                var text = utf8FromBase64(sidecarB64);
                if (text.trim()) { local.text = text; local.synced = Lyrics.parseLrc(text); local.sidecar = true; }
            } catch (e) {}
        }
        lyricsLocalCache[c.path] = local;
        lyricsChainDecision();
    }

    function lyricsStartOnline(meta) {
        exec.connectSource(lyricsOnlineCmd(meta) + " # FSN-LYRICS-ONLINE " + lyricsReq);
    }

    function lyricsApplyOnline(out) {
        var c = lyricsChain;
        if (!c) { lyricsBusy = false; return; }
        var text = null, synced = null, words = null, ha = "", ht = "";
        try {
            // Antwort des Helfers: RESULT <base64(json)> mit {text, synced, words, ha, ht}
            var m = /^RESULT (.*)$/m.exec(out);
            var data = JSON.parse(utf8FromBase64(m ? m[1] : ""));
            if (data.text && String(data.text).trim()) {
                text = data.text;
                synced = data.synced || Lyrics.parseLrc(text);
                words = data.words || null;      // Wort-Zeitstempel (lyricsfile), optional
            }
            ha = data.ha || ""; ht = data.ht || "";   // Treffer-Künstler/Titel fuer Plausibilitaet
        } catch (e) {}
        lyricsOnlineCache[c.tkey] = { text: text, synced: synced, words: words, ha: ha, ht: ht };
        lyricsChainDecision();   // jetzt mit Cache-Eintrag erneut entscheiden
    }

    // Quellen-Kette: lokal (embedded/Sidecar) -> online; getimte Online-Treffer ersetzen
    // ungetimte lokale Texte. Baut die Anzeige und beendet die Kette.
    function lyricsChainDecision() {
        var c = lyricsChain;
        if (!c) { lyricsBusy = false; return; }
        var local = c.path ? lyricsLocalCache[c.path] : null;
        var text = null, synced = null, suffix = "", fileLyrics = false;
        if (local && local.text) {
            text = local.text; synced = local.synced; fileLyrics = local.file;
            suffix = local.sidecar ? " · " + i18n("file next to it") : " · " + i18n("embedded");
        }
        var online = Plasmoid.configuration.lyricsOnline;
        var embed = null;
        var localUntimed = !!text && !synced;
        var words = null;                    // Wort-Zeitstempel (nur aus dem Netz)
        var cached = lyricsOnlineCache[c.tkey];
        // einmal pro Titel suchen (auch bei lokalen getimten Lyrics: nur online gibt es
        // Wort-Zeitstempel); der Cache verhindert Wiederholungen, auch bei Leertreffern
        if (online && cached === undefined) {
            lyricsStartOnline(c.meta);       // Antwort setzt den Cache und entscheidet erneut
            return;                          // Kette läuft weiter
        }
        if (online && cached !== undefined) {
            var usable = !!cached.text && (
                !text                                        // lokal nichts: online nehmen
                || (cached.synced && !synced)                // ungetimt: getimt bevorzugen
                || (cached.synced && cached.words && cached.words.length
                    && Lyrics.lyricsMatch(cached.text, text)));   // gleicher Text: Wortdaten
            if (usable) {
                // Quelle nur dann als "online" kennzeichnen, wenn der Text wirklich von dort
                // kommt; bei eigenen getimten Datei-Lyrics werden nur die Wortzeiten geliehen.
                var replaced = !text || !synced;
                text = cached.text; synced = cached.synced; words = cached.words || null;
                if (replaced) suffix = " · " + i18n("online");
                if (c.path && (!fileLyrics || localUntimed))
                    embed = { path: c.path, text: text, mode: fileLyrics ? "upgrade" : "new",
                              ha: cached.ha || "", ht: cached.ht || "",
                              ma: c.meta.artist || "", mt: c.meta.title || "" };
            } else if (!text) {
                suffix = " · " + i18n("no lyrics");
            }
        } else if (!online && !text) {
            suffix = " · " + i18n("no lyrics (online access off)");
        }
        if (text && synced) suffix += " · " + (words && words.length ? i18n("word") : i18n("timed"));

        var head = c.head + suffix;
        var bg = Lyrics.highlightBg(lyricsColors[lyricsNoteId] || "#FFF59D");
        var disp, key;
        if (text) {
            disp = Lyrics.buildLyrics(head, text, synced, c.status, c.pos, bg, words);
            key = JSON.stringify([c.tkey, suffix, disp.offset, c.status, disp.word]);
            // Grundlage fuer die Zwischenablesung (Wortmarkierung zwischen den MPRIS-Proben)
            lyricsDisplay = { head: head, text: text, synced: synced, words: words || null, bg: bg,
                              status: c.status, posMs: c.pos, posTime: c.posTime || Date.now(),
                              tkey: c.tkey, suffix: suffix };
        } else {
            var rows = [];
            if (c.meta.album) rows.push(i18n("Album:") + " " + c.meta.album);
            if (c.meta.length_ms) {
                var ms = c.meta.length_ms;
                rows.push(i18n("Length:") + " " + Math.floor(ms / 60000) + ":" +
                          ("0" + Math.floor(ms / 1000) % 60).slice(-2) + " min");
            }
            if (c.path) rows.push(i18n("File:") + " " + c.path.replace(/^.*\//, ""));
            disp = Lyrics.buildInfo(head, i18n("No lyrics found (neither local nor online)."), rows);
            key = JSON.stringify([c.tkey, suffix, "info", rows]);
            lyricsDisplay = null;
        }
        lyricsFinishDisplay(disp, key, embed);
    }

    function lyricsFinishDisplay(disp, key, embed) {
        if (key !== lyricsLastKey) {
            lyricsLastKey = key;
            applyLyricsUpdate(lyricsNoteId, disp.html, disp.plain, disp.offset);
        }
        if (embed && Plasmoid.configuration.lyricsEmbed) {
            var info = embed.mode === "upgrade" ? { ha: embed.ha, ht: embed.ht, ma: embed.ma, mt: embed.mt } : null;
            exec.connectSource(lyricsEmbedCmd(embed.mode, embed.path, embed.text, info) +
                               " # FSN-LYRICS-EMBED " + lyricsReq + " " + utf8Base64(embed.path));
        }
        lyricsBusy = false;
        lyricsChain = null;
    }

    function lyricsApplyEmbed(source, out) {
        if (out.indexOf("ok") !== 0) return;
        var m = /FSN-LYRICS-EMBED \d+ (\S+)/.exec(source);
        if (m) {
            try { delete lyricsLocalCache[utf8FromBase64(m[1])]; } catch (e) {}
        }
        lyricsLastKey = "";   // nächster Tick liest frisch und zeigt "embedded · timed"
    }

    // ---- Notiz-interner Player (AudioPlayer.qml meldet direkt, kein MPRIS) ----
    // Gleiches Regelwerk wie der Slot internalPlayer im Python-Controller: Pause-/Stop-Meldungen
    // fremder URLs werden verworfen (mehrere Player-Instanzen in Notizen).
    function lyricsInternalPlayer(payload) {
        var d;
        try { d = JSON.parse(payload); } catch (e) { return; }
        var state = d.state || "stopped";
        var url = d.url || "";
        var cur = lyricsInternal;
        var next = null;
        if (state === "playing") {
            if (!Lyrics.isAudio(url, "")) return;   // nur eindeutiges Audio verarbeiten
            next = { url: url, pos_ms: d.pos || 0, state: "playing",
                     title: d.title || "", artist: d.artist || "", album: d.album || "", dur: d.dur || 0 };
        } else if (state === "paused") {
            if (!cur || cur.url !== url) return;                 // Pause eines anderen Players ignorieren
            next = { url: cur.url, pos_ms: d.pos || cur.pos_ms, state: "paused",
                     title: cur.title, artist: cur.artist, album: cur.album, dur: cur.dur };
        } else {
            if (!cur || (url && cur.url !== url)) return;         // Stop eines anderen Players ignorieren
            next = null;
        }
        lyricsInternal = next;
        if (!next) lyricsClearedOnStop = true;               // Stop: Notiz leeren statt Hinweis (Funktion bleibt aktiv)
        if (!lyricsNoteId || lyricsBusy) return;                 // laufende Kette arbeitet mit ihrem Stand weiter
        if (next && next.state === "playing") {
            lyricsInternalChain();                               // spielend: sofort anzeigen (Vorrang)
        } else if (!next) {
            lyricsLastKey = "";
            lyricsTick();                                        // Stop: MPRIS prüfen, sonst leer (s. lyricsClearedOnStop)
        } else {
            lyricsInternalChain();                               // Pause: Anzeige einfrieren (Statuswechsel)
        }
    }

    function lyricsInternalChain() {
        var it = lyricsInternal;
        if (!it || !lyricsNoteId) { lyricsTick(); return; }
        lyricsClearedOnStop = false;                             // wieder eine Quelle: normal anzeigen
        lyricsReq++;                                             // alte Antworten verwerfen
        lyricsBusy = true;
        lyricsBusySince = Date.now();
        var path = it.url.indexOf("file://") === 0 ? decodeURIComponent(it.url.replace(/^file:\/\//, "")) : null;
        var meta = Lyrics.cleanMeta({ title: it.title || (path ? Lyrics.fileStem(path) : ""),
                                       artist: it.artist || "", album: it.album || "", url: it.url,
                                       length_ms: it.dur || null }, path);
        lyricsChain = { meta: meta,
                        path: path, status: it.state === "playing" ? "Playing" : "Paused",
                        pos: it.pos_ms, posTime: Date.now(),
                        head: (meta.artist ? meta.artist + " – " : "") + (meta.title || "(?)"),
                        tkey: [meta.artist, meta.title, meta.album, meta.length_ms].join("|") };
        lyricsContinueChain();
    }

    // ---- Interface für NoteDialog.qml (gleich wie in der Qt-App) ----
    function lyricsToggle(noteId) {
        if (lyricsNoteId === noteId) { lyricsStop(noteId); return; }
        var i = indexOfId(noteId);
        if (i < 0) return;
        var old = lyricsNoteId;
        lyricsPrevSync[noteId] = notesModel.get(i).sync === true;
        lyricsColors[noteId] = String(notesModel.get(i).noteColor);
        lyricsNoteId = noteId;
        lyricsClearedOnStop = false;                                      // manuell aktiviert: Hinweis wieder zeigen
        updateNote(i, { sync: false });                                   // aktive Liedtext-Notiz niemals synchronisieren
        if (old) applyLyricsCleared(old);                                 // Wechsel leert die vorherige
        lyricsLastKey = "";
        lyricsReq++;                                                      // alte Antworten verwerfen
        lyricsBusy = false;
        lyricsChain = null;
        lyricsPoll.start();
        lyricsTick();
    }

    function lyricsStop(noteId) {
        if (lyricsNoteId !== noteId) return;
        lyricsClearedOnStop = false;
        lyricsPoll.stop();
        lyricsReq++;
        lyricsBusy = false;
        lyricsChain = null;
        lyricsLastKey = "";
        applyLyricsCleared(noteId);
        lyricsDisplay = null;   // Zwischenablesung einstellen
    }

    function lyricsSetColor(noteId, color) {
        lyricsColors[noteId] = String(color);
        if (noteId === lyricsNoteId) { lyricsLastKey = ""; lyricsTick(); }
    }

    function applyLyricsUpdate(noteId, html, plain, lineOffset) {
        if (noteId !== lyricsNoteId) return;
        var i = indexOfId(noteId);
        if (i < 0) { lyricsStop(noteId); return; }                     // Notiz gelöscht -> Funktion stoppen
        // Nur ins Modell schreiben, OHNE updateNote: Liedtext ist flüchtig (wird leer gespeichert,
        // nie synchronisiert) und darf weder saveNow noch einen Sync auslösen – sonst läuft bei
        // aktivierter Anzeige ständig ein Abgleich, der u. a. laufende interne Player zerstört.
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

    // Nach einem Neustart: gemerkte Liedtext-Notiz wieder aktivieren (Aufruf aus importNotes,
    // denn die Notizen werden asynchron aus der Sicherung nachgeladen)
    function lyricsRestore() {
        if (lyricsNoteId !== "") return;
        var id = String(Plasmoid.configuration.lyricsNote || "");
        if (id === "") return;
        if (notesModel.count === 0) return;                 // Notizen noch nicht geladen
        var i = indexOfId(id);
        if (i < 0 || String(notesModel.get(i).text || "") !== "") { Plasmoid.configuration.lyricsNote = ""; return; }
        lyricsPrevSync[id] = notesModel.get(i).sync === true;
        lyricsColors[id] = String(notesModel.get(i).noteColor);
        lyricsNoteId = id;
        updateNote(i, { sync: false });
        lyricsLastKey = "";
        lyricsPoll.start();
        lyricsTick();
    }
    // FSN-PLASMOID-LYRICS-END

    function syncNow(manual) {
        if (!loaded || backupRestorePending || restoreFailed)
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
            if (o.src !== "local")
                continue;                                  // Listen-Container ausschließlich über list_sync.py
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
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # FSN-SYNC " + execCounter);
        syncWatchdog.restart();
    }

    // Schnellabfrage: fragt nur den Ordner-ETag auf dem Server ab; hat sich dort etwas geändert, folgt gleich ein Abgleich.
    // So erscheinen Änderungen vom anderen Rechner nach wenigen Sekunden, ohne ständig alles abzugleichen.
    property bool probeBusy: false
    function probeNow() {
        if (!loaded || backupRestorePending || restoreFailed || !syncOn || syncBusy || probeBusy)
            return;
        probeBusy = true;
        probeWatchdog.restart();
        var payload = { probe: true, cfg: payloadCfg() };
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/nc_sync.py")).replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("printf %s '" + asciiBase64(payload) + "' | python3 \"" + script
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # FSN-SYNC-PROBE " + execCounter);
    }

    function applyProbe(out) {
        probeWatchdog.stop();
        probeBusy = false;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }
        if (res && res.ok && res.changed && !syncBusy)
            syncNow(false);
    }

    function applySync(out) {
        syncWatchdog.stop();
        syncBusy = false;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }      // Antwort ist reines ASCII (\uXXXX)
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
            if (i < 0 || notesModel.get(i).src !== "local")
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
                nx: pos, ny: pos, nw: Plasmoid.configuration.defaultWidth, nh: Plasmoid.configuration.defaultHeight,
                fontSize: a.fs || 15, pinned: false, alwaysTop: false, sync: true, notesFlag: true,
                src: "local", listPath: "", listFolderKey: "", listTabs: ""
            });
            changed = true;
        }
        for (k = 0; k < res.removed.length; ++k) {
            var r = indexOfId(res.removed[k]);
            if (r >= 0 && notesModel.get(r).src === "local" && noteKey(notesModel.get(r)) === syncSnap[res.removed[k]]) {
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
        interval: Math.max(1, Plasmoid.configuration.syncInterval) * 60000
        running: root.syncOn && root.loaded && Plasmoid.configuration.syncInterval > 0
        repeat: true
        triggeredOnStart: false
        onTriggered: root.syncNow(false)
    }
    Timer {                                  // Schnellabfrage auf Änderungen vom anderen Rechner (nur wenn ein Intervall eingestellt ist)
        interval: 20000
        running: root.syncOn && root.loaded && Plasmoid.configuration.syncInterval > 0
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

    // ---- Getrennter Abgleich der Listen-Dateien (.txt/.md/.lst) ----
    function listSyncNow(manual) {
        if (!loaded || !listSnapshotComplete || backupRestorePending || restoreFailed)
            return;
        if (listSyncBusy) {
            listAgain = true;
            return;
        }
        if (!listSyncOn) {
            if (manual)
                setListStatus("config", "");
            return;
        }
        ensureListContainer(currentListFolderKey());
        listSyncBusy = true;
        listDirty = false;                          // dieser Snapshot enthält alle bisherigen Änderungen
        setListStatus("running", "");
        var arr = [], snap = {}, folderKey = currentListFolderKey();
        listPayloadFolderKey = folderKey;
        for (var i = 0; i < listFilesModel.count; ++i) {
            var o = listFilesModel.get(i);
            if (isLocalListKey(o.folderKey))
                continue;                           // Tabs des lokalen Kanals gehören nicht in den Nextcloud-Payload
            // Kein Raw-String-Filter: Der Backend-State schluesselt kanonisch über dav.base und
            // erkennt echten Ordnerwechsel per reset. So führen /ShoppingLists/ oder eine
            // URL mit abschliessendem Slash nicht zu einem leeren, löschenden Payload.
            arr.push({ id: o.noteId, path: o.path || "", text: o.text });
            snap[o.noteId] = listNoteKey(o);
        }
        listSnap = snap;
        var payload = { cfg: listPayloadCfg(), notes: arr, complete: true, ack: listAck, deleted: listDeleted,
                        create: listCreate, rename: listRename };
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/list_sync.py")).replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("printf %s '" + asciiBase64(payload) + "' | python3 \"" + script
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # FSN-LIST-SYNC " + execCounter);
        // Benutzeraktionen niemals von Timer-Wiederholungen automatisch erneut ausführen lassen.
        listCreate = null;
        listRename = null;
        listWatchdog.restart();                     // Acks/Löschungen bleiben persistent bis zur ausdrücklichen Annahme
    }

    function listProbeNow() {
        if (!loaded || !listSnapshotComplete || backupRestorePending || restoreFailed || !listSyncOn || listSyncBusy || listProbeBusy)
            return;
        listProbeBusy = true;
        listProbeWatchdog.restart();
        var payload = { probe: true, cfg: listPayloadCfg() };
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/list_sync.py")).replace(/^file:\/\//, ""));
        execCounter++;
        exec.connectSource("printf %s '" + asciiBase64(payload) + "' | python3 \"" + script
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # FSN-LIST-PROBE " + execCounter);
    }
    property bool listProbeBusy: false

    function applyListProbe(out) {
        listProbeWatchdog.stop();
        listProbeBusy = false;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }
        if (res && !res.ok)
            setListStatus(res.error || "error", res.detail || "");
        else if (res && res.changed && !listSyncBusy)
            listSyncNow(false);
    }

    function appendListFile(a, folderKey) {
        if (indexOfListFile(a.id) >= 0)
            return false;
        listFilesModel.append({ noteId: a.id, path: a.path, text: a.text, baseHash: a.baseHash || "",
                                folderKey: folderKey || currentListFolderKey() });
        return true;
    }

    function validListTabName(name) {
        var n = String(name || "").trim();
        return n !== "" && n === String(name || "") && !/[\\\/]/.test(n)
                && /\.(txt|md|lst)$/i.test(n) && !/[\u0000-\u001f]/.test(n);
    }
    function listActionReady(folderKey) {
        if (isLocalListKey(folderKey))
            return localListSyncOn && loaded && listSnapshotComplete && !backupRestorePending && !restoreFailed
                    && !localBusy && !localScanBusy && !localPendingAction
                    && folderKey === currentLocalListFolderKey();
        return listSyncOn && loaded && listSnapshotComplete && !backupRestorePending && !restoreFailed
                && !listSyncBusy && !applyingListSync && !listCreate && !listRename
                && folderKey === currentListFolderKey();
    }
    function createListTab(folderKey, name) {
        if (isLocalListKey(folderKey))
            return localCreateTab(folderKey, name);
        if (!listActionReady(folderKey) || !validListTabName(name))
            return false;                            // bei Busy/Restore/Ordnerwechsel bewusst nicht deferred
        ensureListContainer(folderKey);
        listCreate = { folderKey: folderKey, path: String(name), text: "" };
        listSyncNow(true);
        return true;
    }
    function renameListTab(folderKey, noteId, name) {
        if (isLocalListKey(folderKey))
            return localRenameTab(folderKey, noteId, name);
        var i = indexOfListFile(noteId, folderKey);
        if (!listActionReady(folderKey) || i < 0 || !validListTabName(name))
            return false;
        listRename = { folderKey: folderKey, id: noteId, path: String(name), text: listFilesModel.get(i).text };
        listSyncNow(true);
        return true;
    }
    function updateListFile(folderKey, noteId, props) {
        var i = indexOfListFile(noteId, folderKey);
        if (i < 0)
            return;
        if (isLocalListKey(folderKey)) {
            var changedText = props.text !== undefined && String(props.text) !== String(listFilesModel.get(i).text || "");
            var changedPath = props.path !== undefined && String(props.path) !== String(listFilesModel.get(i).path || "");
            for (var k in props)
                listFilesModel.setProperty(i, k, props[k]);
            if (changedText || changedPath) {
                localDirty[noteId] = true;           // nur echte Änderungen: syncNote() meldet auch Unverändertes
                localWriteTimer.restart();
            }
            saveTimer.restart();
            return;
        }
        var o = listFilesModel.get(i);
        if (!applyingListSync && (props.text !== undefined || props.path !== undefined)) {
            listDirty = true;
            markListAck(noteId, "edited", props.text !== undefined ? props.text : o.text,
                        props.path !== undefined ? props.path : o.path);
            if (listDeleted.indexOf(noteId) >= 0) {
                listDeleted = listDeleted.filter(function (id) { return id !== noteId; });
                saveListDeleted();                  // Bearbeiten eines Konflikt-Tabs zieht die Löschabsicht zurück
            }
        }
        for (var k in props)
            listFilesModel.setProperty(i, k, props[k]);
        saveTimer.restart();
    }
    function clearListFile(folderKey, noteId) {
        updateListFile(folderKey, noteId, { text: "" });
        refreshListContainer(folderKey);             // sofort auch tabModel aktualisieren, kein alter Text beim Tab-Wechsel
    }
    function removeListFile(folderKey, noteId) {
        if (isLocalListKey(folderKey))
            return localRemoveTab(folderKey, noteId);
        if (indexOfListFile(noteId, folderKey) < 0)
            return;
        Qt.callLater(function () {                  // ID festhalten: der Index kann sich bis dahin ändern
            var current = indexOfListFile(noteId, folderKey);
            if (current < 0)
                return;
            var o = listFilesModel.get(current), confirmed = listDeleted.indexOf(noteId) >= 0;
            listDirty = true;
            markListAck(noteId, confirmed ? "deleted_confirmed" : "deleted", o.text, o.path);
            if (!confirmed) {
                listDeleted.push(noteId);
                saveListDeleted();
            }
            listFilesModel.remove(current);
            allowEmptyBackup = true;                 // auch der letzte Tab darf beim nächsten Start nicht aus notes.json wiedererscheinen
            saveNow();
        });
    }

    function recordListAck(res) {
        var accepted = res.error === "state" ? [] : (res.acceptedAck || []), ack = [];
        for (var old = 0; old < listAck.length; ++old)
            if (accepted.indexOf(listAck[old].op) < 0)
                ack.push(listAck[old]);             // Fehler/Timeout: alte Bestätigung nicht verwerfen
        var items = (res.updated || []).concat(res.added || []);
        for (var k = 0; k < items.length; ++k) {
            var a = items[k];
            if (!a.op)
                continue;
            var i = indexOfListFile(a.id);
            if (i < 0 && a.oldId)
                i = indexOfListFile(a.oldId);
            var applied = false;
            if (i >= 0) {
                var o = listFilesModel.get(i);
                applied = o.noteId === a.id && o.text === a.text && (o.path || "") === a.path;
            }
            var deleted = listDeleted.indexOf(a.id) >= 0 || (a.oldId && listDeleted.indexOf(a.oldId) >= 0);
            if (deleted && a.oldId && listDeleted.indexOf(a.id) < 0) {
                listDeleted.push(a.id);              // Löschabsicht bei Identitätswechsel auf beide IDs ausdehnen
                saveListDeleted();
            }
            ack.push({ op: a.op, id: a.id, oldId: a.oldId || "", text: a.text, path: a.path,
                       status: deleted ? "failed_deleted" : (applied ? "applied" : "failed") });
        }
        var removed = res.removed || [];
        for (var r = 0; r < removed.length; ++r) {
            var item = removed[r], id = typeof item === "string" ? item : item.id;
            var op = typeof item === "string" ? "" : (item.op || "");
            if (op)
                ack.push({ op: op, id: id, status: indexOfListFile(id) >= 0 ? "failed" : "applied" });
        }
        listAck = ack;
        saveListAck();
        var acceptedDeleted = res.error === "state" ? [] : (res.acceptedDeleted || []);
        if (acceptedDeleted.length) {
            listDeleted = listDeleted.filter(function (id) { return acceptedDeleted.indexOf(id) < 0; });
            saveListDeleted();
        }
    }

    function applyListSync(out) {
        listWatchdog.stop();
        listSyncBusy = false;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }
        if (!res) {
            setListStatus("noscript", "");
            return;
        }
        applyingListSync = true;
        var changed = false, k;
        if (res.reset) {                            // Server/Ordner gewechselt: alte Zuordnung nur lokal lösen
            listFilesModel.clear();
            for (k = notesModel.count - 1; k >= 0; --k)
                if (notesModel.get(k).src === "nc-list-folder") {
                    notesModel.remove(k);
                    changed = true;
                }
        }
        var updated = res.updated || [], added = res.added || [], removed = res.removed || [];
        for (k = 0; k < updated.length; ++k) {
            var u = updated[k], i = u.oldId ? indexOfListFile(u.oldId) : -1;
            if (i < 0)
                i = indexOfListFile(u.id);
            if (i < 0) {
                if (u.oldId && (u.deleteConflict === true || (listDeleted.indexOf(u.oldId) < 0 && listDeleted.indexOf(u.id) < 0)) && appendListFile(u, listPayloadFolderKey || currentListFolderKey()))
                    changed = true;                 // nur ausdrückliche Delete-Konflikte gegen die Löschabsicht anzeigen
                continue;
            }
            var snapId = u.oldId || u.id, expected = listSnap[snapId];
            if (expected === undefined && u.oldId)
                expected = listSnap[u.id];
            if (listNoteKey(listFilesModel.get(i)) !== expected)
                continue;                           // währenddessen lokal bearbeitet: nächster Durchgang führt zusammen
            var folderKey = listFilesModel.get(i).folderKey;
            listFilesModel.setProperty(i, "noteId", u.id);
            listFilesModel.setProperty(i, "text", u.text);
            listFilesModel.setProperty(i, "path", u.path);
            refreshListContainer(folderKey);
            root.externalNote(u.id, "", u.text);
            changed = true;
        }
        for (k = 0; k < added.length; ++k)
            if (appendListFile(added[k], listPayloadFolderKey || currentListFolderKey()))
                changed = true;
        for (k = 0; k < removed.length; ++k) {
            var item = removed[k], rid = typeof item === "string" ? item : item.id;
            var r = indexOfListFile(rid);
            if (r >= 0 && listNoteKey(listFilesModel.get(r)) === listSnap[rid]) {
                var removedFolder = listFilesModel.get(r).folderKey;
                listFilesModel.remove(r);
                refreshListContainer(removedFolder);
                changed = true;
            }
        }
        if (syncListContainers())
            changed = true;
        if (changed) {
            if (notesModel.count === 0)
                allowEmptyBackup = true;
            notesModel.countPinned();
            saveNow();
        }
        applyingListSync = false;
        recordListAck(res);
        var st = res.stats || {};
        var detail = (st.up || 0) + "," + (st.down || 0) + "," + (st.removed || 0) + "," + (st.conflicts || 0) + "," + (st.skipped || 0);
        if (res.warnings && res.warnings.length)
            detail += ";" + res.warnings.slice(0, 3).join(";");
        if (!res.ok)
            setListStatus(res.error || "error", res.detail || detail);
        else
            setListStatus(res.retry ? "retry" : "ok", detail);
        if (listAgain || res.retry || !res.ok) {
            listAgain = false;
            listRetry.restart();
        }
    }

    // ---- Lokaler Listen-Ordner: Maschinerie (parallel zum Nextcloud-Kanal, schlanker: kein Ack-Protokoll) ----
    property var localWriteSnap: ({})              // Textstand der dirty Tabs beim Absenden (Race-Schutz)
    property var localScanSnap: ({})
    property var localPendingDelete: null           // Löschauftrag, der auf ein freies Kommando wartet

    function localSend(payload, marker) {
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/local_lists.py")).replace(/^file:\/\//, ""));
        execCounter++;
        localWatchdog.restart();
        exec.connectSource("printf %s '" + asciiBase64(payload) + "' | python3 \"" + script
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # " + marker + " " + execCounter);
    }

    function localSyncNow(manual) {
        if (!loaded || !listSnapshotComplete || backupRestorePending || restoreFailed)
            return;
        if (!localListSyncOn) {
            if (manual)
                setLocalStatus("config", "");
            return;
        }
        if (localBusy || localScanBusy || localPendingAction || localPendingDelete)
            return;                               // ausstehendes Löschen zuerst: sonst taucht die Datei im Scan wieder auf
        var folderKey = currentLocalListFolderKey();
        if (!localFolderMissing)
            ensureListContainer(folderKey);         // bei fehlendem Ordner kein Fenster vorweg anlegen
        localScanBusy = true;
        localPayloadFolderKey = folderKey;
        setLocalStatus("running", "");
        var arr = [], snap = {};
        for (var i = 0; i < listFilesModel.count; ++i) {
            var o = listFilesModel.get(i);
            if (o.folderKey !== folderKey)
                continue;
            arr.push({ id: o.noteId, path: o.path || "", text: o.text, dirty: localDirty[o.noteId] === true });
            if (localDirty[o.noteId])
                snap[o.noteId] = o.text;
        }
        localScanSnap = snap;
        localSend({ cmd: "scan", complete: true, cfg: localFolderCfg(), notes: arr }, "FSN-LOCAL-SCAN");
    }

    function applyLocalScan(out) {
        localWatchdog.stop();
        localScanBusy = false;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }
        if (!res) {
            setLocalStatus("noscript", "");
            return;
        }
        if (!res.ok) {
            if ((res.error || "") === "folder_missing") {
                // Ordner geloescht/nicht verfuegbar: Disk hat Vorrang – Tabs UND Fenster des
                // Kanals entfernen (Backend-State ist verfallen; ein wiederkehrender Ordner
                // wird mit Fenster neu eingelesen). syncListContainers entfernt das Fenster,
                // solange localFolderMissing steht.
                localFolderMissing = true;
                var fk = localPayloadFolderKey || currentLocalListFolderKey();
                var removedAny = false;
                for (var r = listFilesModel.count - 1; r >= 0; --r) {
                    var row = listFilesModel.get(r);
                    if (row.folderKey === fk) {
                        delete localDirty[row.noteId];
                        listFilesModel.remove(r);
                        removedAny = true;
                    }
                }
                if (syncListContainers())
                    removedAny = true;
                if (removedAny) {
                    if (notesModel.count === 0)
                        allowEmptyBackup = true;
                    notesModel.countPinned();
                    saveNow();
                }
            }
            setLocalStatus(res.error || "error", res.detail || "");
            return;
        }
        var folderKey = localPayloadFolderKey || currentLocalListFolderKey();
        localFolderMissing = false;                 // Ordner wieder erreichbar: Fenster darf wieder bestehen
        var hashes = {};
        for (var f = 0; f < (res.files || []).length; ++f)
            hashes[res.files[f].id] = res.files[f].baseHash;
        var changed = false, k, i;
        for (i = 0; i < listFilesModel.count; ++i) {   // Base-Hashes nachführen (Vorbedingung fürs Durchschreiben)
            var o = listFilesModel.get(i);
            if (o.folderKey === folderKey && hashes[o.noteId] !== undefined && o.baseHash !== hashes[o.noteId]) {
                listFilesModel.setProperty(i, "baseHash", hashes[o.noteId]);
                changed = true;
            }
        }
        var updated = res.updated || [];
        for (k = 0; k < updated.length; ++k) {
            var u = updated[k];
            i = indexOfListFile(u.id, folderKey);
            if (i < 0 || localDirty[u.id])
                continue;                          // währenddessen lokal bearbeitet: nächster Schreiblauf führt zusammen
            listFilesModel.setProperty(i, "text", u.text);
            listFilesModel.setProperty(i, "path", u.path);
            refreshListContainer(folderKey);
            root.externalNote(u.id, "", u.text);
            changed = true;
        }
        var written = res.written || [];
        for (k = 0; k < written.length; ++k) {
            i = indexOfListFile(written[k], folderKey);
            if (i >= 0 && (localScanSnap[written[k]] === undefined
                           || listFilesModel.get(i).text === localScanSnap[written[k]]))
                delete localDirty[written[k]];      // Backend hat durchgeschrieben; nur bei unverändertem Text
        }
        var added = res.added || [];
        for (k = 0; k < added.length; ++k) {
            var a = added[k];
            a.baseHash = hashes[a.id] || "";
            if (appendListFile(a, folderKey))
                changed = true;
        }
        var removed = res.removed || [];
        for (k = 0; k < removed.length; ++k) {
            var rid = typeof removed[k] === "string" ? removed[k] : removed[k].id;
            i = indexOfListFile(rid, folderKey);
            if (i >= 0 && !localDirty[rid]) {
                listFilesModel.remove(i);
                delete localDirty[rid];
                refreshListContainer(folderKey);
                changed = true;
            }
        }
        if (syncListContainers())
            changed = true;
        if (changed) {
            if (notesModel.count === 0)
                allowEmptyBackup = true;
            notesModel.countPinned();
            saveNow();
        }
        var st = res.stats || {};
        var detail = (st.up || 0) + "," + (st.down || 0) + "," + (st.removed || 0) + "," + (st.conflicts || 0);
        if (res.warnings && res.warnings.length)
            detail += ";" + res.warnings.slice(0, 3).join(";");
        setLocalStatus("ok", detail);
    }

    function localWriteNow() {
        if (!localListSyncOn || localBusy || localScanBusy || localPendingAction || localPendingDelete
                || !loaded || !listSnapshotComplete || backupRestorePending || restoreFailed)
            return;
        var folderKey = currentLocalListFolderKey(), files = [], snap = {};
        for (var i = 0; i < listFilesModel.count; ++i) {
            var o = listFilesModel.get(i);
            if (o.folderKey !== folderKey || !localDirty[o.noteId])
                continue;
            files.push({ id: o.noteId, path: o.path, text: o.text, baseHash: o.baseHash || "" });
            snap[o.noteId] = o.text;
        }
        if (files.length === 0)
            return;
        localBusy = true;
        localWriteSnap = snap;
        localSend({ cmd: "write", cfg: localFolderCfg(), files: files }, "FSN-LOCAL-WRITE");
    }

    function applyLocalWrite(out) {
        localWatchdog.stop();
        localBusy = false;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }
        if (!res || !res.ok) {
            setLocalStatus(res && res.error ? (res.error || "error") : "noscript", res ? (res.detail || "") : "");
            return;                              // dirty bleibt: Scan oder nächster Schreiblauf versucht es erneut
        }
        var folderKey = currentLocalListFolderKey();
        var written = res.written || [];
        for (var k = 0; k < written.length; ++k) {
            var w = written[k], i = indexOfListFile(w.id, folderKey);
            if (localPendingDelete && localPendingDelete.id === w.id)
                localPendingDelete.baseHash = w.hash;   // eigener Schreiblauf: Lösch-Vorbedingung nachführen
            if (i < 0)
                continue;
            listFilesModel.setProperty(i, "baseHash", w.hash);
            if (localWriteSnap[w.id] === undefined || listFilesModel.get(i).text === localWriteSnap[w.id])
                delete localDirty[w.id];         // währenddessen bearbeitet: dirty bleibt, Timer läuft bereits
        }
        var conflicts = res.conflicts || [];
        if (conflicts.length)
            setLocalStatus("conflict", conflicts[0].path || "");   // nächster Scan führt zusammen (merge3)
    }

    function localCreateTab(folderKey, name) {
        if (!listActionReady(folderKey) || !validListTabName(name))
            return false;
        ensureListContainer(folderKey);
        localPendingAction = { cmd: "create", folderKey: folderKey, path: String(name) };
        localBusy = true;
        localSend({ cmd: "create", cfg: localFolderCfg(), path: String(name), text: "" }, "FSN-LOCAL-ACTION");
        return true;
    }

    function localRenameTab(folderKey, noteId, name) {
        var i = indexOfListFile(noteId, folderKey);
        if (!listActionReady(folderKey) || i < 0 || !validListTabName(name))
            return false;
        var o = listFilesModel.get(i);
        localPendingAction = { cmd: "rename", folderKey: folderKey, id: noteId, from: o.path, to: String(name) };
        localBusy = true;
        localSend({ cmd: "rename", cfg: localFolderCfg(), id: noteId, from: o.path, to: String(name),
                    text: o.text, baseHash: o.baseHash || "" }, "FSN-LOCAL-ACTION");
        return true;
    }

    function localRemoveTab(folderKey, noteId) {
        var i = indexOfListFile(noteId, folderKey);
        if (i < 0)
            return;
        var o = listFilesModel.get(i);
        // ListModel-Objekte werden durch remove ungültig: Löschdaten vorher kopieren.
        var path = String(o.path || ""), baseHash = String(o.baseHash || "");
        listFilesModel.remove(i);                 // Tab sofort aus dem Fenster nehmen (wie Nextcloud-Kanal)
        delete localDirty[noteId];
        refreshListContainer(folderKey);
        allowEmptyBackup = true;
        saveNow();
        if (!localListSyncOn)
            return;                               // Kanal aus: nur aus dem Fenster nehmen, die Datei bleibt bestehen
        localPendingDelete = { folderKey: folderKey, id: noteId, path: path, baseHash: baseHash };
        flushLocalDelete();
    }

    function flushLocalDelete() {
        if (!localPendingDelete || localBusy || localScanBusy || localPendingAction)
            return;                               // Retry-Timer übernimmt, sobald ein Kommando frei ist
        var d = localPendingDelete;
        localPendingDelete = null;
        localPendingAction = { cmd: "delete", folderKey: d.folderKey, id: d.id, path: d.path };
        localBusy = true;
        localSend({ cmd: "delete", cfg: localFolderCfg(), id: d.id, path: d.path, baseHash: d.baseHash }, "FSN-LOCAL-ACTION");
    }

    function applyLocalAction(out) {
        localWatchdog.stop();
        localBusy = false;
        var act = localPendingAction;
        localPendingAction = null;
        var res = null;
        try { res = JSON.parse(utf8FromBase64(out)); } catch (e) { res = null; }
        if (!res || !res.ok) {
            setLocalStatus(res && res.error ? (res.error || "error") : "noscript", res ? (res.detail || "") : "");
            if (act && act.cmd === "delete")
                localSyncNow(false);             // Datei blieb bestehen: Fensterstand angleichen (Tab taucht wieder auf)
            return;
        }
        var folderKey = act ? act.folderKey : currentLocalListFolderKey();
        if (act && act.cmd === "create") {
            if (appendListFile({ id: res.id, path: res.path, text: res.text, baseHash: res.hash }, folderKey)) {
                refreshListContainer(folderKey);
                syncListContainers();
                saveNow();
            }
        } else if (act && act.cmd === "rename") {
            if (localPendingDelete && localPendingDelete.id === act.id) {
                localPendingDelete.path = res.path;       // eigener Rename: Ziel für das wartende Löschen übernehmen
                localPendingDelete.baseHash = res.hash;
            }
            var i = indexOfListFile(act.id, folderKey);
            if (i >= 0) {
                listFilesModel.setProperty(i, "path", res.path);
                listFilesModel.setProperty(i, "baseHash", res.hash);
                refreshListContainer(folderKey);
                saveNow();
            }
        }
        setLocalStatus("ok", "");
    }

    Timer { id: localWriteTimer; interval: 2500; repeat: false; onTriggered: root.localWriteNow() }
    Timer {
        interval: 20000
        running: root.localListSyncOn && root.loaded && root.listSnapshotComplete && Plasmoid.configuration.syncInterval > 0
        repeat: true
        onTriggered: root.localSyncNow(false)
    }
    Timer {
        interval: Math.max(1, Plasmoid.configuration.syncInterval) * 60000
        running: root.localListSyncOn && root.loaded && root.listSnapshotComplete && Plasmoid.configuration.syncInterval > 0
        repeat: true
        triggeredOnStart: false
        onTriggered: root.localSyncNow(false)
    }
    Timer {
        id: localWatchdog
        interval: 60000
        onTriggered: { root.localBusy = false; root.localScanBusy = false; root.localPendingAction = null; root.setLocalStatus("timeout", ""); }
    }
    Timer { id: localDeleteRetry; interval: 1500; repeat: true; running: root.localPendingDelete !== null; onTriggered: root.flushLocalDelete() }

    Timer { id: listRetry; interval: 15000; onTriggered: root.listSyncNow(false) }
    Timer { id: listSyncSoon; interval: 45000; onTriggered: root.listSyncNow(false) }
    Timer {
        interval: Math.max(1, Plasmoid.configuration.syncInterval) * 60000
        running: root.listSyncOn && root.loaded && root.listSnapshotComplete && Plasmoid.configuration.syncInterval > 0
        repeat: true
        triggeredOnStart: false
        onTriggered: root.listSyncNow(false)
    }
    Timer {
        interval: 20000
        running: root.listSyncOn && root.loaded && root.listSnapshotComplete && Plasmoid.configuration.syncInterval > 0
        repeat: true
        onTriggered: root.listProbeNow()
    }
    Timer { id: listProbeWatchdog; interval: 60000; onTriggered: root.listProbeBusy = false }
    Timer {
        interval: 20000
        running: root.listSyncOn && root.loaded && root.listSnapshotComplete
        onTriggered: root.listSyncNow(false)
    }
    Timer {
        id: listWatchdog
        interval: 300000
        onTriggered: { root.listSyncBusy = false; root.setListStatus("timeout", ""); }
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
            nx: nx, ny: ny, nw: Plasmoid.configuration.defaultWidth, nh: Plasmoid.configuration.defaultHeight, fontSize: 15,
            pinned: Plasmoid.configuration.pinNew, alwaysTop: false, sync: false, notesFlag: true,
            src: "local", listPath: "", listFolderKey: "", listTabs: ""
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
        if (i < 0 || i >= notesModel.count)
            return;
        var noteId = notesModel.get(i).noteId;       // Index kann bis callLater neu belegt sein
        if (isListSrc(notesModel.get(i).src))
            return;                                  // Ordnerfenster werden über ihre einzelnen Tabs geschlossen
        Qt.callLater(function () {
            var current = indexOfId(noteId);
            if (current < 0)
                return;
            notesModel.remove(current);
            if (root.gnomeMenu && notesModel.count === 0)
                addNote();                       // ohne Tray muss immer eine Notiz mit Anwendungsmenü erreichbar bleiben
            allowEmptyBackup = true;
            saveNow();
        });
    }

    // Fensterpositionen per KWin-Skript auslesen und speichern
    function readPositions() {
        if (!loaded || notesModel.count === 0)
            return;
        var url = Qt.resolvedUrl("../scripts/read_positions.sh").toString();
        var path = decodeURIComponent(url.replace(/^file:\/\//, ""));
        // gepinnte Notizen: Sollposition mitgeben, das KWin-Skript setzt sie bei Bedarf zurück
        var pins = [];
        for (var i = 0; i < notesModel.count; ++i) {
            var n = notesModel.get(i);
            if (n.pinned)
                pins.push(n.noteId + "," + Math.round(n.nx) + "," + Math.round(n.ny));
        }
        execCounter++;
        exec.connectSource("sh '" + path.replace(/'/g, "'\\''") + "' '" + pins.join(";").replace(/[^a-z0-9,;-]/g, "") + "' # " + execCounter);
    }

    // Pinnen erst nach dem Lesen der aktuellen Position, damit die Notiz dort bleibt, wo sie liegt
    property var pendingPins: []
    function pinNote(id) {
        pendingPins.push(id);
        readPositions();
        pendingPinTimer.restart();      // Rückfall, falls das Lesen nicht antwortet
    }
    UpdateNotifier { id: updater; appVersion: root.appVersion }   // nur Plasmoid (make_qt entfernt die Zeile)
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
    readonly property bool asyncPositions: true      // true: Lesen per KWin-Skript dauert (Qt-Version: false)
    property bool hidePending: false
    Timer { id: hideTimer; interval: 3000; onTriggered: root.finishHide() }
    function finishHide() {
        if (!hidePending)
            return;
        hidePending = false;
        hideTimer.stop();
        root.notesVisible = false;
        Plasmoid.configuration.notesVisible = false;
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
        Plasmoid.configuration.notesVisible = v;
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
            var o = notesModel.get(i), container = isListSrc(o.src);
            arr.push({
                id: o.noteId, text: container || o.noteId === root.lyricsNoteId ? "" : o.text,
                html: container || o.noteId === root.lyricsNoteId ? "" : o.html, color: o.noteColor,
                x: o.nx, y: o.ny, w: o.nw, h: o.nh, fs: o.fontSize, pin: o.pinned, top: o.alwaysTop === true, sy: o.noteId === root.lyricsNoteId ? (root.lyricsPrevSync[o.noteId] === true) : (o.sync === true), sn: o.notesFlag !== false,
                src: container ? o.src : "local", lp: container ? (o.listPath || "") : "",
                lf: container ? (o.listFolderKey || "") : "", tabs: container ? listTabsJson(o.listFolderKey) : ""
            });
        }
        return JSON.stringify(arr);
    }

    function saveNow() {
        if (!loaded)
            return;
        if (backupRestorePending || restoreFailed) {
            saveAfterRestore = true;                 // niemals einen leeren/ungeretteten Zwischenstand über notes.json schreiben
            return;
        }
        syncListContainers();
        var json = snapshotJson();
        Plasmoid.configuration.notesData = json;
        Plasmoid.configuration.notesVisible = root.notesVisible;
        // Zusätzliche Sicherung außerhalb der Plasma-Konfiguration (überlebt Neuinstallation/Entfernen des Widgets).
        // Eine leere Liste überschreibt die Sicherung nur, wenn der Nutzer selbst alle Notizen gelöscht hat.
        if (notesModel.count > 0 || allowEmptyBackup)
            writeBackup(json);
        if (syncOn && !backupRestorePending && !restoreFailed && !applyingSync && !applyingListSync)
            syncSoon.restart();           // Änderung bald an Nextcloud melden
        if (listDirty && listSyncOn && !backupRestorePending && !restoreFailed && !applyingListSync && listSnapshotComplete)
            listSyncSoon.restart();       // Listen-Text getrennt und ebenfalls gesammelt melden
    }

    function openSettings() { var a = Plasmoid.internalAction("configure"); if (a) a.trigger(); }   // FSN-OPENSETTINGS (make_qt ersetzt die Zeile)

    // Base64 von Hand (UTF-8 <-> Base64), ohne Qt.btoa()/Qt.atob(): Die Qt-Funktionen behandeln
    // Zeichenketten je nach Qt-Version unterschiedlich (Latin-1 vs. UTF-8) – Nicht-ASCII-Inhalt
    // (Umlaute, ’, Emoji) wurde so doppelt kodiert bzw. beim Dekodieren mit URIError verworfen.
    // Diese Implementierung ist auf allen Qt-Versionen identisch.
    function utf8Base64(str) {
        var bytes = [];
        for (var i = 0; i < str.length; ++i) {
            var c = str.charCodeAt(i);
            if (c >= 0xD800 && c < 0xDC00 && i + 1 < str.length) {
                var d = str.charCodeAt(i + 1);
                if (d >= 0xDC00 && d < 0xE000) {
                    c = 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00);
                    i++;
                }
            }
            if (c < 0x80) {
                bytes.push(c);
            } else if (c < 0x800) {
                bytes.push(0xC0 | (c >> 6), 0x80 | (c & 63));
            } else if (c < 0x10000) {
                bytes.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
            } else {
                bytes.push(0xF0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
            }
        }
        var T = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var out = [];
        for (var j = 0; j < bytes.length; j += 3) {
            var n = (bytes[j] << 16) | ((bytes[j + 1] || 0) << 8) | (bytes[j + 2] || 0);
            out.push(T[(n >> 18) & 63] + T[(n >> 12) & 63] + (j + 1 < bytes.length ? T[(n >> 6) & 63] : "=") + (j + 2 < bytes.length ? T[n & 63] : "="));
        }
        return out.join("");
    }

    function utf8FromBase64(b64) {
        var T = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var s = String(b64).replace(/\s/g, "");
        var bytes = [];
        for (var i = 0; i < s.length; i += 4) {
            var c0 = T.indexOf(s[i]), c1 = T.indexOf(s[i + 1]);
            if (c0 < 0 || c1 < 0) break;
            var c2 = (i + 2 < s.length && s[i + 2] !== "=") ? T.indexOf(s[i + 2]) : 0;
            var c3 = (i + 3 < s.length && s[i + 3] !== "=") ? T.indexOf(s[i + 3]) : 0;
            if (c2 < 0 || c3 < 0) break;
            var n = (c0 << 18) | (c1 << 12) | (c2 << 6) | c3;
            bytes.push((n >> 16) & 255);
            if (i + 2 < s.length && s[i + 2] !== "=") bytes.push((n >> 8) & 255);
            if (i + 3 < s.length && s[i + 3] !== "=") bytes.push(n & 255);
        }
        var out = "", j = 0;
        while (j < bytes.length) {
            var b = bytes[j];
            if (b < 0x80) { out += String.fromCharCode(b); j += 1; }
            else if (b < 0xE0) { out += String.fromCharCode(((b & 31) << 6) | (bytes[j + 1] & 63)); j += 2; }
            else if (b < 0xF0) { out += String.fromCharCode(((b & 15) << 12) | ((bytes[j + 1] & 63) << 6) | (bytes[j + 2] & 63)); j += 3; }
            else {
                var cp = ((b & 7) << 18) | ((bytes[j + 1] & 63) << 12) | ((bytes[j + 2] & 63) << 6) | (bytes[j + 3] & 63);
                cp -= 0x10000;
                out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 1023));
                j += 4;
            }
        }
        return out;
    }

    // Sicherung: ~/.local/share/freenotes/notes.json (+ notes.json.prev = vorheriger Stand)
    function writeBackup(json) {
        execCounter++;
        exec.connectSource("mkdir -p \"$HOME/.local/share/freenotes\" && cd \"$HOME/.local/share/freenotes\" && "
            + "{ [ -f notes.json ] && cp -f notes.json notes.json.prev; "
            + "printf %s '" + utf8Base64(json) + "' | base64 -d > notes.json.tmp && mv -f notes.json.tmp notes.json; } "
            + "# FSN-WRITE " + execCounter);
    }

    function restoreBackup() {
        backupRestorePending = true;
        restoreFailed = false;
        listSnapshotComplete = false;
        execCounter++;
        exec.connectSource("cd \"$HOME/.local/share/freenotes\" 2>/dev/null && { "
            + "if [ -f notes.json ]; then base64 -w0 notes.json; "
            + "elif [ ! -f sync-state.json ] && [ ! -f list-sync-state.json ]; then printf FSN-FRESH-NO-STATE; "
            + "else printf FSN-RESTORE-ERROR; fi; } # FSN-RESTORE " + execCounter);
    }

    // Einstellungen zusätzlich außerhalb der Plasma-Konfiguration sichern: Legt Plasma das Widget beim Update/Neustart neu an
    // (z. B. im Systemabschnitt), wären sonst alle Einstellungen wieder auf Standard.
    readonly property var settingKeys: ["defaultWidth", "defaultHeight", "textColor", "colorIntensity", "paperTransparency", "syncEnabled", "syncUrl", "syncUser", "syncPassword", "syncFolder", "syncNotesApp", "syncNotesFolder", "syncListsEnabled", "syncListsFolder", "syncListsAck", "syncListsDeleted", "localListsEnabled", "localListsFolder", "localListsStatus", "syncInterval", "showShadow", "showCorner", "topModifier", "fileIcons", "pinNew", "showOnStart", "lyricsNote"]
    property bool freshInstance: false
    function writeSettings() {
        var o = {};
        for (var i = 0; i < settingKeys.length; ++i)
            if (settingKeys[i] !== "syncPassword")   // nicht über die Shell schreiben (Prozessliste), nc_sync.py ergänzt es lokal in settings.json
                o[settingKeys[i]] = Plasmoid.configuration[settingKeys[i]];
        execCounter++;
        // Merge statt Komplett-Überschreiben (scripts/write_settings.py): ein von nc_sync.py
        // ergänztes syncPassword und unbekannte Schlüssel bleiben in settings.json erhalten
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/write_settings.py")).replace(/^file:\/\//, ""));
        exec.connectSource("python3 '" + script.replace(/'/g, "'\\''") + "' \"$HOME/.local/share/freenotes/settings.json\" '"
            + utf8Base64(JSON.stringify(o)) + "' # FSN-WRITE " + execCounter);
    }
    function restoreSettings() {
        execCounter++;
        exec.connectSource("base64 -w0 \"$HOME/.local/share/freenotes/settings.json\" 2>/dev/null # FSN-RESTORESET " + execCounter);
    }
    function applySettings(out) {
        var o = null;
        try { o = JSON.parse(utf8FromBase64(out)); } catch (e) { o = null; }
        if (o) {
            for (var i = 0; i < settingKeys.length; ++i) {
                var k = settingKeys[i];
                if (o[k] !== undefined && o[k] !== null)
                    Plasmoid.configuration[k] = o[k];
            }
        }
        try { listAck = JSON.parse(Plasmoid.configuration.syncListsAck || "[]"); } catch (e) { listAck = []; }
        try { listDeleted = JSON.parse(Plasmoid.configuration.syncListsDeleted || "[]"); } catch (e) { listDeleted = []; }
        freshInstance = false;
        writeSettings();
        // Die Wiederherstellung läuft asynchron: importNotes (und damit lyricsRestore) kann schon
        // vor dem Zurückschreiben von lyricsNote dran gewesen sein – hier noch einmal nachholen.
        if (typeof root.lyricsRestore === "function")
            root.lyricsRestore();
    }
    Timer { id: settingsTimer; interval: 800; onTriggered: if (!root.freshInstance) root.writeSettings() }
    Connections {
        target: Plasmoid.configuration
        function onValueChanged(key, value) {
            if (root.settingKeys.indexOf(key) >= 0)
                settingsTimer.restart();
        }
    }

    function absorbListTabs(rawTabs, mergedTabs, seenTabIds, divergentTabs) {
        // Tabs in einen Ziel-Container uebernehmen: neue IDs anhaengen, identische
        // Duplikate (ID, Pfad und Text gleich) deduplizieren, divergente Kopien sammeln.
        if (!Array.isArray(rawTabs))
            return;
        for (var q = 0; q < rawTabs.length; ++q) {
            var tq = rawTabs[q];
            if (!tq || !tq.id)
                continue;
            var known = seenTabIds[tq.id];
            if (!known) {
                mergedTabs.push(tq);
                seenTabIds[tq.id] = tq;
            } else if (String(known.path || "") !== String(tq.path || "")
                       || String(known.text || "") !== String(tq.text || ""))
                divergentTabs.push(tq);   // abweichende Kopie niemals still verwerfen
        }
    }
    function rescueDivergentTab(tab) {
        // Divergente Doppelgänger als normale, nicht synchronisierte Notiz erhalten:
        // kein Textverlust und keine doppelte ID, die den Sync blockieren würde.
        var dText = MD.demojibake(String(tab.text || ""));
        var dn = notesModel.count;
        notesModel.append({
            noteId: newId(), text: dText, html: MD.toHtml(dText, { editable: true, fontSize: 15 }),
            noteColor: noteColors[dn % 7],
            nx: 200 + (dn % 8) * 32, ny: 200 + (dn % 8) * 32,
            nw: Plasmoid.configuration.defaultWidth, nh: Plasmoid.configuration.defaultHeight,
            fontSize: 15, pinned: false, alwaysTop: false, sync: false, notesFlag: false,
            src: "local", listPath: "", listFolderKey: "", listTabs: ""
        });
    }
    function importNotes(arr) {
        if (!Array.isArray(arr))
            arr = [];
        var legacyTabs = [], legacyMeta = null;
        var canonicalListKey = currentListFolderKey(), listContainerIndex = -1;
        var canonicalLocalKey = String(Plasmoid.configuration.localListsFolder || "").trim() !== ""
                                ? currentLocalListFolderKey() : "", localContainerIndex = -1;
        for (var ci0 = 0; ci0 < notesModel.count; ++ci0) {
            var c0 = notesModel.get(ci0);
            if (c0.src === "nc-list-folder" && c0.listFolderKey === canonicalListKey && listContainerIndex < 0)
                listContainerIndex = ci0;       // vorhandene Container beim Import mit zusammenführen
            else if (c0.src === "local-list-folder" && canonicalLocalKey !== ""
                     && c0.listFolderKey === canonicalLocalKey && localContainerIndex < 0)
                localContainerIndex = ci0;
        }
        for (var i = 0; i < arr.length; ++i) {
            var o = arr[i];
            if (o.src === "nc-list") {                  // Migration 1.43: eine Datei war noch ein eigenes Fenster
                if (!legacyMeta)
                    legacyMeta = o;
                legacyTabs.push({ id: o.id || newId(), path: o.lp || "", text: o.text || "" });
                continue;
            }
            var container = o.src === "nc-list-folder" || o.src === "local-list-folder";
            if (container) {
                var isLocal = o.src === "local-list-folder";
                // Lokaler Schlüssel: konfigurierten Ordner kanonisieren, sonst den gesicherten behalten
                var key = isLocal ? (canonicalLocalKey !== "" ? canonicalLocalKey : String(o.lf || "")) : canonicalListKey;
                var idx = isLocal ? localContainerIndex : listContainerIndex;
                if (idx < 0) {
                    notesModel.append({
                        noteId: o.id || newId(), text: "", html: "",
                        noteColor: o.color || noteColors[0],
                        nx: o.x !== undefined ? o.x : 200, ny: o.y !== undefined ? o.y : 200,
                        nw: o.w || 280, nh: o.h || 260, fontSize: o.fs || 15,
                        pinned: o.pin === true, alwaysTop: o.top === true,
                        sync: false, notesFlag: false, src: isLocal ? "local-list-folder" : "nc-list-folder",
                        listPath: o.lp || "",
                        // Alten/dev-Schlüssel kanonisieren: Der Backend-State schlüsselt ohnehin
                        // über dav.base; ein echter Server-/Ordnerwechsel löst dort per reset aus.
                        listFolderKey: key, listTabs: "[]"
                    });
                    idx = notesModel.count - 1;
                    if (isLocal)
                        localContainerIndex = idx;
                    else
                        listContainerIndex = idx;
                }
                // Tabs aller Container desselben Ordners in das eine Fenster übernehmen.
                var mergedTabs = [], seenTabIds = {}, divergentTabs = [], existingTabs = [], incomingTabs = [];
                try { existingTabs = JSON.parse(notesModel.get(idx).listTabs || "[]"); } catch (e) { existingTabs = []; }
                try { incomingTabs = JSON.parse(o.tabs || "[]"); } catch (e) { incomingTabs = []; }
                absorbListTabs(existingTabs, mergedTabs, seenTabIds, divergentTabs);
                absorbListTabs(incomingTabs, mergedTabs, seenTabIds, divergentTabs);
                notesModel.setProperty(idx, "listTabs", JSON.stringify(mergedTabs));
                for (var d = 0; d < divergentTabs.length; ++d)
                    rescueDivergentTab(divergentTabs[d]);
                continue;
            }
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
                sync: o.sy === undefined ? Plasmoid.configuration.syncEnabled : o.sy === true,
                notesFlag: o.sn !== false,
                src: "local",
                listPath: "",
                listFolderKey: "",
                listTabs: ""
            });
        }
        if (legacyTabs.length) {
            var ci = ensureListContainer(currentListFolderKey());
            var mergedLegacy = [], seenLegacy = {}, divergentLegacy = [], existingLegacy = [];
            try { existingLegacy = JSON.parse(notesModel.get(ci).listTabs || "[]"); } catch (e) { existingLegacy = []; }
            absorbListTabs(existingLegacy, mergedLegacy, seenLegacy, divergentLegacy);
            absorbListTabs(legacyTabs, mergedLegacy, seenLegacy, divergentLegacy);
            notesModel.setProperty(ci, "listTabs", JSON.stringify(mergedLegacy));
            for (var dl = 0; dl < divergentLegacy.length; ++dl)
                rescueDivergentTab(divergentLegacy[dl]);
            if (legacyMeta) {                           // Fensterplatz/Farbe der ersten alten Listennotiz übernehmen
                notesModel.setProperty(ci, "noteColor", legacyMeta.color || noteColors[0]);
                notesModel.setProperty(ci, "nx", legacyMeta.x !== undefined ? legacyMeta.x : 200);
                notesModel.setProperty(ci, "ny", legacyMeta.y !== undefined ? legacyMeta.y : 200);
                notesModel.setProperty(ci, "nw", legacyMeta.w || 280);
                notesModel.setProperty(ci, "nh", legacyMeta.h || 260);
                notesModel.setProperty(ci, "fontSize", legacyMeta.fs || 15);
                notesModel.setProperty(ci, "pinned", legacyMeta.pin === true);
                notesModel.setProperty(ci, "alwaysTop", legacyMeta.top === true);
            }
        }
        rebuildListFiles();
        // FSN-PLASMOID-LYRICS-BEGIN
        lyricsRestore();   // gemerkte Liedtext-Notiz nach dem Laden der Notizen reaktivieren
        // FSN-PLASMOID-LYRICS-END
    }

    // Ergebnis des Lesens der Sicherung (nur wenn die Widget-Konfiguration leer war)
    function applyRestore(out) {
        var arr = [], restoreOk = false;
        if (out === "FSN-FRESH-NO-STATE") {
            restoreOk = true;                       // neue Installation: weder Backup noch irgendein Sync-State
        } else if (out !== "FSN-RESTORE-ERROR") {
            try {
                // Base64 -> UTF-8 (versionsunabhängig, siehe utf8FromBase64)
                arr = JSON.parse(utf8FromBase64(out));
                restoreOk = Array.isArray(arr);
            } catch (e) {
                restoreOk = false;
            }
        }
        if (!restoreOk) {
            arr = [];
            backupRestorePending = false;
            restoreFailed = true;
            listSnapshotComplete = false;
            setSyncStatus("incomplete", "");
            setListStatus("incomplete", "");
            return;                                 // Fehler niemals als erfolgreich leeren Restore behandeln
        }
        restoreFailed = false;
        // Während des Restores neu angelegte Notizen behalten und die Sicherung dazu importieren.
        // Ein zwischenzeitlich erzeugter leerer Container darf den Restore niemals überspringen.
        if (arr.length > 0)
            importNotes(arr);
        if (notesModel.count === 0 && (root.gnomeMenu || (arr.length === 0 && !Plasmoid.configuration.initialized)))
            addNote();                           // GNOME: auch nach einem leeren Bestand bleibt das Anwendungsmenü erreichbar
        backupRestorePending = false;
        Plasmoid.configuration.initialized = true;
        listSnapshotComplete = true;               // erst jetzt dürfen fehlende Listen remote gelöscht werden
        if (arr.length > 0 || saveAfterRestore) {
            saveAfterRestore = false;
            saveNow();
        }
    }

    function loadNotes() {
        try { listAck = JSON.parse(Plasmoid.configuration.syncListsAck || "[]"); } catch (e) { listAck = []; }
        try { listDeleted = JSON.parse(Plasmoid.configuration.syncListsDeleted || "[]"); } catch (e) { listDeleted = []; }
        // Neue Widget-Instanz (Plasma hat die Konfiguration verworfen)? Dann Einstellungen aus der Sicherung holen
        resolveIcons();
        freshInstance = !Plasmoid.configuration.initialized;
        if (freshInstance)
            restoreSettings();
        else
            writeSettings();
        var arr = [];
        try {
            arr = JSON.parse(Plasmoid.configuration.notesData);
        } catch (e) {
            arr = [];
        }
        importNotes(arr);
        // Autostart: Notizen beim Start von Plasma anzeigen oder erst per Klick auf das Symbol.
        // Im GNOME-Menümodus gibt es kein Tray zum erneuten Einblenden, daher immer sichtbar starten.
        root.notesVisible = root.gnomeMenu || Plasmoid.configuration.showOnStart;
        loaded = true;
        if (notesModel.count === 0) {
            restoreBackup();            // Konfiguration leer -> Sicherung prüfen
        } else {
            Plasmoid.configuration.initialized = true;
            writeBackup(snapshotJson());
            listSnapshotComplete = true;
        }
    }

    Component.onCompleted: loadNotes()
    Component.onDestruction: saveNow()

    onContextualActionsAboutToShow: updater.menuOpened()      // Rechtsklick auf das Plasmoid: Update-Stand erneuern (nur Plasmoid)

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: updater.actionText
            icon.name: updater.actionIcon
            onTriggered: updater.actionClicked()
        },
        PlasmaCore.Action {
            text: (root.syncBusy || root.listSyncBusy || root.localScanBusy || root.localBusy) ? i18n("Syncing …") : i18n("Sync now")
            icon.name: "view-refresh"
            visible: root.syncOn || root.listSyncOn || root.localListSyncOn
            enabled: !root.syncBusy && !root.listSyncBusy && !root.localScanBusy && !root.localBusy
            onTriggered: { root.syncNow(true); root.listSyncNow(true); root.localSyncNow(true); }
        },
        PlasmaCore.Action {
            text: i18n("New note")
            icon.name: "list-add"
            onTriggered: root.addNote()
        },
        PlasmaCore.Action {
            text: root.notesVisible ? i18n("Hide all notes") : i18n("Show all notes")
            icon.name: root.notesVisible ? "view-hidden" : "view-visible"
            onTriggered: root.toggleAll()
        },
        PlasmaCore.Action {
            text: i18n("Save positions")
            icon.name: "document-save"
            onTriggered: root.readPositions()
        },
        PlasmaCore.Action {
            text: i18n("Reset note positions")
            icon.name: "view-restore"
            onTriggered: root.resetPositions()
        }
    ]

    // ---------- Panel-/Desktop-Symbol ----------
    // Der Systemabschnitt erwartet neben der kompakten auch eine volle Darstellung. Sie wird nicht
    // geöffnet (Klick auf das Symbol blendet die Notizen ein/aus), muss aber existieren.
    fullRepresentation: Item {
        implicitWidth: Kirigami.Units.gridUnit * 14
        implicitHeight: Kirigami.Units.gridUnit * 4
        Text {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            wrapMode: Text.WordWrap
            verticalAlignment: Text.AlignVCenter
            color: Kirigami.Theme.textColor
            text: i18n("Free Sticky Notes") + " v" + root.appVersion
        }
    }

    compactRepresentation: Item {
        id: compact
        readonly property bool onDesktop: Plasmoid.formFactor === PlasmaCore.Types.Planar
        readonly property real glyphSize: onDesktop ? Kirigami.Units.gridUnit * 3 : Kirigami.Units.iconSizes.smallMedium
        implicitWidth: onDesktop ? Kirigami.Units.gridUnit * 4 : Kirigami.Units.iconSizes.smallMedium
        implicitHeight: implicitWidth
        Layout.minimumWidth: Kirigami.Units.iconSizes.small
        Layout.minimumHeight: Kirigami.Units.iconSizes.small
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight

        // Monochromes Symbol, direkt in QML gezeichnet (kein Icon-Theme, keine Datei nötig).
        // Feste Größe, zentriert: sichtbar, auch wenn der Systemabschnitt dem Item keine Größe zuweist.
        Item {
            id: glyph
            width: compact.glyphSize
            height: width
            anchors.centerIn: parent
            opacity: iconArea.containsMouse ? 1.0 : 0.85

            // Umriss der Notiz mit abgeschnittener, umgeklappter Ecke unten links + drei Textzeilen (Koordinaten 0..100)
            Shape {
                id: sh
                anchors.fill: parent
                readonly property real k: glyph.width / 100
                readonly property real lw: Math.max(1.5, glyph.width * 0.085) / k
                preferredRendererType: Shape.CurveRenderer
                transform: Scale { xScale: sh.k; yScale: sh.k }
                ShapePath {
                    strokeColor: Kirigami.Theme.textColor
                    strokeWidth: sh.lw
                    fillColor: "transparent"
                    joinStyle: ShapePath.RoundJoin
                    capStyle: ShapePath.RoundCap
                    startX: 14; startY: 8
                    PathLine { x: 86; y: 8 }
                    PathLine { x: 86; y: 92 }
                    PathLine { x: 38; y: 92 }
                    PathLine { x: 14; y: 68 }
                    PathLine { x: 14; y: 8 }
                }
                // umgeklappte Ecke
                ShapePath {
                    strokeColor: Kirigami.Theme.textColor
                    strokeWidth: sh.lw
                    fillColor: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.35)
                    joinStyle: ShapePath.RoundJoin
                    startX: 14; startY: 68
                    PathLine { x: 38; y: 92 }
                    PathLine { x: 38; y: 76 }
                    PathQuad { x: 30; y: 68; controlX: 38; controlY: 68 }
                    PathLine { x: 14; y: 68 }
                }
                ShapePath {
                    strokeColor: Kirigami.Theme.textColor
                    strokeWidth: sh.lw
                    capStyle: ShapePath.RoundCap
                    startX: 28; startY: 28
                    PathLine { x: 72; y: 28 }
                }
                ShapePath {
                    strokeColor: Kirigami.Theme.textColor
                    strokeWidth: sh.lw
                    capStyle: ShapePath.RoundCap
                    startX: 28; startY: 42
                    PathLine { x: 72; y: 42 }
                }
                ShapePath {
                    strokeColor: Kirigami.Theme.textColor
                    strokeWidth: sh.lw
                    capStyle: ShapePath.RoundCap
                    startX: 28; startY: 56
                    PathLine { x: 52; y: 56 }
                }
            }
        }

        MouseArea {
            id: iconArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: mouse => {
                if (mouse.button === Qt.MiddleButton)
                    root.addNote();
                else
                    root.toggleAll();
            }
        }
    }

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
            listNote: isListSrc(model.src)
            listPath: model.listPath || ""
            listFolderKey: model.listFolderKey || ""
            listTabs: model.listTabs || "[]"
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
