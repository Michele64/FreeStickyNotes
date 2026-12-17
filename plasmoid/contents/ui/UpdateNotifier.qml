// Free Sticky Notes – automatische Update-Prüfung mit Benachrichtigung (nur Plasmoid; die Qt-App macht das in app.py)
// Prüft 15 s nach dem Start und danach alle 12 Stunden; meldet jede neue Version einmal pro Sitzung (nach einem Neustart von Plasma wieder).
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as P5Support
import "update.js" as Upd

Item {
    id: un
    width: 0
    height: 0
    property string appVersion: ""
    property var notified: ({})           // pro Sitzung bereits gemeldete Versionen
    readonly property bool enabled: Plasmoid.configuration.autoUpdateCheck

    // Stand für den Eintrag im Kontextmenü des Plasmoids: unknown | checking | newer | current | running
    property string updState: "unknown"
    property string latest: ""
    property double lastCheck: 0
    readonly property string actionText: updState === "newer" ? i18n("Update available: version %1 – install now", latest)
        : updState === "running" ? i18n("Downloading and installing … Plasma restarts afterwards.")
        : i18n("About – version %1", appVersion)
    readonly property string actionIcon: updState === "newer" ? "update-high" : updState === "running" ? "view-refresh" : "help-about"

    function shq(str) {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    // Abfrage bei GitHub; notify = true: neue Version zusätzlich per Benachrichtigung melden (nur automatische Prüfung)
    function query(notify) {
        un.lastCheck = Date.now();
        Upd.fetchLatest(function (latest, err) {
            if (un.updState === "running")
                return;
            if (err !== "") {
                un.updState = "unknown";
                return;
            }
            un.latest = latest;
            var newer = Upd.vnum(latest) > Upd.vnum(un.appVersion);
            un.updState = newer ? "newer" : "current";
            if (notify && newer && !un.notified[latest]) {
                un.notified[latest] = true;
                un.notify(latest);
            }
        });
    }

    function check() {
        if (un.enabled)
            query(true);
    }

    // Kontextmenü wird geöffnet: Stand erneuern, wenn die letzte Prüfung länger als 5 Minuten her ist
    function menuOpened() {
        if ((un.updState === "current" || un.updState === "unknown") && Date.now() - un.lastCheck > 300000)
            query(false);
    }

    // Klick auf den Menüeintrag
    function actionClicked() {
        if (un.updState === "newer") {
            un.updState = "running";
            un.install();
        } else if (un.updState !== "running") {
            showAbout();                                         // Versionseintrag: Fenster „Über“ mit Update-Stand
        }
    }

    function showAbout() {
        aboutWin.visible = true;
        aboutWin.raise();
        aboutWin.requestActivate();
        if (un.updState !== "newer" && un.updState !== "running" && un.updState !== "checking") {
            un.updState = "checking";
            query(false);
        }
    }

    // Fenster „Über“: Version, Update-Stand, Installieren, automatische Prüfung
    Window {
        id: aboutWin
        visible: false
        title: i18n("About") + " – " + i18n("Free Sticky Notes")
        width: Kirigami.Units.gridUnit * 24
        height: col.implicitHeight + Kirigami.Units.gridUnit * 2
        minimumWidth: width
        maximumWidth: width
        minimumHeight: height
        maximumHeight: height
        color: Kirigami.Theme.backgroundColor
        flags: Qt.Dialog

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Kirigami.Units.gridUnit }
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: "org.chesi.freenotes"
                    Layout.preferredWidth: Kirigami.Units.iconSizes.huge
                    Layout.preferredHeight: Kirigami.Units.iconSizes.huge
                }
                ColumnLayout {
                    spacing: 0
                    QQC2.Label {
                        text: i18n("Free Sticky Notes")
                        font.bold: true
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.4
                    }
                    QQC2.Label {
                        text: i18n("Version %1", un.appVersion)
                        opacity: 0.8
                    }
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.StyledText
                linkColor: Kirigami.Theme.linkColor
                text: un.updState === "checking" ? i18n("Checking for updates …")
                    : un.updState === "running" ? i18n("Downloading and installing … Plasma restarts afterwards.")
                    : un.updState === "newer" ? "<a href='install'>" + i18n("Version %1 available – install now", un.latest) + "</a>"
                    : un.updState === "current" ? i18n("Latest version already installed")
                    : "<a href='releases'>" + i18n("Update check failed – open releases page") + "</a>"
                onLinkActivated: link => {
                    if (link === "install") {
                        un.updState = "running";
                        un.install();
                    } else {
                        Qt.openUrlExternally(Upd.RELEASES_URL);
                    }
                }
                HoverHandler { cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }

            QQC2.CheckBox {
                text: i18n("Check for updates automatically")
                checked: Plasmoid.configuration.autoUpdateCheck
                onToggled: Plasmoid.configuration.autoUpdateCheck = checked
            }

            RowLayout {
                Layout.fillWidth: true
                QQC2.Button {
                    icon.name: "view-refresh"
                    text: i18n("Check for updates …")
                    enabled: un.updState !== "checking" && un.updState !== "running"
                    onClicked: { un.updState = "checking"; un.query(false); }
                }
                Item { Layout.fillWidth: true }
                QQC2.Button {
                    text: i18n("Close")
                    onClicked: aboutWin.visible = false
                }
            }
        }
    }

    function install() {
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/update.sh")).replace(/^file:\/\//, ""));
        exec.connectSource("[ -f " + shq(script) + " ] && setsid -f bash " + shq(script) + " --download plasmoid >/tmp/fsn-update.log 2>&1 </dev/null"
                           + " || echo NOSCRIPT # FSN-UPDATE");
    }

    function notify(latest) {
        var title = i18n("Free Sticky Notes");
        var text = i18n("Version %1 is available.", latest);
        try {
            // KNotification mit Schaltfläche; fehlt das QML-Modul, greift der Rückfall unten
            var n = Qt.createQmlObject('import QtQuick\nimport org.kde.notification\nNotification {\n'
                + 'componentName: "plasma_workspace"\neventId: "notification"\niconName: "org.chesi.freenotes"\nautoDelete: true\n'
                + 'actions: [ NotificationAction { label: "install" } ]\n}', un, "UpdateNotification");
            n.title = title;
            n.text = text;
            n.actions[0].label = i18n("Install now");
            n.actions[0].activated.connect(un.install);
            n.sendEvent();
        } catch (e) {
            exec.connectSource("notify-send -i org.chesi.freenotes " + shq(title) + " " + shq(text + " " + i18n("Settings → About → Update")) + " # FSN-NOTIFY");
        }
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            if (source.indexOf("FSN-UPDATE") !== -1 && String(data["stdout"] || "").indexOf("NOSCRIPT") !== -1) {
                un.updState = "newer";
                Qt.openUrlExternally(Upd.RELEASES_URL);
            }
        }
    }

    Timer { interval: 15000; running: un.enabled; repeat: false; onTriggered: un.check() }
    Timer { interval: 12 * 3600 * 1000; running: un.enabled; repeat: true; onTriggered: un.check() }
}
