// Free Sticky Notes – Einstellungsseite „Updates“ (Update-Stand, automatische Prüfung). Die Seite „Über“ legt Plasma selbst an.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support
import "update.js" as Upd

KCM.SimpleKCM {
    id: page

    property alias cfg_autoUpdateCheck: autoUpdateBox.checked

    readonly property string appVersion: "1.45.10"
    readonly property string releasesUrl: Upd.RELEASES_URL

    function shq(str) {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    // neueste veröffentlichte Plasmoid-Version bei GitHub erfragen (update.js)
    function checkUpdate() {
        updLabel.updState = "checking";
        Upd.fetchLatest(function (latest, err) {
            if (updLabel.updState === "running")
                return;
            if (err !== "") {
                updLabel.updState = "error";
                return;
            }
            updLabel.latest = latest;
            updLabel.updState = Upd.vnum(latest) > Upd.vnum(page.appVersion) ? "newer" : "current";
        });
    }

    // update.sh --download plasmoid: loslösen von Plasma (die Shell wird dabei neu gestartet), Ausgabe nach /tmp/fsn-update.log
    function startUpdate() {
        var script = decodeURIComponent(String(Qt.resolvedUrl("../scripts/update.sh")).replace(/^file:\/\//, ""));
        updLabel.updState = "running";
        exec.connectSource("[ -f " + shq(script) + " ] && setsid -f bash " + shq(script) + " --download plasmoid >/tmp/fsn-update.log 2>&1 </dev/null"
                           + " || echo NOSCRIPT # FSN-UPDATE");
    }
    Component.onCompleted: checkUpdate()

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source);
            if (source.indexOf("FSN-UPDWATCH") !== -1) {
                // Watchdog: Skript beendet, Zustand aber noch „running“ (kein Plasma-Neustart erfolgt) → neu prüfen
                if (String(data["stdout"] || "").indexOf("DEAD") !== -1 && updLabel.updState === "running")
                    page.checkUpdate();
                return;
            }
            if (source.indexOf("FSN-UPDATE") !== -1 && String(data["stdout"] || "").indexOf("NOSCRIPT") !== -1) {
                updLabel.updState = "error";                         // update.sh nicht installiert (z. B. per .plasmoid-Datei): Release-Seite öffnen
                Qt.openUrlExternally(page.releasesUrl);
            }
        }
    }

    // Watchdog: Alle 20 s solange „running“ prüfen, ob update.sh noch läuft (pgrep; die Klammer verhindert den Selbst-Treffer)
    Timer {
        interval: 20000
        running: updLabel.updState === "running"
        repeat: true
        onTriggered: exec.connectSource("pgrep -f 'update[.]sh --download' >/dev/null 2>&1 && echo ALIVE || echo DEAD # FSN-UPDWATCH")
    }

    Kirigami.FormLayout {
        QQC2.Label {
            id: updLabel
            Kirigami.FormData.label: i18n("Updates:")
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            wrapMode: Text.WordWrap
            // updState: checking | newer | current | error | running
            property string updState: "checking"
            property string latest: ""
            textFormat: Text.StyledText
            linkColor: Kirigami.Theme.linkColor
            text: updState === "checking" ? i18n("Checking for updates …")
                : updState === "running" ? i18n("Downloading and installing … Plasma restarts afterwards.")
                : updState === "newer" ? "<a href='install'>" + i18n("Version %1 available – install now", latest) + "</a>"
                : updState === "current" ? i18n("Latest version already installed")
                : "<a href='releases'>" + i18n("Update check failed – open releases page") + "</a>"
            onLinkActivated: link => {
                if (link === "install")
                    page.startUpdate();
                else
                    Qt.openUrlExternally(page.releasesUrl);
            }
            HoverHandler { cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor }
        }

        QQC2.Button {
            icon.name: "view-refresh"
            text: i18n("Check for updates …")
            enabled: updLabel.updState !== "checking" && updLabel.updState !== "running"
            onClicked: page.checkUpdate()
        }

        QQC2.CheckBox {
            id: autoUpdateBox
            text: i18n("Check for updates automatically")
        }
    }
}
