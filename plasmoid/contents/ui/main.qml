/*
 * Free Sticky Notes - frei verschiebbare Haftnotizen für KDE Plasma 6 (Wayland/X11)
 * Version 1.42.3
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

    readonly property string appVersion: "1.42.3"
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
    property int resetCounter: 0
    property bool posFailed: false
    property int execCounter: 0
    property bool naturalScroll: false   // FSN-NATSCROLL-PROPERTY: Geraetzustand "Natuerliches Scrollen" (Plattform-Code pflegt den Wert)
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
    signal externalNote(string id, string html, string plain)

    onSyncReqChanged: if (syncReq > 0) syncNow(true)

    function setSyncStatus(code, detail) {
        Plasmoid.configuration.syncStatus = code + "|" + (detail || "") + "|" + Math.floor(Date.now() / 1000);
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
    property bool lyricsBusy: false
    property double lyricsBusySince: 0
    property int lyricsReq: 0                 // Ketten-Generation; veraltete Antworten werden verworfen
    property var lyricsInternal: null         // Zustand des notiz-internen Players (Direktmeldung, kein MPRIS)

    onLyricsNoteIdChanged: Plasmoid.configuration.lyricsNote = lyricsNoteId   // Zustand über Neustarts hinweg

    Timer {
        id: lyricsPoll
        interval: 2000
        repeat: true
        onTriggered: root.lyricsTick()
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
               "grep -oE \"'xesam:(url|contentType)': *<'[^']*'\"; done";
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
            if (list.length) {
                // es liefen nur Videos oder unklare Quellen
                lyricsFinishDisplay(Lyrics.buildNoPlayer(i18n("No audio player found"),
                                    i18n("Only clear audio is processed - videos and unknown sources are ignored.")), "noaudio", null);
                return;
            }
            lyricsFinishDisplay(Lyrics.buildNoPlayer(i18n("No player found"),
                                i18n("No media player on the session bus (MPRIS).")), "noplayer", null);
            return;
        }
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
        var head = (meta.artist ? meta.artist + " – " : "") + (meta.title || "(?)");
        lyricsChain = { meta: meta, path: path, status: status, pos: pos, head: head,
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
        if (c.path && (!c.meta.artist || !c.meta.title) && lyricsFTagsCache[c.path] === undefined) {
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
                try { ft = JSON.parse(decodeURIComponent(escape(Qt.atob(lines[i].substring(6))))); } catch (e) {}
                break;
            }
        }
        lyricsFTagsCache[c.path] = ft || {};   // auch leere Ergebnisse cachen (kein Dauer-Exec)
        if (ft) {
            // Nur leere Felder ergänzen – vorhandene MPRIS-Angaben bleiben maßgeblich
            var m = c.meta;
            if (!m.artist && ft.artist) m.artist = ft.artist;
            if (!m.title && ft.title) m.title = ft.title;
            if (!m.album && ft.album) m.album = ft.album;
            if (!m.length_ms && ft.length_ms) m.length_ms = ft.length_ms;
            c.head = (m.artist ? m.artist + " – " : "") + (m.title || "(?)");
            c.tkey = [m.artist, m.title, m.album, m.length_ms].join("|");
        }
        lyricsAfterMeta();
    }

    function lyricsApplyLocal(out) {
        var c = lyricsChain;
        if (!c || !c.path) { lyricsBusy = false; lyricsChain = null; return; }
        var lines = String(out).split("\n");
        var tags = null, sidecarB64 = null, i;
        for (i = 0; i < lines.length; i++) {
            if (lines[i].indexOf("TAGS ") === 0) {
                try { tags = JSON.parse(decodeURIComponent(escape(Qt.atob(lines[i].substring(5))))); } catch (e) {}
            } else if (lines[i].indexOf("FILE ") === 0) {
                if (i + 1 < lines.length) sidecarB64 = lines[i + 1];
            }
        }
        var local = { text: null, synced: null, file: false, sidecar: false };
        if (tags && tags.text) {
            local.text = tags.text; local.synced = tags.synced; local.file = !!tags.file;
        } else if (sidecarB64) {
            try {
                var text = decodeURIComponent(escape(Qt.atob(sidecarB64)));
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
        var text = null, synced = null, ha = "", ht = "";
        try {
            // Antwort des Helfers: RESULT <base64(json)> mit {text, synced, ha, ht}
            var m = /^RESULT (.*)$/m.exec(out);
            var data = JSON.parse(decodeURIComponent(escape(Qt.atob(m ? m[1] : ""))));
            if (data.text && String(data.text).trim()) {
                text = data.text;
                synced = data.synced || Lyrics.parseLrc(text);
            }
            ha = data.ha || ""; ht = data.ht || "";   // Treffer-Künstler/Titel fuer Plausibilitaet
        } catch (e) {}
        lyricsOnlineCache[c.tkey] = { text: text, synced: synced, ha: ha, ht: ht };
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
        if (online && (!text || localUntimed)) {
            var cached = lyricsOnlineCache[c.tkey];
            if (cached === undefined) {
                lyricsStartOnline(c.meta);   // Antwort setzt den Cache und entscheidet erneut
                return;                      // Kette läuft weiter
            }
            if (cached.text && (!text || cached.synced)) {
                text = cached.text; synced = cached.synced;
                suffix = " · " + i18n("online");
                if (c.path) embed = { path: c.path, text: text, mode: fileLyrics ? "upgrade" : "new",
                                      ha: cached.ha || "", ht: cached.ht || "",
                                      ma: c.meta.artist || "", mt: c.meta.title || "" };
            } else if (!text) {
                suffix = " · " + i18n("no lyrics");
            }
        } else if (!online && !text) {
            suffix = " · " + i18n("no lyrics (online access off)");
        }
        if (text && synced) suffix += " · " + i18n("timed");

        var head = c.head + suffix;
        var bg = Lyrics.highlightBg(lyricsColors[lyricsNoteId] || "#FFF59D");
        var disp, key;
        if (text) {
            disp = Lyrics.buildLyrics(head, text, synced, c.status, c.pos, bg);
            key = JSON.stringify([c.tkey, suffix, disp.offset, c.status]);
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
            try { delete lyricsLocalCache[decodeURIComponent(escape(Qt.atob(m[1])))]; } catch (e) {}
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
        if (!lyricsNoteId || lyricsBusy) return;                 // laufende Kette arbeitet mit ihrem Stand weiter
        if (next && next.state === "playing") {
            lyricsInternalChain();                               // spielend: sofort anzeigen (Vorrang)
        } else if (!next) {
            lyricsLastKey = "";
            lyricsTick();                                        // Stop: zurück zu MPRIS
        } else {
            lyricsInternalChain();                               // Pause: Anzeige einfrieren (Statuswechsel)
        }
    }

    function lyricsInternalChain() {
        var it = lyricsInternal;
        if (!it || !lyricsNoteId) { lyricsTick(); return; }
        lyricsReq++;                                             // alte Antworten verwerfen
        lyricsBusy = true;
        lyricsBusySince = Date.now();
        var path = it.url.indexOf("file://") === 0 ? decodeURIComponent(it.url.replace(/^file:\/\//, "")) : null;
        var title = it.title || (path ? path.replace(/^.*\//, "").replace(/\.[^.]+$/, "") : "");
        lyricsChain = { meta: { title: title, artist: it.artist, album: it.album, url: it.url,
                                length_ms: it.dur || null },
                        path: path, status: it.state === "playing" ? "Playing" : "Paused",
                        pos: it.pos_ms,
                        head: (it.artist ? it.artist + " – " : "") + (title || "(?)"),
                        tkey: [it.artist, title, it.album, it.dur || null].join("|") };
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
        lyricsPoll.stop();
        lyricsReq++;
        lyricsBusy = false;
        lyricsChain = null;
        lyricsLastKey = "";
        applyLyricsCleared(noteId);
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
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # FSN-SYNC " + execCounter);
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
            + "\" --data-dir \"$HOME/.local/share/freenotes\" # FSN-SYNC-PROBE " + execCounter);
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
                nx: pos, ny: pos, nw: Plasmoid.configuration.defaultWidth, nh: Plasmoid.configuration.defaultHeight,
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
            pinned: Plasmoid.configuration.pinNew, alwaysTop: false, sync: false, notesFlag: true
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
        Plasmoid.configuration.notesData = json;
        Plasmoid.configuration.notesVisible = root.notesVisible;
        // Zusätzliche Sicherung außerhalb der Plasma-Konfiguration (überlebt Neuinstallation/Entfernen des Widgets).
        // Eine leere Liste überschreibt die Sicherung nur, wenn der Nutzer selbst alle Notizen gelöscht hat.
        if (notesModel.count > 0 || allowEmptyBackup)
            writeBackup(json);
        if (syncOn && !applyingSync)
            syncSoon.restart();           // Änderung bald an Nextcloud melden
    }

    function openSettings() { var a = Plasmoid.internalAction("configure"); if (a) a.trigger(); }   // FSN-OPENSETTINGS (make_qt ersetzt die Zeile)

    function utf8Base64(str) {
        var bin = encodeURIComponent(str).replace(/%([0-9A-F]{2})/g, function (m, h) {
            return String.fromCharCode(parseInt(h, 16));
        });
        return Qt.btoa(bin);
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
        execCounter++;
        exec.connectSource("base64 -w0 \"$HOME/.local/share/freenotes/notes.json\" 2>/dev/null # FSN-RESTORE " + execCounter);
    }

    // Einstellungen zusätzlich außerhalb der Plasma-Konfiguration sichern: Legt Plasma das Widget beim Update/Neustart neu an
    // (z. B. im Systemabschnitt), wären sonst alle Einstellungen wieder auf Standard.
    readonly property var settingKeys: ["defaultWidth", "defaultHeight", "textColor", "colorIntensity", "paperTransparency", "syncEnabled", "syncUrl", "syncUser", "syncPassword", "syncFolder", "syncNotesApp", "syncNotesFolder", "syncInterval", "showShadow", "showCorner", "topModifier", "fileIcons", "pinNew", "showOnStart", "lyricsNote"]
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
        try { o = JSON.parse(decodeURIComponent(escape(Qt.atob(out)))); } catch (e) { o = null; }
        if (o) {
            for (var i = 0; i < settingKeys.length; ++i) {
                var k = settingKeys[i];
                if (o[k] !== undefined && o[k] !== null)
                    Plasmoid.configuration[k] = o[k];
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
        target: Plasmoid.configuration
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
                sync: o.sy === undefined ? Plasmoid.configuration.syncEnabled : o.sy === true,      // ältere Notizen: synchronisiert, wenn der Abgleich schon an war
                notesFlag: o.sn !== false                                                        // Abgleich mit der Notes-App pro Notiz (Standard: an)
            });
        }
        // FSN-PLASMOID-LYRICS-BEGIN
        lyricsRestore();   // gemerkte Liedtext-Notiz nach dem Laden der Notizen reaktivieren
        // FSN-PLASMOID-LYRICS-END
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
        } else if (notesModel.count === 0 && !Plasmoid.configuration.initialized) {
            addNote();
        }
        Plasmoid.configuration.initialized = true;
    }

    function loadNotes() {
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
        // Autostart: Notizen beim Start von Plasma anzeigen oder erst per Klick auf das Symbol
        root.notesVisible = Plasmoid.configuration.showOnStart;
        loaded = true;
        if (notesModel.count === 0) {
            restoreBackup();            // Konfiguration leer -> Sicherung prüfen
        } else {
            Plasmoid.configuration.initialized = true;
            writeBackup(snapshotJson());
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
            text: root.syncBusy ? i18n("Syncing …") : i18n("Sync now")
            icon.name: "view-refresh"
            visible: root.syncOn
            enabled: !root.syncBusy
            onTriggered: root.syncNow(true)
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
