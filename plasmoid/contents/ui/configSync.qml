// Free Sticky Notes – Einstellungsseite „Synchronisation“ (Nextcloud/WebDAV)
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_syncEnabled: syncBox.checked
    property alias cfg_syncUrl: syncUrlField.text
    property alias cfg_syncUser: syncUserField.text
    property alias cfg_syncPassword: syncPassField.text
    property alias cfg_syncFolder: syncFolderField.text
    property alias cfg_syncListsEnabled: listsBox.checked
    property alias cfg_syncListsFolder: listsFolderField.text
    property alias cfg_localListsEnabled: localListsBox.checked
    property alias cfg_localListsFolder: localListsFolderField.text
    property alias cfg_syncNotesApp: notesAppBox.checked
    property alias cfg_syncNotesFolder: notesFolderField.text
    property alias cfg_syncInterval: syncIntervalSpin.value
    property int cfg_syncRequest: 0
    property string cfg_syncStatus: ""
    property string cfg_syncListsStatus: ""
    property string cfg_localListsStatus: ""

    // Letzter Stand des Abgleichs ("code|detail|zeit"), wie beim Öffnen des Dialogs gespeichert
    function syncStatusText() {
        var p = String(cfg_syncStatus).split("|");
        if (p[0] === "" || p[0] === undefined)
            return "";
        var when = p[2] ? Qt.formatDateTime(new Date(Number(p[2]) * 1000), Qt.DefaultLocaleShortDate) : "";
        switch (p[0]) {
        case "ok": {
            var n = (p[1] || "0,0,0,0").split(",");
            var txt = i18n("Last sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts", when, n[0], n[1], n[2], n[3]);
            if (n[4] === "off") {
                txt += "\n" + i18n("Notes app: not active");
            } else if (n[4] !== undefined) {
                var m = n[4].split(":");
                txt += "\n" + (m[2] ? i18n("Notes app: error %1", m[2]) : i18n("Notes app: %1 written, %2 kept", m[0], m[1]));
            }
            return txt;
        }
        case "running": return i18n("Syncing …");
        case "config": return i18n("Please enter server address and user name.");
        case "auth": return i18n("Sign-in failed – check user name and app password.");
        case "network": return i18n("Server not reachable: %1", p[1] || "");
        case "noscript": return i18n("Sync script did not answer (python3 installed?).");
        case "timeout": return i18n("Sync took too long.");
        case "incomplete": return i18n("Notes are still loading; no list deletions were made.");
        default: return i18n("Sync failed: %1", (p[0] + " " + (p[1] || "")).trim());
        }
    }

    function listStatusText() {
        var p = String(cfg_syncListsStatus).split("|");
        if (p[0] === "" || p[0] === undefined)
            return "";
        var when = p[2] ? Qt.formatDateTime(new Date(Number(p[2]) * 1000), Qt.DefaultLocaleShortDate) : "";
        switch (p[0]) {
        case "ok": {
            var n = (p[1] || "0,0,0,0").split(",");
            var txt = i18n("Last list sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts", when, n[0], n[1], n[2], n[3]);
            if (p[1].indexOf(";") >= 0)
                txt += "\n" + i18n("List warnings: %1", p[1].substring(p[1].indexOf(";") + 1));
            return txt;
        }
        case "running": return i18n("Syncing …");
        case "config": return i18n("Please enter server address and user name.");
        case "auth": return i18n("Sign-in failed – check user name and app password.");
        case "network": return i18n("Server not reachable: %1", p[1] || "");
        case "noscript": return i18n("Sync script did not answer (python3 installed?).");
        case "timeout": return i18n("Sync took too long.");
        case "folder_missing": return i18n("List folder not found. Create it in Nextcloud first.");
        case "incomplete": return i18n("Notes are still loading; no list deletions were made.");
        case "retry": return i18n("List sync will be retried: %1", p[1] || "");
        default: return i18n("List sync failed: %1", (p[0] + " " + (p[1] || "")).trim());
        }
    }

    function localStatusText() {
        var p = String(cfg_localListsStatus).split("|");
        if (p[0] === "" || p[0] === undefined)
            return "";
        var when = p[2] ? Qt.formatDateTime(new Date(Number(p[2]) * 1000), Qt.DefaultLocaleShortDate) : "";
        switch (p[0]) {
        case "ok": {
            var n = (p[1] || "0,0,0,0").split(",");
            var txt = i18n("Last local list sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts", when, n[0], n[1], n[2], n[3]);
            if (p[1].indexOf(";") >= 0)
                txt += "\n" + i18n("List warnings: %1", p[1].substring(p[1].indexOf(";") + 1));
            return txt;
        }
        case "running": return i18n("Syncing …");
        case "config": return i18n("Please choose a local folder.");
        case "noscript": return i18n("Sync script did not answer (python3 installed?).");
        case "timeout": return i18n("Sync took too long.");
        case "folder_missing": return i18n("Local list folder not found. Create it first or choose another path.");
        case "incomplete": return i18n("Notes are still loading; no list deletions were made.");
        case "conflict": return i18n("File was changed externally – it is merged on the next sync: %1", p[1] || "");
        case "exists": return i18n("A file with this name already exists: %1", p[1] || "");
        default: return i18n("Local list sync failed: %1", (p[0] + " " + (p[1] || "")).trim());
        }
    }

    Kirigami.FormLayout {
        QQC2.CheckBox {
            id: syncBox
            text: i18n("Sync notes with Nextcloud (WebDAV)")
        }

        QQC2.TextField {
            id: syncUrlField
            Kirigami.FormData.label: i18n("Server address:")
            enabled: syncBox.checked || listsBox.checked
            placeholderText: "https://cloud.example.org"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText
        }

        QQC2.TextField {
            id: syncUserField
            Kirigami.FormData.label: i18n("User name:")
            enabled: syncBox.checked || listsBox.checked
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            inputMethodHints: Qt.ImhNoPredictiveText
        }

        QQC2.TextField {
            id: syncPassField
            Kirigami.FormData.label: i18n("App password:")
            enabled: syncBox.checked || listsBox.checked
            echoMode: TextInput.Password
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16

            QQC2.ToolTip {
                visible: parent.hovered; delay: 400; timeout: 30000
                contentItem: QQC2.Label { Kirigami.Theme.colorSet: Kirigami.Theme.Tooltip; Kirigami.Theme.inherit: false; color: Kirigami.Theme.textColor; width: Kirigami.Units.gridUnit * 20; wrapMode: Text.Wrap; text: i18n("Use an app password (Nextcloud: Settings → Security). Only the content of the notes is synced (text, formatting, colour, font size, images); position, size and pin stay per computer.") }
            }
        }

        QQC2.TextField {
            id: syncFolderField
            Kirigami.FormData.label: i18n("Folder on server:")
            enabled: syncBox.checked
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
        }

        QQC2.CheckBox {
            id: notesAppBox
            Kirigami.FormData.label: i18n("Notes app:")
            text: i18n("Sync the text with the Notes app")
            enabled: syncBox.checked
        }

        QQC2.TextField {
            id: notesFolderField
            Kirigami.FormData.label: i18n("Notes app folder:")
            enabled: syncBox.checked && notesAppBox.checked
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16

            QQC2.ToolTip {
                visible: parent.hovered; delay: 400; timeout: 30000
                contentItem: QQC2.Label { Kirigami.Theme.colorSet: Kirigami.Theme.Tooltip; Kirigami.Theme.inherit: false; color: Kirigami.Theme.textColor; width: Kirigami.Units.gridUnit * 20; wrapMode: Text.Wrap; text: i18n("Writes the text of synced notes as .md files into the subfolder “FreeStickyNotes” of the Notes app folder, and takes text changes made to these files there back into the sticky notes. Existing Notes app notes are never touched, and new Notes app notes are not imported. Colour, size and images are not transferred.") }
            }
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Full sync every:")
            enabled: syncBox.checked || listsBox.checked
            QQC2.SpinBox {
                id: syncIntervalSpin
                from: 0
                to: 1440
                editable: true
                hoverEnabled: true
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { Kirigami.Theme.colorSet: Kirigami.Theme.Tooltip; Kirigami.Theme.inherit: false; color: Kirigami.Theme.textColor; width: Kirigami.Units.gridUnit * 20; wrapMode: Text.Wrap; text: i18n("Changes are noticed within about 20 seconds anyway (and sent about 45 seconds after you edit). This interval is only a safety net: a full sync that also catches anything missed. 0 turns off the periodic sync and the 20-second check.") }
                }
            }
            QQC2.Label { text: syncIntervalSpin.value === 0 ? i18n("(0 = only after changes and manually)") : i18n("minutes") }
        }

        RowLayout {
            enabled: syncBox.checked
            QQC2.Button {
                text: i18n("Sync now")
                icon.name: "view-refresh"
                onClicked: page.cfg_syncRequest = page.cfg_syncRequest + 1
            }
            QQC2.Label {
                text: page.cfg_syncRequest > 0 && page.syncStatusText() === "" ? i18n("Click Apply to start.") : ""
                opacity: 0.7
            }
        }

        QQC2.Label {
            visible: text !== ""
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            text: page.syncStatusText()
            opacity: 0.8
        }

        Item { height: Kirigami.Units.smallSpacing * 2 }

        QQC2.CheckBox {
            id: listsBox
            text: i18n("Sync list files with Nextcloud (bidirectional)")
        }

        QQC2.TextField {
            id: listsFolderField
            Kirigami.FormData.label: i18n("List folder on server:")
            enabled: listsBox.checked
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            QQC2.ToolTip {
                visible: parent.hovered; delay: 400; timeout: 30000
                contentItem: QQC2.Label { Kirigami.Theme.colorSet: Kirigami.Theme.Tooltip; Kirigami.Theme.inherit: false; color: Kirigami.Theme.textColor; width: Kirigami.Units.gridUnit * 22; wrapMode: Text.Wrap; text: i18n("Each .txt, .md or .lst file directly in this existing folder becomes a tab in one sticky-note window for the folder. Editing works in both directions. Use the tab menu to create, rename or close files. The folder is separate from normal note sync and the Notes app. Subfolders, images and other file formats are ignored.") }
            }
        }

        RowLayout {
            enabled: listsBox.checked
            QQC2.Button {
                text: i18n("Sync now")
                icon.name: "view-refresh"
                onClicked: page.cfg_syncRequest = page.cfg_syncRequest + 1
            }
            QQC2.Label {
                text: page.cfg_syncRequest > 0 && page.listStatusText() === "" ? i18n("Click Apply to start.") : ""
                opacity: 0.7
            }
        }

        QQC2.Label {
            visible: text !== ""
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            text: page.listStatusText()
            opacity: 0.8
        }

        Item { height: Kirigami.Units.smallSpacing * 2 }

        QQC2.CheckBox {
            id: localListsBox
            text: i18n("Sync list files with a local folder (bidirectional)")
        }

        QQC2.TextField {
            id: localListsFolderField
            Kirigami.FormData.label: i18n("Local list folder:")
            enabled: localListsBox.checked
            placeholderText: "~/Listen"
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            QQC2.ToolTip {
                visible: parent.hovered; delay: 400; timeout: 30000
                contentItem: QQC2.Label { Kirigami.Theme.colorSet: Kirigami.Theme.Tooltip; Kirigami.Theme.inherit: false; color: Kirigami.Theme.textColor; width: Kirigami.Units.gridUnit * 22; wrapMode: Text.Wrap; text: i18n("Each .txt, .md or .lst file directly in this existing local folder becomes a tab in one sticky-note window for the folder. Editing works in both directions: changes are written to the files directly, and external changes are merged in. Use the tab menu to create, rename or close files. Subfolders, images and other file formats are ignored. This channel works without Nextcloud and in parallel to it.") }
            }
        }

        RowLayout {
            enabled: localListsBox.checked
            QQC2.Button {
                text: i18n("Sync now")
                icon.name: "view-refresh"
                onClicked: page.cfg_syncRequest = page.cfg_syncRequest + 1
            }
            QQC2.Label {
                text: page.cfg_syncRequest > 0 && page.localStatusText() === "" ? i18n("Click Apply to start.") : ""
                opacity: 0.7
            }
        }

        QQC2.Label {
            visible: text !== ""
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            text: page.localStatusText()
            opacity: 0.8
        }
    }
}
