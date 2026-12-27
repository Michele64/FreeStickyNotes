// Free Sticky Notes – Einstellungsseite „Listen“ (Listendateien: Ordner in Nextcloud und lokaler Ordner)
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_syncListsEnabled: listsBox.checked
    property alias cfg_syncListsFolder: listsFolderField.text
    property alias cfg_localListsEnabled: localListsBox.checked
    property alias cfg_localListsFolder: localListsFolderField.text
    property int cfg_syncRequest: 0
    property string cfg_syncListsStatus: ""
    property string cfg_localListsStatus: ""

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

    // Ordnerwahl liefert eine file://-URL; der Abgleich erwartet einen Pfad
    function pathFromUrl(u) {
        return decodeURIComponent(String(u).replace(/^file:\/\//, ""));
    }

    FolderDialog {
        id: localFolderDialog
        title: i18n("Local list folder:")
        onAccepted: localListsFolderField.text = page.pathFromUrl(selectedFolder)
    }

    Kirigami.FormLayout {
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Nextcloud")
        }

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

        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.Wrap
            opacity: 0.7
            text: i18n("Uses the Nextcloud account from the “Sync” page.")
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

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Local folder")
        }

        QQC2.CheckBox {
            id: localListsBox
            text: i18n("Sync list files with a local folder (bidirectional)")
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Local list folder:")
            spacing: Kirigami.Units.smallSpacing
            QQC2.TextField {
                id: localListsFolderField
                enabled: localListsBox.checked
                placeholderText: "~/Listen"
                Layout.preferredWidth: Kirigami.Units.gridUnit * 16
                QQC2.ToolTip {
                    visible: parent.hovered; delay: 400; timeout: 30000
                    contentItem: QQC2.Label { Kirigami.Theme.colorSet: Kirigami.Theme.Tooltip; Kirigami.Theme.inherit: false; color: Kirigami.Theme.textColor; width: Kirigami.Units.gridUnit * 22; wrapMode: Text.Wrap; text: i18n("Each .txt, .md or .lst file directly in this existing local folder becomes a tab in one sticky-note window for the folder. Editing works in both directions: changes are written to the files directly, and external changes are merged in. Use the tab menu to create, rename or close files. Subfolders, images and other file formats are ignored. This channel works without Nextcloud and in parallel to it.") }
                }
            }
            QQC2.Button {
                text: i18n("Choose…")
                icon.name: "folder-open"
                enabled: localListsBox.checked
                onClicked: localFolderDialog.open()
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
