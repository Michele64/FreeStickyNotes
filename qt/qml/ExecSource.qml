import QtQuick

// Ersatz für Plasma's "executable"-DataSource: führt Shell-Befehle über das Python-Backend aus
Item {
    id: es
    property string engine: ""
    property var connectedSources: []
    signal newData(string source, var data)
    property var pending: ({})

    function connectSource(cmd) {
        pending[cmd] = (pending[cmd] || 0) + 1;
        if (backend)
            backend.run(cmd);
    }
    function disconnectSource(cmd) {}

    Connections {
        target: backend
        function onFinished(cmd, out, code) {
            if (!es.pending[cmd])
                return;
            es.pending[cmd]--;
            es.newData(cmd, { "stdout": out, "exit code": code });
        }
    }
}
