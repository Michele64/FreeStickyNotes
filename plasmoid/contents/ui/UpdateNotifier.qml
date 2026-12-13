// Free Sticky Notes – automatische Update-Prüfung mit Benachrichtigung (nur Plasmoid; die Qt-App macht das in app.py)
// Prüft 45 s nach dem Start und danach alle 12 Stunden; meldet jede neue Version einmal pro Sitzung (nach einem Neustart von Plasma wieder).
import QtQuick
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

    function shq(str) {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    function check() {
        if (!un.enabled)
            return;
        Upd.fetchLatest(function (latest, err) {
            if (err !== "" || Upd.vnum(latest) <= Upd.vnum(un.appVersion))
                return;
            if (un.notified[latest])
                return;
            un.notified[latest] = true;
            un.notify(latest);
        });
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
            if (source.indexOf("FSN-UPDATE") !== -1 && String(data["stdout"] || "").indexOf("NOSCRIPT") !== -1)
                Qt.openUrlExternally(Upd.RELEASES_URL);
        }
    }

    Timer { interval: 45000; running: un.enabled; repeat: false; onTriggered: un.check() }
    Timer { interval: 12 * 3600 * 1000; running: un.enabled; repeat: true; onTriggered: un.check() }
}
