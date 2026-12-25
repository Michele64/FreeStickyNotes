// Free Sticky Notes – automatische Update-Prüfung mit Benachrichtigung (nur Plasmoid; die Qt-App macht das in app.py)
// Prüft 15 s nach dem Start und danach alle 12 Stunden; meldet jede neue Version einmal pro Sitzung (nach einem Neustart von Plasma wieder).
import QtQuick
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

    // Klick auf den Menüeintrag: neue Version vorhanden = gleich installieren, sonst die Einstellungen öffnen (dort steht unter „Über“ der Update-Stand)
    function actionClicked() {
        if (un.updState === "newer") {
            un.updState = "running";
            un.install();
        } else if (un.updState !== "running") {
            var cfgAction = Plasmoid.internalAction("configure");
            if (cfgAction)
                cfgAction.trigger();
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
            if (source.indexOf("FSN-UPDWATCH") !== -1) {
                // Watchdog: update.sh läuft nicht mehr, aber der Zustand steht noch auf „running“
                // (Skript endete ohne Plasma-Neustart, z. B. „bereits die neueste Version“) → zurücksetzen und neu prüfen
                if (String(data["stdout"] || "").indexOf("DEAD") !== -1 && un.updState === "running") {
                    un.updState = "unknown";
                    un.query(false);
                }
                return;
            }
            if (source.indexOf("FSN-UPDATE") !== -1 && String(data["stdout"] || "").indexOf("NOSCRIPT") !== -1) {
                un.updState = "newer";
                Qt.openUrlExternally(Upd.RELEASES_URL);
            }
        }
    }

    // Watchdog: Alle 20 s solange „running“ prüfen, ob update.sh noch läuft (pgrep; die Klammer verhindert den Selbst-Treffer)
    Timer {
        interval: 20000
        running: un.updState === "running"
        repeat: true
        onTriggered: exec.connectSource("pgrep -f 'update[.]sh --download' >/dev/null 2>&1 && echo ALIVE || echo DEAD # FSN-UPDWATCH")
    }

    Timer { interval: 15000; running: un.enabled; repeat: false; onTriggered: un.check() }
    Timer { interval: 12 * 3600 * 1000; running: un.enabled; repeat: true; onTriggered: un.check() }
}
