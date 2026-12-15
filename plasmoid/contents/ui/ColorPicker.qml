// Farbwähler-Popup (ab 1.28.0): erscheint, wenn in einer Notiz ein Farbwert wie #2980b9 markiert ist.
// Eigenes Overlay (kein Popup-Fenster, funktioniert daher auch unter Wayland). Rein QtQuick, damit make_qt.py es unverändert übernimmt.
import QtQuick

Rectangle {
    id: cp

    property string original: "#000000"      // markierter Text (#rgb, #rrggbb oder #rrggbbaa)
    property color ink: "#222222"
    property bool upperCase: false           // Schreibweise des Originals beibehalten
    property bool hasAlpha: false            // 8-stellig (CSS: #rrggbbaa)
    property real hue: 0
    property real sat: 0
    property real val: 1
    property real alpha: 1
    property bool busy: false                // verhindert Rückkopplung zwischen Feld und Reglern

    signal applied(string hex)
    signal dismissed()

    width: 244                                // NoteDialog passt sie an schmale Notizen an
    readonly property bool compact: width < 232
    height: body.height + 16
    radius: 6
    color: "#FAFAFA"
    border.color: "#B0B0B0"

    readonly property color picked: Qt.hsva(hue, sat, val, alpha)
    readonly property string hex: toHex(picked)

    function two(n) {
        var s = Math.max(0, Math.min(255, Math.round(n * 255))).toString(16);
        return s.length < 2 ? "0" + s : s;
    }
    function toHex(c) {
        var h = "#" + two(c.r) + two(c.g) + two(c.b) + (hasAlpha ? two(c.a) : "");
        return upperCase ? h.toUpperCase() : h;
    }
    // Text -> Farbe (#rgb, #rrggbb, #rrggbbaa); ungültig -> null
    function parse(t) {
        var m = /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.exec(String(t).trim());
        if (!m)
            return null;
        var h = m[1];
        if (h.length === 3)
            h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2];
        return { r: parseInt(h.substr(0, 2), 16) / 255, g: parseInt(h.substr(2, 2), 16) / 255, b: parseInt(h.substr(4, 2), 16) / 255,
                 a: h.length === 8 ? parseInt(h.substr(6, 2), 16) / 255 : 1, alpha: h.length === 8 };
    }
    function load(t) {
        var c = parse(t);
        if (!c)
            return;
        busy = true;
        original = t.trim();
        upperCase = /[A-F]/.test(original) && !/[a-f]/.test(original);
        hasAlpha = c.alpha;
        var col = Qt.rgba(c.r, c.g, c.b, c.a);
        // Farbton nur übernehmen, wenn die Farbe nicht grau ist (sonst springt der Regler auf 0)
        if (col.hsvSaturation > 0.001)
            hue = col.hsvHue;
        sat = col.hsvSaturation;
        val = col.hsvValue;
        alpha = c.a;
        hexField.text = hex;
        busy = false;
    }
    onHexChanged: if (!busy && !hexField.activeFocus) hexField.text = hex

    // Klicks im Popup nicht an die Notiz durchreichen
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => mouse.accepted = true
    }

    Keys.onEscapePressed: cp.dismissed()

    Column {
        id: body
        x: 8
        y: 8
        width: cp.width - 16
        spacing: 8

        // Sättigung / Helligkeit
        Rectangle {
            id: sv
            width: parent.width
            height: 104
            radius: 3
            border.width: 1
            border.color: "#B0B0B0"
            clip: true
            color: Qt.hsva(cp.hue, 1, 1, 1)
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#FFFFFFFF" }
                    GradientStop { position: 1; color: "#00FFFFFF" }
                }
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#00000000" }
                    GradientStop { position: 1; color: "#FF000000" }
                }
            }
            Rectangle {
                x: cp.sat * (sv.width - 1) - 6
                y: (1 - cp.val) * (sv.height - 1) - 6
                width: 12
                height: 12
                radius: 6
                color: "transparent"
                border.width: 2
                border.color: cp.val > 0.55 && cp.sat < 0.45 ? "#000000" : "#FFFFFF"
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.CrossCursor
                function pick(mx, my) {
                    cp.sat = Math.max(0, Math.min(1, mx / (width - 1)));
                    cp.val = 1 - Math.max(0, Math.min(1, my / (height - 1)));
                }
                onPressed: mouse => pick(mouse.x, mouse.y)
                onPositionChanged: mouse => pick(mouse.x, mouse.y)
            }
        }

        // Farbton
        Rectangle {
            id: hueBar
            width: parent.width
            height: 14
            radius: 3
            border.width: 1
            border.color: "#B0B0B0"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.000; color: "#FF0000" }
                GradientStop { position: 0.167; color: "#FFFF00" }
                GradientStop { position: 0.333; color: "#00FF00" }
                GradientStop { position: 0.500; color: "#00FFFF" }
                GradientStop { position: 0.667; color: "#0000FF" }
                GradientStop { position: 0.833; color: "#FF00FF" }
                GradientStop { position: 1.000; color: "#FF0000" }
            }
            Rectangle {
                x: cp.hue * (hueBar.width - 1) - 3
                y: -2
                width: 6
                height: parent.height + 4
                radius: 2
                color: "transparent"
                border.width: 2
                border.color: "#FFFFFF"
                Rectangle { anchors.fill: parent; anchors.margins: -1; radius: 3; color: "transparent"; border.width: 1; border.color: "#60000000"; z: -1 }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                function pick(mx) { cp.hue = Math.max(0, Math.min(0.999, mx / (width - 1))); }
                onPressed: mouse => pick(mouse.x)
                onPositionChanged: mouse => pick(mouse.x)
            }
        }

        // Deckkraft (nur bei #rrggbbaa)
        Rectangle {
            id: alphaBar
            visible: cp.hasAlpha
            width: parent.width
            height: visible ? 14 : 0
            radius: 3
            border.width: 1
            border.color: "#B0B0B0"
            clip: true
            color: "#FFFFFF"
            Grid {                                   // Schachbrett hinter dem Verlauf
                anchors.fill: parent
                columns: Math.ceil(width / 7)
                Repeater {
                    model: Math.ceil(width / 7) * 2
                    Rectangle { width: 7; height: 7; color: (index + Math.floor(index / Math.ceil(alphaBar.width / 7))) % 2 ? "#C8C8C8" : "#FFFFFF" }
                }
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.hsva(cp.hue, cp.sat, cp.val, 0) }
                    GradientStop { position: 1; color: Qt.hsva(cp.hue, cp.sat, cp.val, 1) }
                }
            }
            Rectangle {
                x: cp.alpha * (alphaBar.width - 1) - 3
                y: -2
                width: 6
                height: parent.height + 4
                radius: 2
                color: "transparent"
                border.width: 2
                border.color: "#FFFFFF"
            }
            MouseArea {
                anchors.fill: parent
                function pick(mx) { cp.alpha = Math.max(0, Math.min(1, mx / (width - 1))); }
                onPressed: mouse => pick(mouse.x)
                onPositionChanged: mouse => pick(mouse.x)
            }
        }

        // Vorschau (alt | neu), Hex-Feld, Übernehmen
        Row {
            spacing: 6
            height: 26

            Rectangle {                              // links alt, rechts neu
                visible: !cp.compact
                width: 34
                height: 26
                radius: 3
                border.width: 1
                border.color: "#B0B0B0"
                clip: true
                color: "#FFFFFF"
                Rectangle {
                    width: parent.width / 2
                    height: parent.height
                    color: { var c = cp.parse(cp.original); return c ? Qt.rgba(c.r, c.g, c.b, c.a) : "transparent"; }
                }
                Rectangle {
                    x: parent.width / 2
                    width: parent.width / 2
                    height: parent.height
                    color: cp.picked
                }
            }

            Rectangle {
                width: cp.compact ? 72 : 76
                height: 26
                radius: 3
                color: "#FFFFFF"
                border.width: 1
                border.color: hexField.activeFocus ? "#3DAEE9" : (hexField.valid ? "#B0B0B0" : "#D32F2F")
                TextInput {
                    id: hexField
                    anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                    verticalAlignment: TextInput.AlignVCenter
                    font.pixelSize: 13
                    font.family: "monospace"
                    color: cp.ink
                    selectByMouse: true
                    maximumLength: 9
                    readonly property bool valid: cp.parse(text) !== null
                    onTextChanged: {
                        if (cp.busy || !activeFocus)
                            return;
                        var c = cp.parse(text);
                        if (!c)
                            return;
                        cp.busy = true;
                        var col = Qt.rgba(c.r, c.g, c.b, c.a);
                        if (col.hsvSaturation > 0.001)
                            cp.hue = col.hsvHue;
                        cp.sat = col.hsvSaturation;
                        cp.val = col.hsvValue;
                        cp.alpha = c.a;
                        cp.hasAlpha = c.alpha || cp.hasAlpha;
                        cp.busy = false;
                    }
                    Keys.onReturnPressed: cp.apply()
                    Keys.onEnterPressed: cp.apply()
                    Keys.onEscapePressed: cp.dismissed()
                    onActiveFocusChanged: if (!activeFocus && valid) text = cp.hex
                    MouseArea {                      // Rechtsklick: Kopieren / Einfügen
                        anchors.fill: parent
                        acceptedButtons: Qt.RightButton
                        onPressed: mouse => { var p = mapToItem(cp, mouse.x, mouse.y); fieldMenu.x = Math.min(p.x, cp.width - fieldMenu.width - 4); fieldMenu.y = p.y + 4; fieldMenu.visible = !fieldMenu.visible; }
                    }
                }
            }

            Rectangle {
                id: applyBtn
                width: body.width - (cp.compact ? 0 : 34) - (cp.compact ? 72 : 76) - (cp.compact ? 2 : 3) * 6 - 26
                height: 26
                radius: 3
                color: applyArea.containsMouse ? "#2B8FD1" : "#3DAEE9"
                opacity: hexField.valid ? 1 : 0.5
                Text {
                    anchors.centerIn: parent
                    text: cp.applyLabel
                    color: "#FFFFFF"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    width: parent.width - 6
                    horizontalAlignment: Text.AlignHCenter
                }
                MouseArea {
                    id: applyArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: hexField.valid
                    cursorShape: Qt.PointingHandCursor
                    onClicked: cp.apply()
                }
            }

            Rectangle {
                width: 26
                height: 26
                radius: 3
                color: closeArea.containsMouse ? "#E3E3E3" : "#EFEFEF"
                border.width: 1
                border.color: "#C8C8C8"
                Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 12; color: cp.ink }
                MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; onClicked: cp.dismissed() }
            }
        }
    }

    property string applyLabel: "Apply"
    property string copyLabel: "Copy"
    property string pasteLabel: "Paste"

    function apply() {
        var c = parse(hexField.text);
        if (!c)
            return;
        applied(upperCase ? hexField.text.trim().toUpperCase() : hexField.text.trim().toLowerCase().replace(/^#([0-9a-f])([0-9a-f])([0-9a-f])$/, "#$1$1$2$2$3$3"));
    }

    // Mini-Kontextmenü des Hex-Feldes
    Rectangle {
        id: fieldMenu
        visible: false
        z: 10
        width: 90
        height: 52
        radius: 4
        color: "#FAFAFA"
        border.color: "#B0B0B0"
        Column {
            anchors { fill: parent; margins: 3 }
            Repeater {
                model: [{ t: cp.copyLabel, k: "copy" }, { t: cp.pasteLabel, k: "paste" }]
                delegate: Rectangle {
                    required property var modelData
                    width: 84
                    height: 22
                    radius: 3
                    color: mArea.containsMouse ? "#DCEBFA" : "transparent"
                    Text { anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter } text: modelData.t; font.pixelSize: 12; color: cp.ink }
                    MouseArea {
                        id: mArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            fieldMenu.visible = false;
                            hexField.forceActiveFocus();
                            if (modelData.k === "copy") {
                                hexField.selectAll();
                                hexField.copy();
                            } else {
                                hexField.selectAll();
                                hexField.paste();
                            }
                        }
                    }
                }
            }
        }
    }
}
