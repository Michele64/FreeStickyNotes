import QtQuick
import org.kde.plasma.configuration

ConfigModel {
    ConfigCategory {
        name: i18n("General")
        icon: "configure"
        source: "configGeneral.qml"
    }
    ConfigCategory {
        name: i18n("Sync")
        icon: "folder-cloud"
        source: "configSync.qml"
    }
    ConfigCategory {
        name: i18n("Lists")
        icon: "view-list-text"
        source: "configLists.qml"
    }
    ConfigCategory {
        name: i18n("Updates")
        icon: "system-software-update"
        source: "configUpdates.qml"
    }
    ConfigCategory {
        name: i18n("Lyrics")
        icon: "multimedia-volume-control"
        source: "configLyrics.qml"
    }
}
