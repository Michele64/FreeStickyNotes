import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Window
import "tr.js" as T

QQC2.ApplicationWindow {
    id: win
    title: T.i18n("Free Sticky Notes") + " – " + T.i18n("Settings")
    width: 640
    height: 700
    minimumWidth: 560
    minimumHeight: 480
    visible: false
    // Linux/X11: die Notizen sind Tool-Fenster, die der Fenstermanager über normalen Fenstern hält - das Einstellungsfenster daher ebenfalls als Tool-Fenster,
    // sonst bliebe es hinter den Notizen und käme beim Anklicken nicht nach vorn
    flags: Qt.platform.os === "linux" ? (Qt.Tool | Qt.WindowTitleHint | Qt.WindowSystemMenuHint | Qt.WindowCloseButtonHint) : Qt.Window
    color: sysPal.window
    // Die Steuerelemente übernehmen die Farben des Systems (sonst schwarze Schrift auf dunklem Hintergrund im Dark Mode, z. B. unter Windows)
    // dunkel erkannt am Hintergrund; Schaltflächen/Felder daraus ableiten (die Systempalette liefert unter Windows im Dark Mode nicht überall brauchbare Werte)
    readonly property bool dark: sysPal.window.hslLightness < 0.5
    readonly property color fg: dark ? "#e8e8e8" : sysPal.windowText
    palette.window: sysPal.window
    palette.windowText: fg
    palette.base: dark ? Qt.lighter(sysPal.window, 0.75) : sysPal.base
    palette.alternateBase: dark ? Qt.lighter(sysPal.window, 1.1) : sysPal.alternateBase
    palette.text: fg
    palette.button: dark ? Qt.lighter(sysPal.window, 1.5) : sysPal.button
    palette.buttonText: fg
    palette.highlight: sysPal.highlight
    palette.highlightedText: dark ? "#ffffff" : sysPal.highlightedText
    palette.mid: dark ? Qt.lighter(sysPal.window, 2.0) : sysPal.mid
    palette.light: dark ? Qt.lighter(sysPal.window, 2.4) : sysPal.light
    palette.dark: dark ? Qt.darker(sysPal.window, 1.5) : sysPal.dark
    palette.brightText: dark ? "#ffffff" : sysPal.brightText      // Schrift inaktiver Tabs
    palette.placeholderText: dark ? "#9a9a9a" : sysPal.placeholderText

    SystemPalette { id: sysPal }
    // Esc schließt das Fenster (die Einstellungen werden ohnehin sofort übernommen);
    // vorher den Fokus vom Feld nehmen, damit ein noch nicht übernommener Feldinhalt übernommen wird
    Shortcut {
        sequences: ["Esc", "Escape"]
        onActivated: {
            win.contentItem.forceActiveFocus();
            win.visible = false;
        }
    }
    ColorDialog {
        id: colorDlg
        title: T.i18n("Text color")
        selectedColor: cfg.textColor
        onAccepted: win.setv("textColor", selectedColor.toString().substring(0, 7).toLowerCase())
    }
    FolderDialog {
        id: localFolderDialog
        title: T.i18n("Local list folder:")
        onAccepted: win.setv("localListsFolder", win.urlToPath(selectedFolder))
    }

    function setv(k, v) { cfg[k] = v; }
    function urlToPath(u) {
        var p = decodeURIComponent(String(u).replace(/^file:\/\//, ""));
        return /^\/[A-Za-z]:[\/\\]/.test(p) ? p.substring(1) : p;
    }
    // Letzter Stand des Abgleichs ("code|detail|zeit")
    function syncStatusText(st) {
        var p = String(st || "").split("|");
        if (p[0] === "")
            return "";
        var when = p[2] ? new Date(Number(p[2]) * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "";
        switch (p[0]) {
        case "ok": {
            var n = (p[1] || "0,0,0,0").split(",");
            var txt = T.i18n("Last sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts", when, n[0], n[1], n[2], n[3]);
            if (n[4] === "off") {
                txt += "\n" + T.i18n("Notes app: not active");
            } else if (n[4] !== undefined) {
                var m = n[4].split(":");
                txt += "\n" + (m[2] ? T.i18n("Notes app: error %1", m[2]) : T.i18n("Notes app: %1 written, %2 kept", m[0], m[1]));
            }
            return txt;
        }
        case "running": return T.i18n("Syncing …");
        case "config": return T.i18n("Please enter server address and user name.");
        case "auth": return T.i18n("Sign-in failed – check user name and app password.");
        case "network": return T.i18n("Server not reachable: %1", p[1] || "");
        case "noscript": return T.i18n("Sync script did not answer (python3 installed?).");
        case "timeout": return T.i18n("Sync took too long.");
        case "incomplete": return T.i18n("Notes are still loading; no list deletions were made.");
        default: return T.i18n("Sync failed: %1", (p[0] + " " + (p[1] || "")).trim());
        }
    }

    function listStatusText(st) {
        var p = String(st || "").split("|");
        if (p[0] === "")
            return "";
        var when = p[2] ? new Date(Number(p[2]) * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "";
        switch (p[0]) {
        case "ok": {
            var n = (p[1] || "0,0,0,0").split(",");
            var txt = T.i18n("Last list sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts", when, n[0], n[1], n[2], n[3]);
            if (p[1].indexOf(";") >= 0)
                txt += "\n" + T.i18n("List warnings: %1", p[1].substring(p[1].indexOf(";") + 1));
            return txt;
        }
        case "running": return T.i18n("Syncing …");
        case "config": return T.i18n("Please enter server address and user name.");
        case "auth": return T.i18n("Sign-in failed – check user name and app password.");
        case "network": return T.i18n("Server not reachable: %1", p[1] || "");
        case "noscript": return T.i18n("Sync script did not answer (python3 installed?).");
        case "timeout": return T.i18n("Sync took too long.");
        case "folder_missing": return T.i18n("List folder not found. Create it in Nextcloud first.");
        case "incomplete": return T.i18n("Notes are still loading; no list deletions were made.");
        case "retry": return T.i18n("List sync will be retried: %1", p[1] || "");
        default: return T.i18n("List sync failed: %1", (p[0] + " " + (p[1] || "")).trim());
        }
    }

    function localStatusText(st) {
        var p = String(st || "").split("|");
        if (p[0] === "")
            return "";
        var when = p[2] ? new Date(Number(p[2]) * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "";
        switch (p[0]) {
        case "ok": {
            var n = (p[1] || "0,0,0,0").split(",");
            var txt = T.i18n("Last local list sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts", when, n[0], n[1], n[2], n[3]);
            if (p[1].indexOf(";") >= 0)
                txt += "\n" + T.i18n("List warnings: %1", p[1].substring(p[1].indexOf(";") + 1));
            return txt;
        }
        case "running": return T.i18n("Syncing …");
        case "config": return T.i18n("Please choose a local folder.");
        case "noscript": return T.i18n("Sync script did not answer (python3 installed?).");
        case "timeout": return T.i18n("Sync took too long.");
        case "folder_missing": return T.i18n("Local list folder not found. Create it first or choose another path.");
        case "incomplete": return T.i18n("Notes are still loading; no list deletions were made.");
        case "conflict": return T.i18n("File was changed externally – it is merged on the next sync: %1", p[1] || "");
        case "exists": return T.i18n("A file with this name already exists: %1", p[1] || "");
        default: return T.i18n("Local list sync failed: %1", (p[0] + " " + (p[1] || "")).trim());
        }
    }

    function showAbout() { tabs.currentIndex = 3; }
    function showSync() { tabs.currentIndex = 1; }
    function showLists() { tabs.currentIndex = 2; }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        QQC2.TabBar {
            id: tabs
            Layout.fillWidth: true
            QQC2.TabButton { text: T.i18n("General") }
            QQC2.TabButton { text: T.i18n("Sync") }
            QQC2.TabButton { text: T.i18n("Lists") }
            QQC2.TabButton { text: T.i18n("About") }
        }
        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: tabs.currentIndex

    QQC2.ScrollView {
        contentWidth: availableWidth
        QQC2.ScrollBar.vertical.policy: QQC2.ScrollBar.AlwaysOn
        GridLayout {
            width: parent.width - 32
            x: 16
            y: 12
            columns: 2
            columnSpacing: 12
            rowSpacing: 10

            QQC2.Label { text: T.i18n("New notes"); font.bold: true; Layout.columnSpan: 2 }
            QQC2.Label { text: T.i18n("Default size:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            RowLayout {
                QQC2.SpinBox { from: 160; to: 900; stepSize: 10; editable: true; value: cfg.defaultWidth; onValueModified: win.setv("defaultWidth", value) }
                QQC2.Label { text: "×" }
                QQC2.SpinBox { from: 120; to: 900; stepSize: 10; editable: true; value: cfg.defaultHeight; onValueModified: win.setv("defaultHeight", value) }
                QQC2.Label { text: "px" }
            }

            QQC2.Label { text: T.i18n("Pinning:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.CheckBox { text: T.i18n("Pin new notes to the desktop"); checked: cfg.pinNew; onToggled: win.setv("pinNew", checked) }

            QQC2.Label { text: T.i18n("Behavior"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            QQC2.Label { text: T.i18n("Always on top:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            RowLayout {
                QQC2.ComboBox {
                    model: [T.i18n("Ctrl"), T.i18n("Alt"), T.i18n("Shift"), T.i18n("Meta")]
                    currentIndex: cfg.topModifier
                    onActivated: win.setv("topModifier", currentIndex)
                }
                QQC2.Label { text: T.i18n("+ click on the pin") }
            }

            QQC2.Label { text: T.i18n("Appearance"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            QQC2.Label { text: T.i18n("Color intensity:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            RowLayout {
                QQC2.Slider { from: 0; to: 200; stepSize: 5; snapMode: QQC2.Slider.SnapAlways; value: cfg.colorIntensity; onMoved: win.setv("colorIntensity", Math.round(value)); Layout.preferredWidth: 200 }
                QQC2.Label { text: Math.round(cfg.colorIntensity) + " %"; Layout.minimumWidth: 44 }
                QQC2.Button { text: T.i18n("Reset"); onClicked: win.setv("colorIntensity", 100) }
            }

            QQC2.Label { text: T.i18n("Transparency:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            RowLayout {
                QQC2.Slider { from: 0; to: 90; stepSize: 5; snapMode: QQC2.Slider.SnapAlways; value: cfg.paperTransparency; onMoved: win.setv("paperTransparency", Math.round(value)); Layout.preferredWidth: 200 }
                QQC2.Label { text: Math.round(cfg.paperTransparency) + " %"; Layout.minimumWidth: 44 }
                QQC2.Button { text: T.i18n("Reset"); onClicked: win.setv("paperTransparency", 0) }
            }

            QQC2.Label { text: T.i18n("File icons:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.ComboBox {
                model: [T.i18n("System icons"), T.i18n("Text symbols")]
                currentIndex: cfg.fileIcons === 1 ? 0 : 1
                onActivated: win.setv("fileIcons", currentIndex === 0 ? 1 : 0)
            }

            QQC2.Label { text: T.i18n("Text color:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            RowLayout {
                spacing: 6
                Rectangle {
                    width: 28; height: 22; radius: 3; color: cfg.textColor; border.color: sysPal.text
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: colorDlg.open() }
                }
                QQC2.TextField {
                    id: hexField
                    Layout.preferredWidth: 90
                    text: cfg.textColor.toUpperCase()
                    maximumLength: 7
                    onEditingFinished: if (/^#[0-9a-fA-F]{6}$/.test(text)) win.setv("textColor", text.toLowerCase())
                }
                QQC2.Button { text: T.i18n("Choose…"); onClicked: colorDlg.open() }
                QQC2.Button { text: T.i18n("Reset"); onClicked: win.setv("textColor", "#070304") }
            }

            QQC2.Label { text: T.i18n("Shadow:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.CheckBox { text: T.i18n("Show a drop shadow around notes"); checked: cfg.showShadow; onToggled: win.setv("showShadow", checked) }
            QQC2.Label { text: T.i18n("Paper corner:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.CheckBox { text: T.i18n("Show curled corner at the bottom left"); checked: cfg.showCorner; onToggled: win.setv("showCorner", checked) }

            QQC2.Label { text: T.i18n("Autostart:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.CheckBox {
                id: autoCheck
                text: T.i18n("Start at login")
                checked: backend.autostartEnabled()
                onToggled: backend.setAutostart(checked)
                Connections { target: win; function onVisibleChanged() { if (win.visible) autoCheck.checked = backend.autostartEnabled() } }
            }

            QQC2.Label { text: T.i18n("Lyrics"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            QQC2.Label { text: T.i18n("Online lookup:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.CheckBox {
                text: T.i18n("Search online for lyrics (lrclib.net)")
                checked: cfg.lyricsOnline; onToggled: win.setv("lyricsOnline", checked)
                hoverEnabled: true
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Sends artist, title, album and duration to lrclib.net. Embedded tags and .lrc/.txt files next to the audio file always take precedence.") }
                }
            }
            QQC2.Label { text: T.i18n("Embed found lyrics:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.CheckBox {
                text: T.i18n("Write into the audio file")
                enabled: cfg.lyricsOnline
                checked: cfg.lyricsEmbed; onToggled: win.setv("lyricsEmbed", checked)
                hoverEnabled: true
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Writes lyrics found online into the audio file (ID3, Vorbis comment or MP4 tag) so they are found locally next time. Existing lyrics are only replaced after a content check (untimed by timed versions of the same lyrics).") }
                }
            }
            Item { Layout.columnSpan: 2; height: 8 }
        }
    }

    // ---- Synchronisation (Notizen und Notes-App) ----
    QQC2.ScrollView {
        contentWidth: availableWidth
        QQC2.ScrollBar.vertical.policy: QQC2.ScrollBar.AlwaysOn
        GridLayout {
            width: parent.width - 32
            x: 16
            y: 12
            columns: 2
            columnSpacing: 12
            rowSpacing: 10
            Item { width: 1; height: 1 }
            QQC2.CheckBox { Layout.fillWidth: true; Layout.preferredWidth: 1; text: T.i18n("Sync notes with Nextcloud (WebDAV)"); checked: cfg.syncEnabled; onToggled: win.setv("syncEnabled", checked) }

            QQC2.Label { text: T.i18n("Full sync every:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            RowLayout {
                QQC2.SpinBox {
                    from: 0; to: 1440; editable: true; value: cfg.syncInterval; onValueModified: win.setv("syncInterval", value)
                    hoverEnabled: true
                    QQC2.ToolTip {
                        visible: parent.hovered; delay: 400; timeout: 30000
                        contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Changes are noticed within about 20 seconds anyway (and sent about 45 seconds after you edit). This interval is only a safety net: a full sync that also catches anything missed. 0 turns off the periodic sync and the 20-second check.") }
                    }
                }
                QQC2.Label { text: cfg.syncInterval === 0 ? T.i18n("(0 = only after changes and manually)") : T.i18n("minutes") }
            }
            Item { width: 1; height: 1 }
            RowLayout {
                QQC2.Button { text: T.i18n("Sync now"); onClicked: win.setv("syncRequest", cfg.syncRequest + 1) }
            }
            QQC2.Label {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.8
                visible: text !== ""
                text: win.syncStatusText(cfg.syncStatus)
            }

            QQC2.Label { text: T.i18n("Account"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            QQC2.Label { text: T.i18n("Server address:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.TextField { Layout.fillWidth: true; placeholderText: "https://cloud.example.org"; text: cfg.syncUrl; onEditingFinished: win.setv("syncUrl", text.trim()) }
            QQC2.Label { text: T.i18n("User name:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.TextField { Layout.fillWidth: true; text: cfg.syncUser; onEditingFinished: win.setv("syncUser", text.trim()) }
            QQC2.Label { text: T.i18n("App password:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter }
            QQC2.TextField {
                Layout.fillWidth: true; Layout.preferredWidth: 1; echoMode: TextInput.Password; text: cfg.syncPassword; onEditingFinished: win.setv("syncPassword", text)
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Use an app password (Nextcloud: Settings → Security). Only the content of the notes is synced (text, formatting, colour, font size, images); position, size and pin stay per computer.") }
                }
            }
            QQC2.Label { text: T.i18n("Folder on server:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter; enabled: cfg.syncEnabled }
            QQC2.TextField { Layout.fillWidth: true; enabled: cfg.syncEnabled; text: cfg.syncFolder; onEditingFinished: win.setv("syncFolder", text.trim() === "" ? "FreeStickyNotes" : text.trim()) }

            QQC2.Label { text: T.i18n("Notes app"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            Item { width: 1; height: 1 }
            QQC2.CheckBox { Layout.fillWidth: true; Layout.preferredWidth: 1; text: T.i18n("Sync the text with the Notes app"); enabled: cfg.syncEnabled; checked: cfg.syncNotesApp; onToggled: win.setv("syncNotesApp", checked) }
            QQC2.Label { text: T.i18n("Notes app folder:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter; enabled: cfg.syncEnabled && cfg.syncNotesApp }
            QQC2.TextField {
                Layout.fillWidth: true; Layout.preferredWidth: 1; enabled: cfg.syncEnabled && cfg.syncNotesApp; text: cfg.syncNotesFolder; onEditingFinished: win.setv("syncNotesFolder", text.trim() === "" ? "Notes" : text.trim())
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Writes the text of synced notes as .md files into the subfolder “FreeStickyNotes” of the Notes app folder, and takes text changes made to these files there back into the sticky notes. Existing Notes app notes are never touched, and new Notes app notes are not imported. Colour, size and images are not transferred.") }
                }
            }

            Item { Layout.columnSpan: 2; height: 8 }
        }
    }

    // ---- Listen (Listendateien: Nextcloud-Ordner und lokaler Ordner) ----
    QQC2.ScrollView {
        contentWidth: availableWidth
        QQC2.ScrollBar.vertical.policy: QQC2.ScrollBar.AlwaysOn
        GridLayout {
            width: parent.width - 32
            x: 16
            y: 12
            columns: 2
            columnSpacing: 12
            rowSpacing: 10

            QQC2.Label {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                text: T.i18n("Uses the Nextcloud account from the “Sync” page.")
            }

            QQC2.Label { text: T.i18n("Nextcloud"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            QQC2.CheckBox {
                Layout.columnSpan: 2
                text: T.i18n("Sync list files with Nextcloud (bidirectional)")
                checked: cfg.syncListsEnabled
                onToggled: win.setv("syncListsEnabled", checked)
            }
            QQC2.Label { text: T.i18n("List folder on server:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter; enabled: cfg.syncListsEnabled }
            QQC2.TextField {
                Layout.fillWidth: true
                enabled: cfg.syncListsEnabled
                text: cfg.syncListsFolder
                onEditingFinished: win.setv("syncListsFolder", text.trim() === "" ? "ShoppingLists" : text.trim())
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Each .txt, .md or .lst file directly in this existing folder becomes a tab in one sticky-note window for the folder. Editing works in both directions. Use the tab menu to create, rename or close files. The folder is separate from normal note sync and the Notes app. Subfolders, images and other file formats are ignored.") }
                }
            }
            Item { width: 1; height: 1 }
            RowLayout {
                enabled: cfg.syncListsEnabled
                QQC2.Button { text: T.i18n("Sync now"); onClicked: win.setv("syncRequest", cfg.syncRequest + 1) }
            }
            Item { Layout.columnSpan: 2; height: 1; visible: win.listStatusText(cfg.syncListsStatus) !== "" }
            QQC2.Label {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.8
                visible: text !== ""
                text: win.listStatusText(cfg.syncListsStatus)
            }

            Rectangle { Layout.columnSpan: 2; Layout.fillWidth: true; Layout.topMargin: 10; implicitHeight: 1; color: sysPal.mid }
            QQC2.Label { text: T.i18n("Local folder"); font.bold: true; Layout.columnSpan: 2; Layout.topMargin: 8 }
            QQC2.CheckBox {
                Layout.columnSpan: 2
                text: T.i18n("Sync list files with a local folder (bidirectional)")
                checked: cfg.localListsEnabled
                onToggled: win.setv("localListsEnabled", checked)
            }
            QQC2.Label { text: T.i18n("Local list folder:"); Layout.alignment: Qt.AlignRight | Qt.AlignVCenter; enabled: cfg.localListsEnabled }
            RowLayout {
                Layout.fillWidth: true
                enabled: cfg.localListsEnabled
                QQC2.TextField {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    enabled: cfg.localListsEnabled
                    placeholderText: "~/Listen"
                    text: cfg.localListsFolder
                    onEditingFinished: win.setv("localListsFolder", text.trim())
                    QQC2.ToolTip {
                        visible: parent.hovered; delay: 400; timeout: 30000
                        contentItem: QQC2.Label { width: 340; wrapMode: Text.WordWrap; text: T.i18n("Each .txt, .md or .lst file directly in this existing local folder becomes a tab in one sticky-note window for the folder. Editing works in both directions: changes are written to the files directly, and external changes are merged in. Use the tab menu to create, rename or close files. Subfolders, images and other file formats are ignored. This channel works without Nextcloud and in parallel to it.") }
                    }
                }
                QQC2.Button {
                    text: T.i18n("Choose…")
                    onClicked: localFolderDialog.open()
                }
            }
            Item { width: 1; height: 1 }
            RowLayout {
                enabled: cfg.localListsEnabled
                QQC2.Button { text: T.i18n("Sync now"); onClicked: win.setv("syncRequest", cfg.syncRequest + 1) }
            }
            Item { Layout.columnSpan: 2; height: 1; visible: win.localStatusText(cfg.localListsStatus) !== "" }
            QQC2.Label {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.8
                visible: text !== ""
                text: win.localStatusText(cfg.localListsStatus)
            }

            Item { Layout.columnSpan: 2; height: 8 }
        }
    }

    // ---- Über ----
    Item {
        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 400)
            spacing: 10
            Image {
                Layout.alignment: Qt.AlignHCenter
                source: iconUrl
                sourceSize.width: 96
                sourceSize.height: 96
                Layout.preferredWidth: 96
                Layout.preferredHeight: 96
            }
            QQC2.Label { Layout.alignment: Qt.AlignHCenter; text: T.i18n("Free Sticky Notes") + " " + appVersion; font.pixelSize: 20 }
            QQC2.Label { Layout.alignment: Qt.AlignHCenter; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; opacity: 0.8; text: T.i18n("Freely movable sticky notes for the desktop") }
            Rectangle { Layout.fillWidth: true; height: 1; color: sysPal.mid }
            GridLayout {
                columns: 2
                columnSpacing: 14
                rowSpacing: 6
                Layout.alignment: Qt.AlignHCenter
                QQC2.Label { text: T.i18n("Website:"); opacity: 0.7; Layout.alignment: Qt.AlignRight }
                QQC2.Label { text: "<a href='https://github.com/Michele64/FreeStickyNotes'>https://github.com/Michele64/FreeStickyNotes</a>"; onLinkActivated: link => Qt.openUrlExternally(link); linkColor: "#2980b9" }
                QQC2.Label { text: T.i18n("Updates:"); opacity: 0.7; Layout.alignment: Qt.AlignRight }
                QQC2.Label {
                    id: updLabel
                    // state: checking | newer | current | error | running | failed
                    property string state: "checking"
                    property string latest: ""
                    property string err: ""
                    textFormat: Text.StyledText
                    linkColor: "#2980b9"
                    text: state === "checking" ? T.i18n("Checking for updates …")
                        : state === "running" ? T.i18n("Downloading and installing … the app restarts afterwards.")
                        : state === "failed" ? "<a href='install'>" + T.i18n("Update failed (details: /tmp/fsn-update.log) – try again") + "</a>"
                        : state === "newer" ? "<a href='install'>" + T.i18n("Version %1 available – install now", latest) + "</a>"
                        : state === "current" ? T.i18n("Latest version already installed")
                        : "<a href='releases'>" + T.i18n("Update check failed – open releases page") + "</a>"
                    onLinkActivated: link => {
                        if (link === "install") {
                            if (backend.startUpdate())
                                state = "running";
                        } else {
                            Qt.openUrlExternally("https://github.com/Michele64/FreeStickyNotes/releases/latest");
                        }
                    }
                    HoverHandler { id: updHover; cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    QQC2.ToolTip {
                        visible: updHover.hovered && updLabel.state === "error" && updLabel.err !== ""
                        text: updLabel.err                      // technische Fehlermeldung (z. B. "HTTP Error 403: rate limit exceeded")
                    }
                    Connections {
                        target: backend
                        function onUpdateInfo(latest, newer, error) {
                            if (updLabel.state === "running")
                                return;
                            updLabel.latest = latest;
                            updLabel.err = error;
                            updLabel.state = error !== "" ? "error" : (newer ? "newer" : "current");
                        }
                    }
                    Connections {
                        target: backend
                        function onUpdateFailed(tail) { updLabel.state = "failed"; }
                    }
                    Connections {
                        target: backend
                        function onUpdateFinished() {
                            // Skript endete ohne Neustart (z. B. „bereits aktuell“): nicht in „running“ hängen bleiben
                            if (updLabel.state === "running") {
                                updLabel.state = "checking";
                                backend.checkUpdate();
                            }
                        }
                    }
                    Connections {
                        target: win
                        function onVisibleChanged() {
                            if (win.visible && updLabel.state !== "running") {
                                updLabel.state = "checking";
                                backend.checkUpdate();
                            }
                        }
                    }
                }
                Item { width: 1; height: 1 }
                QQC2.CheckBox { text: T.i18n("Check for updates automatically"); checked: cfg.autoUpdateCheck; onToggled: win.setv("autoUpdateCheck", checked) }
                Item { width: 1; height: 1 }
                QQC2.Button {
                    text: T.i18n("Check for updates …")
                    enabled: updLabel.state !== "checking" && updLabel.state !== "running"
                    onClicked: { updLabel.state = "checking"; backend.checkUpdate(); }
                }
                QQC2.Label { text: T.i18n("License:"); opacity: 0.7; Layout.alignment: Qt.AlignRight }
                QQC2.Label { text: "GPL-3.0+" }
                QQC2.Label { text: T.i18n("Author:"); opacity: 0.7; Layout.alignment: Qt.AlignRight }
                QQC2.Label { text: "Michele Chesi" }
            }
        }
    }

        }
        // Fußbereich: bleibt beim Scrollen stehen, „Schließen“ ist damit immer erreichbar
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: sysPal.mid }
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 12
            spacing: 8
            Item { Layout.fillWidth: true }
            QQC2.Button { text: T.i18n("Close"); onClicked: win.visible = false }
        }
    }
}
