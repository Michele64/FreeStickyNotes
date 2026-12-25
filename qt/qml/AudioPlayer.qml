// GENERIERT von tools/make_qt.py - nicht von Hand ändern
// Minimalplayer (ab 1.13.5): eine Zeile – links Play/Pause, dann der Titel; die ganze Fläche ist der Fortschrittsbalken.
// Das bereits Gespielte erscheint mit umgekehrten Farben. Klick/Ziehen auf die Fläche springt an die Stelle.
import QtQuick
import QtMultimedia
import QtQuick.Shapes
import "tr.js" as T
import QtQuick.Controls as QQC2

Item {
    id: p
    property url source
    property color paper: "#FFF59D"
    property color ink: "#070304"
    property int fontSize: 15
    readonly property string fileName: decodeURIComponent(String(source).replace(/^.*\//, "")).replace(/\.[^.]+$/, "")
    readonly property string title: {
        var t = "";
        try { t = player.metaData.stringValue(MediaMetaData.Title); } catch (e) {}
        return t && t !== "" ? t : fileName;
    }
    readonly property real progress: player.duration > 0 ? Math.min(1, player.position / player.duration) : 0
    property bool armed: false               // wird beim ersten Abspielen gesetzt
    signal dragRequested()
    property var hub: null                    // Controller (main.qml): nur ein Player spielt gleichzeitig
    property bool internalActive: false   // dieser Player hat die Liedtext-Engine zuletzt beliefert
    // Zustand an die Liedtext-Engine melden (JSON); Pause/Stop fremder Player verwirft sie dort anhand der URL.
    // Der Player spricht kein MPRIS, deshalb die Direktmeldung (Plasmoid: QML/JS-Engine, Qt-App: Python-Controller).
    function pushInternal() {
        if (!hub || typeof hub.lyricsInternalPlayer !== "function") return;
        var st = player.playbackState;
        var state = st === MediaPlayer.PlayingState ? "playing"
                    : st === MediaPlayer.PausedState ? "paused" : "stopped";
        if (state === "stopped") {
            if (internalActive) {
                internalActive = false;
                hub.lyricsInternalPlayer(JSON.stringify({ url: String(p.source), pos: 0, state: "stopped" }));
            }
            return;
        }
        internalActive = true;
        var artist = "", album = "";
        try { artist = player.metaData.stringValue(MediaMetaData.Artist); } catch (e) {}
        try { album = player.metaData.stringValue(MediaMetaData.Album); } catch (e) {}
        hub.lyricsInternalPlayer(JSON.stringify({ url: String(p.source), pos: player.position, state: state,
            title: p.title, artist: artist, album: album, dur: player.duration }));
    }
    Timer {
        interval: 250; repeat: true        // Positions-Schübe an die Liedtext-Engine (feiner: Markierung folgt näher am Gesang)
        running: p.playing
        onTriggered: p.pushInternal()
    }
    onPlayingChanged: pushInternal()
    property real volume: 1.0                 // Mausrad über dem Player ändert die Lautstärke
    property bool showVolume: false
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState

    // Play-/Pause-Symbol, gezeichnet und exakt mittig
    component PlayIcon: Item {
        id: ic
        property color tint
        readonly property real s: Math.round(p.fontSize * 0.75)
        Shape {
            visible: !p.playing
            anchors.centerIn: parent
            width: ic.s; height: ic.s
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: tint; strokeColor: "transparent"
                startX: 1; startY: 0
                PathLine { x: ic.s; y: ic.s / 2 }
                PathLine { x: 1; y: ic.s }
                PathLine { x: 1; y: 0 }
            }
        }
        Row {
            visible: p.playing
            anchors.centerIn: parent
            spacing: Math.round(ic.s * 0.25)
            Rectangle { width: Math.round(ic.s * 0.28); height: ic.s; color: tint }
            Rectangle { width: Math.round(ic.s * 0.28); height: ic.s; color: tint }
        }
    }

    MediaPlayer {
        id: player
        // Datei erst beim ersten Abspielen laden: große Dateien (z. B. 80 MB m4a) blockieren sonst schon beim Öffnen der Notiz
        source: p.armed ? p.source : ""
        audioOutput: AudioOutput { id: out; volume: p.volume }
    }

    function toggle() {
        if (playing) {
            player.pause();
        } else {
            if (hub)
                hub.currentPlayer = p;       // alle anderen Player pausieren
            if (!armed) {
                armed = true;
                // erst den Zustand zeichnen lassen, dann laden und starten
                Qt.callLater(function () { player.play(); });
            } else {
                player.play();
            }
        }
    }
    Connections {
        target: p.hub
        function onCurrentPlayerChanged() {
            if (p.hub.currentPlayer !== p && p.playing)
                player.pause();
        }
    }

    // Grundschicht: helles Feld, dunkle Schrift
    Rectangle {
        anchors.fill: parent
        radius: 3
        color: Qt.darker(p.paper, 1.10)
        border.color: Qt.darker(p.paper, 1.35)
        border.width: 1
    }
    Row {
        anchors.fill: parent
        PlayIcon { width: p.height; height: p.height; tint: p.ink }
        Text {
            width: p.width - p.height - 8; height: p.height
            verticalAlignment: Text.AlignVCenter
            text: p.showVolume ? T.i18n("Volume %1 %", Math.round(p.volume * 100)) : p.title; elide: Text.ElideRight
            color: p.ink; font.pixelSize: p.fontSize
        }
    }

    // Gespieltes: Farben umgekehrt (dunkle Fläche, helle Schrift)
    Item {
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: p.width * p.progress
        clip: true
        Rectangle {
            width: p.width; height: p.height
            radius: 3
            color: p.ink
        }
        Row {
            width: p.width; height: p.height
            PlayIcon { width: p.height; height: p.height; tint: p.paper }
            Text {
                width: p.width - p.height - 8; height: p.height
                verticalAlignment: Text.AlignVCenter
                text: p.showVolume ? T.i18n("Volume %1 %", Math.round(p.volume * 100)) : p.title; elide: Text.ElideRight
                color: p.paper; font.pixelSize: p.fontSize
            }
        }
    }

    Timer { id: volTimer; interval: 1200; onTriggered: p.showVolume = false }
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            // Physische Richtung: Scroll nach oben = lauter, unabhaengig von der Systemeinstellung
            // "Natuerliches Scrollen". Die Umkehrung melden nur manche Plattformen ueber event.inverted;
            // zusaetzlich kennt der Controller (hub) den realen Geraetezustand (X11: xinput-Abfrage).
            var inv = event.inverted === true || (p.hub && p.hub.naturalScroll === true);
            var dy = inv ? -event.angleDelta.y : event.angleDelta.y;
            var d = dy > 0 ? 0.05 : (dy < 0 ? -0.05 : 0);
            p.volume = Math.max(0, Math.min(1, Math.round((p.volume + d) * 100) / 100));
            p.showVolume = true;
            volTimer.restart();
            event.accepted = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        function seek(x) {
            if (player.duration > 0)
                player.position = Math.max(0, Math.min(1, x / p.width)) * player.duration;
        }
        property bool dragMode: false
        property real px: 0
        property real py: 0
        onPressed: mouse => {
            // Strg+Ziehen verschiebt den Player (in eine andere Notiz oder Stelle)
            dragMode = (mouse.modifiers & Qt.ControlModifier) !== 0;
            px = mouse.x;
            py = mouse.y;
            if (dragMode)
                return;
            if (mouse.x < p.height)
                p.toggle();
            else
                seek(mouse.x);
        }
        onPositionChanged: mouse => {
            if (!pressed)
                return;
            if (dragMode) {
                if (Math.abs(mouse.x - px) + Math.abs(mouse.y - py) > 8) {
                    dragMode = false;
                    p.dragRequested();
                }
                return;
            }
            if (mouse.x >= p.height)
                seek(mouse.x);
        }
    }
    Component.onDestruction: {
        player.stop();
        if (internalActive && hub && typeof hub.lyricsInternalPlayer === "function")
            hub.lyricsInternalPlayer(JSON.stringify({ url: String(p.source), pos: 0, state: "stopped" }));
    }
}
