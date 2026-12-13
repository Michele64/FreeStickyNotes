.pragma library
// Update-Prüfung des Plasmoids: neueste veröffentlichte Version bei GitHub (Release-Tag vX.Y.Z mit ZIP-Datei)
var RELEASES_URL = "https://github.com/Michele64/FreeStickyNotes/releases/latest";
var API = "https://api.github.com/repos/Michele64/FreeStickyNotes/releases?per_page=30";

function vnum(v) {
    var p = String(v).split(".");
    return (Number(p[0]) || 0) * 1000000 + (Number(p[1]) || 0) * 1000 + (Number(p[2]) || 0);
}

// callback(version, fehler): version = "" bei Fehler
function fetchLatest(callback) {
    var xhr = new XMLHttpRequest();
    xhr.onreadystatechange = function () {
        if (xhr.readyState !== XMLHttpRequest.DONE)
            return;
        try {
            if (xhr.status !== 200)
                throw new Error("HTTP " + xhr.status);
            var rels = JSON.parse(xhr.responseText), best = "";
            for (var i = 0; i < rels.length; ++i) {
                var r = rels[i], m = /^v(\d+\.\d+\.\d+)$/.exec(r.tag_name || "");
                if (!m || r.draft || r.prerelease)
                    continue;
                var hasZip = false;
                for (var k = 0; k < (r.assets || []).length; ++k)
                    if (r.assets[k].name === "FreeStickyNotes-" + m[1] + ".zip")
                        hasZip = true;
                if (hasZip && (best === "" || vnum(m[1]) > vnum(best)))
                    best = m[1];
            }
            if (best === "")
                throw new Error("no release");
            callback(best, "");
        } catch (e) {
            callback("", String(e));
        }
    };
    xhr.open("GET", API);
    xhr.setRequestHeader("Accept", "application/vnd.github+json");
    xhr.send();
}
