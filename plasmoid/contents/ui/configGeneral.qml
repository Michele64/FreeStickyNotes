// Free Sticky Notes – Einstellungsdialog (Version 1.39.12)
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Dialogs
import QtCore
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support
import "md.js" as MD

KCM.SimpleKCM {
    id: page

    property alias cfg_defaultWidth: widthSpin.value
    property alias cfg_defaultHeight: heightSpin.value
    property string cfg_textColor: "#070304"
    property alias cfg_colorIntensity: intensitySlider.value
    property alias cfg_paperTransparency: transpSlider.value
    property alias cfg_showShadow: shadowCheck.checked
    property alias cfg_showCorner: cornerCheck.checked
    property int cfg_topModifier: 0
    property int cfg_fileIcons: 1
    property alias cfg_pinNew: pinCheck.checked
    property string exportTarget: ""
    property string exportStatus: ""
    property bool exportError: false
    property int exportCounter: 0

    // ---------- Export ----------
    function shq(str) {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    // UTF-8 -> Base64 von Hand: Qt.btoa() kodiert Zeichenketten je nach Qt-Version selbst als UTF-8 (sonst Latin-1),
    // wodurch Umlaute und Sonderzeichen doppelt kodiert in der Exportdatei landeten.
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

    // Gegenstück zu utf8Base64 (Grund siehe dort): Base64 -> UTF-8 von Hand, auf allen Qt-Versionen identisch.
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

    readonly property string imgDirUrl: StandardPaths.writableLocation(StandardPaths.HomeLocation).toString() + "/.local/share/freenotes/images/"

    function formatNotes(arr, path) {
        var low = path.toLowerCase();
        if (low.endsWith(".json"))
            return JSON.stringify(arr, null, 2) + "\n";
        var md = low.endsWith(".md");
        var out = [];
        for (var i = 0; i < arr.length; ++i) {
            var head = i18n("Note") + " " + (i + 1);
            // .md: Bildverweise als absolute file://-Pfade; .txt: Quelltext unverändert
            var body = md ? MD.exportMarkdown(arr[i].text || "", imgDirUrl) : (arr[i].text || "");
            out.push((md ? "## " + head : "=== " + head + " ===") + "\n\n" + body + "\n");
        }
        return out.join("\n");
    }

    function startExport(fileUrl) {
        var path = decodeURIComponent(String(fileUrl).replace(/^file:\/\//, ""));
        exportTarget = path;
        exportStatus = "";
        exportCounter++;
        exec.connectSource("base64 -w0 \"$HOME/.local/share/freenotes/notes.json\" 2>/dev/null # FSN-EXPORT-READ " + exportCounter);
    }

    function finishExport(out) {
        var arr = [];
        try {
            var raw = utf8FromBase64(out);
            try {
                arr = JSON.parse(raw);                                 // aktuelles Format: notes.json = JSON-Text
            } catch (e1) {
                try {
                    arr = JSON.parse(utf8FromBase64(raw));             // Altformat: doppelt Base64-kodiert
                } catch (e2) {
                    arr = JSON.parse(decodeURIComponent(escape(raw))); // sehr altes Format
                }
            }
            for (var i = 0; i < arr.length; ++i)
                arr[i].text = MD.demojibake(arr[i].text || "");
        } catch (e) {
            arr = [];
        }
        if (arr.length === 0) {
            exportError = true;
            exportStatus = i18n("There are no notes to export.");
            return;
        }
        exportCounter++;
        exportCount = arr.length;
        if (exportTarget.toLowerCase().endsWith(".zip")) {
            // alle drei Formate (json, txt, md) in einem ZIP; "zip" oder, falls nicht installiert, Python
            var base = "freenotes";
            var cmd = "t=$(mktemp -d) && ";
            [".json", ".txt", ".md"].forEach(function (ext) {
                cmd += "printf %s " + shq(utf8Base64(formatNotes(arr, base + ext))) + " | base64 -d > \"$t/" + base + ext + "\" && ";
            });
            cmd += "rm -f " + shq(exportTarget) + " && cd \"$t\" && { zip -q " + shq(exportTarget) + " " + base + ".json " + base + ".txt " + base + ".md 2>/dev/null"
                 + " || python3 -c 'import sys,zipfile; z=zipfile.ZipFile(sys.argv[1],\"w\",zipfile.ZIP_DEFLATED); [z.write(f) for f in sys.argv[2:]]' "
                 + shq(exportTarget) + " " + base + ".json " + base + ".txt " + base + ".md; }; r=$?; cd /; rm -rf \"$t\"; exit $r";
            exec.connectSource(cmd + " # FSN-EXPORT-WRITE " + exportCounter);
            return;
        }
        exec.connectSource("printf %s " + shq(utf8Base64(formatNotes(arr, exportTarget))) + " | base64 -d > " + shq(exportTarget)
                           + " # FSN-EXPORT-WRITE " + exportCounter);
    }
    property int exportCount: 0

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            if (source.indexOf("FSN-EXPORT-READ") !== -1) {
                page.finishExport(String(data["stdout"] || "").trim());
            } else if (source.indexOf("FSN-EXPORT-WRITE") !== -1) {
                var ok = Number(data["exit code"]) === 0;
                page.exportError = !ok;
                page.exportStatus = ok ? i18np("%1 note exported to %2", "%1 notes exported to %2", page.exportCount, page.exportTarget)
                                       : i18n("Export failed.");
            }
        }
    }

    FileDialog {
        id: saveDialog
        title: i18n("Export notes")
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: [i18n("JSON, can be re-imported (*.json)"), i18n("Text file (*.txt)"), i18n("Markdown (*.md)"), i18n("ZIP with all three formats (*.zip)")]
        onAccepted: page.startExport(selectedFile)
    }

    // ---------- Oberfläche ----------
    Kirigami.FormLayout {
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("New notes")
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Default size:")
            QQC2.SpinBox {
                id: widthSpin
                from: 160
                to: 900
                stepSize: 10
                editable: true
            }
            QQC2.Label { text: "×" }
            QQC2.SpinBox {
                id: heightSpin
                from: 120
                to: 900
                stepSize: 10
                editable: true
            }
            QQC2.Label { text: "px" }
        }

        QQC2.CheckBox {
            id: pinCheck
            Kirigami.FormData.label: i18n("Pinning:")
            text: i18n("Pin new notes to the desktop")
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Behavior")
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Always on top:")
            spacing: Kirigami.Units.smallSpacing
            QQC2.ComboBox {
                id: modCombo
                model: [i18n("Ctrl"), i18n("Alt"), i18n("Shift"), i18n("Meta")]
                // nicht als Alias: der Wert kommt aus der Konfiguration und darf beim Aufbau des Dialogs nicht überschrieben werden
                currentIndex: page.cfg_topModifier
                onActivated: page.cfg_topModifier = currentIndex
            }
            QQC2.Label { text: i18n("+ click on the pin") }
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Appearance")
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Color intensity:")
            spacing: Kirigami.Units.smallSpacing
            QQC2.Slider {
                id: intensitySlider
                from: 0
                to: 200
                stepSize: 5
                snapMode: QQC2.Slider.SnapAlways
                Layout.preferredWidth: Kirigami.Units.gridUnit * 12
            }
            QQC2.Label { text: Math.round(intensitySlider.value) + " %"; Layout.minimumWidth: Kirigami.Units.gridUnit * 3 }
            QQC2.Button { text: i18n("Reset"); onClicked: intensitySlider.value = 100 }
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Transparency:")
            spacing: Kirigami.Units.smallSpacing
            QQC2.Slider {
                id: transpSlider
                from: 0
                to: 90
                stepSize: 5
                snapMode: QQC2.Slider.SnapAlways
                Layout.preferredWidth: Kirigami.Units.gridUnit * 12
            }
            QQC2.Label { text: Math.round(transpSlider.value) + " %"; Layout.minimumWidth: Kirigami.Units.gridUnit * 3 }
            QQC2.Button { text: i18n("Reset"); onClicked: transpSlider.value = 0 }
        }

        RowLayout {
            Kirigami.FormData.label: i18n("File icons:")
            spacing: Kirigami.Units.smallSpacing
            QQC2.ComboBox {
                model: [i18n("System icons"), i18n("Text symbols")]
                currentIndex: page.cfg_fileIcons === 1 ? 0 : 1
                onActivated: page.cfg_fileIcons = (currentIndex === 0 ? 1 : 0)
            }
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Text color:")
            spacing: Kirigami.Units.smallSpacing
            Rectangle {
                width: Kirigami.Units.gridUnit * 2; height: Kirigami.Units.gridUnit * 1.2
                radius: 3
                color: page.cfg_textColor
                border.color: Kirigami.Theme.textColor
                border.width: 1
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: colorDlg.open() }
            }
            QQC2.Label { text: page.cfg_textColor.toUpperCase() }
            QQC2.Button { text: i18n("Choose…"); onClicked: colorDlg.open() }
            QQC2.Button { text: i18n("Reset"); onClicked: page.cfg_textColor = "#070304" }
        }
        ColorDialog {
            id: colorDlg
            title: i18n("Text color")
            selectedColor: page.cfg_textColor
            onAccepted: page.cfg_textColor = selectedColor.toString().substring(0, 7)
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Display:")
            spacing: Kirigami.Units.largeSpacing
            QQC2.CheckBox {
                id: shadowCheck
                text: i18n("Shadow")
            }
            QQC2.CheckBox {
                id: cornerCheck
                text: i18n("Paper corner")
            }
        }

        QQC2.Button {
            Kirigami.FormData.label: i18n("Notes:")
            icon.name: "document-export"
            text: i18n("Export all notes …")
            onClicked: saveDialog.open()
        }
        QQC2.Label {
            visible: page.exportStatus !== ""
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.WrapAnywhere
            color: page.exportError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.positiveTextColor
            text: page.exportStatus
        }
    }
}
