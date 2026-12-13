// Free Sticky Notes 1.18.5 - KWin-Skript: gibt Position/Größe aller Notizfenster aus und setzt "immer im Hintergrund" für gepinnte Notizen.
// Fenster der Notizen haben den Titel "FSN:<id>". Ausgabe: "FSNPOS id,x,y,w,h;id,x,y,w,h"
var out = [];
// gepinnte Notizen: Sollpositionen (vom Aufrufer als FSN_PINS vorangestellt)
var pinPos = {};
try {
    String(typeof FSN_PINS !== "undefined" ? FSN_PINS : "").split(";").forEach(function (e) {
        var f = e.split(",");
        if (f.length === 3) pinPos[f[0]] = { x: parseInt(f[1]), y: parseInt(f[2]) };
    });
} catch (e1) {}
var list = (typeof workspace.windowList === "function") ? workspace.windowList() : workspace.clientList();
for (var i = 0; i < list.length; ++i) {
    var w = list[i];
    var m = /^FSN:([a-z0-9]+)/.exec(w.caption || "");
    if (m) {
        // Notizfenster nicht in der Taskleiste/im Fensterwechsler zeigen (sie trügen nur das Plasma-Symbol)
        try { if (!w.skipTaskbar) w.skipTaskbar = true; } catch (e5) {}
        try { if (!w.skipSwitcher) w.skipSwitcher = true; } catch (e6) {}
        // Titel "FSN:<id>:P" = auf den Desktop gepinnt -> immer im Hintergrund (hinter normalen Fenstern)
        var pinned = /:P$/.test(w.caption || "");
        try { if (w.keepBelow !== pinned) w.keepBelow = pinned; } catch (e0) {}
        // Titel "FSN:<id>:T" = immer im Vordergrund
        var onTop = /:T$/.test(w.caption || "");
        try { if (w.keepAbove !== onTop) w.keepAbove = onTop; } catch (e4) {}
        var g = w.frameGeometry;
        // gepinnt und verschoben (z. B. Alt+Ziehen) -> zurück an die Sollposition
        var want = pinPos[m[1]];
        if (pinned && want && !isNaN(want.x) && !isNaN(want.y) && (Math.abs(g.x - want.x) > 1 || Math.abs(g.y - want.y) > 1)) {
            try {
                var ng = w.frameGeometry;      // Kopie ändern und zurückschreiben (so erwartet es KWin)
                ng.x = want.x;
                ng.y = want.y;
                w.frameGeometry = ng;
                g = w.frameGeometry;
            } catch (e2) {
                try { console.warn("FSNERR snapback " + e2); } catch (e3) {}
            }
        }
        out.push(m[1] + "," + Math.round(g.x) + "," + Math.round(g.y) + "," + Math.round(g.width) + "," + Math.round(g.height));
    }
}
var msg = "FSNPOS " + out.join(";");
try { console.warn(msg); } catch (e) {}
try { print(msg); } catch (e2) {}
