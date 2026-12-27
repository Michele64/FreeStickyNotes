// lyrics.js - Reine JS-Funktionen der Liedtext-Funktion fuers Plasmoid.
// Kein i18n hier (JS-Module haben kein i18n): uebersetzte Texte werden von
// main.qml uebergeben. Getestet ueber QJSEngine (siehe Testlauf in der Entwicklung).
// Achtung: make_qt.py uebernimmt diese Datei nicht in die Qt-App (dort läuft
// der Python-Controller scripts/lyrics.py).

// ---------------------------------------------------------------- HTML
function esc(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
           .replace(/"/g, "&quot;").replace(/'/g, "&#x27;");
}

// ---------------------------------------------------------------- LRC
var LRC_RE = /^((?:\[\d+:\d+(?:[.:]\d+)?\])+)(.*)$/;

function parseLrc(text) {
    // sortierte [[ms, zeile], ...] oder null (Port von parse_lrc in lyrics.py)
    var stamps = [];
    var lines = String(text).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var m = LRC_RE.exec(lines[i].trim());
        if (!m) continue;
        var txt = m[2].trim();
        var re = /\[(\d+):(\d+(?:[.:]\d+)?)\]/g, mm;
        while ((mm = re.exec(m[1])) !== null) {
            var sec = parseFloat(mm[2].replace(":", "."));
            stamps.push([Math.round((parseInt(mm[1], 10) * 60 + sec) * 1000), txt]);
        }
    }
    if (!stamps.length) return null;
    stamps.sort(function (a, b) { return a[0] - b[0]; });
    return stamps;
}

// ---------------------------------------------------------------- MPRIS-Parsing (gdbus-Ausgaben)
function unquote(s) {
    // GVariant-Escapes aufloesen (\' \" \\ \n \r \t)
    return s.replace(/\\(.)/g, function (m, c) {
        return c === "n" ? "\n" : c === "r" ? "\r" : c === "t" ? "\t" : c;
    });
}

// Ausgabe des Namen+Status-Kommandos:
//   == org.mpris.MediaPlayer2.vlc
//   ('Playing',)
//   == org.mpris.MediaPlayer2.deadbeef
//   ('Paused',)
function parseNamesStatuses(out) {
    var res = [], cur = null;
    var lines = String(out).split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i];
        if (line.indexOf("== ") === 0) {
            cur = { name: line.substring(3).trim(), status: "", url: "", contentType: "" };
            res.push(cur);
        } else if (cur) {
            // Status nur aus der PlaybackStatus-Zeile ((<'Playing'>,) bzw. ('Playing',)) – nicht aus Metadaten-Zeilen
            var m = /^\s*\(<?'(\w+)'/.exec(line);
            if (m) cur.status = m[1];
            // GVariant-Textformat: Werte mit Apostroph stehen in doppelten Anfuehrungszeichen
            var u = /'xesam:url':\s*<(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")>?/.exec(line);
            if (u) cur.url = unquote(u[1] !== undefined ? u[1] : u[2]);
            var c = /'xesam:contentType':\s*<(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")>?/.exec(line);
            if (c) cur.contentType = unquote(c[1] !== undefined ? c[1] : c[2]);
        }
    }
    return res;
}

// Metadaten (Port der Regexes aus get_metadata in lyrics.py)
function parseMetadata(out) {
    out = String(out);
    function strProp(key) {
        // GVariant-Textformat: Werte mit Apostroph stehen in doppelten Anfuehrungszeichen
        var re = new RegExp("'" + key + "':\\s*<(?:'((?:[^'\\\\]|\\\\.)*)'|\"((?:[^\"\\\\]|\\\\.)*)\")>");
        var m = re.exec(out);
        if (!m) return "";
        return unquote(m[1] !== undefined ? m[1] : m[2]);
    }
    var meta = { title: strProp("xesam:title"), album: strProp("xesam:album"), url: strProp("xesam:url"),
                 artist: "", length_ms: null, contentType: strProp("xesam:contentType") };
    var m = /'xesam:artist':\s*<\[((?:[^\]]*))\]/.exec(out);
    if (m) {
        var artists = [], re = /'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"/g, a;
        while ((a = re.exec(m[1])) !== null) artists.push(unquote(a[1] !== undefined ? a[1] : a[2]));
        meta.artist = artists.join(", ");
    }
    m = /'mpris:length':\s*<(?:int64|uint64)?\s*(\d+)>/.exec(out);
    if (m) meta.length_ms = Math.floor(parseInt(m[1], 10) / 1000);
    return meta;
}

// Position in ms (MPRIS liefert Mikrosekunden)
function parsePosition(out) {
    var m = /<\s*(?:[a-z0-9]+\s+)?(\d+)/.exec(String(out));
    return m ? Math.floor(parseInt(m[1], 10) / 1000) : null;
}

// ---------------------------------------------------------------- Audio-Erkennung
// Verarbeitet wird nur eindeutiges Audio: Content-Type "audio/..." oder bekannte
// Audio-Endung. Alles andere (Video, unbekannte Quelle, ohne Angabe) wird ignoriert.
var AUDIO_EXTS = ["mp3", "flac", "ogg", "oga", "opus", "wav", "m4a", "aac", "wma",
                  "aif", "aiff", "ape", "mpc", "wv", "spx", "mid", "midi", "amr", "au"];
function isAudio(url, contentType) {
    if (contentType) return String(contentType).toLowerCase().indexOf("audio/") === 0;
    var m = /\.([A-Za-z0-9]+)(?:[?#].*)?$/.exec(String(url || ""));
    return !!m && AUDIO_EXTS.indexOf(m[1].toLowerCase()) >= 0;
}

// ---------------------------------------------------------------- Metadaten-Fallback
// Platzhalter, die manche Player fuer fehlende Tags melden – als leer behandeln
// (Port von PLACEHOLDER_ARTIST/PLACEHOLDER_TITLE und meta_from_filename in lyrics.py).
var PLACEHOLDER_ARTIST = { "unknown artist": 1, "unknown": 1, "unbekannt": 1,
                           "unknown interpret": 1, "interpret unbekannt": 1, "unknown artists": 1 };
var PLACEHOLDER_TITLE = { "unknown title": 1, "untitled": 1, "unbekannt": 1, "unknown": 1,
                          "no title": 1, "track": 1 };

function fileStem(path) {
    return String(path || "").replace(/^.*\//, "").replace(/\.[^.]+$/, "");
}

function metaFromFilename(path) {
    // Metadaten aus dem Dateinamen ableiten (fuer tag-lose Dateien):
    // 'Künstler - Titel' bzw. 'Künstler - NN Titel' (Tracknummer wird abgeschnitten).
    var stem = fileStem(path);
    var m = /^(.+?)\s+-\s+(?:\d{1,3}[\s.\-]+)?(.+)$/.exec(stem);
    if (!m) return { artist: "", title: "" };
    var artist = m[1].trim(), title = m[2].trim();
    if (/^\d{1,3}$/.test(artist)) return { artist: "", title: stem };   // '04 - Titel' ohne Künstler
    return { artist: artist, title: title };
}

function cleanMeta(meta, path) {
    // Platzhalter ('Unknown Artist' mancher Player) als leer behandeln, damit
    // Datei-Tags und Dateiname greifen koennen. Titel == Dateiname bleibt stehen,
    // wird aber im FTAGS-Schritt durch eine bessere Quelle ersetzt. Kopie zurueck.
    var out = {}, k;
    for (k in meta) out[k] = meta[k];
    var a = String(out.artist || "").trim();
    if (PLACEHOLDER_ARTIST[a.toLowerCase()]) out.artist = "";
    var t = String(out.title || "").trim();
    if (PLACEHOLDER_TITLE[t.toLowerCase()]) out.title = "";
    return out;
}


// ---------------------------------------------------------------- Textvergleich
// Port von _lyric_words/_lyrics_match (lyrics.py): Wortfolge ohne Zeitstempel, Ad-libs,
// Struktur-Marken und Satzzeichen. Dient der Entscheidung, ob ein Online-Treffer mit
// Wort-Zeitstempeln denselben Text zeigt wie die lokal eingebettete Fassung.
var LYRIC_MARKERS = /^(chorus|refrain|strophe|verse|bridge|intro|outro|prechorus|hook)$/;

function lyricWords(t) {
    var out = [], lines = String(t || "").toLowerCase().split("\n");
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].replace(/\[\d+:\d+(?:[.:]\d+)?\]/g, " ")
                            .replace(/\([^)]*\)/g, " ")
                            .replace(/\|:|\|/g, " ");
        var m = line.match(/[0-9a-z\u00c0-\u00ff']+/g);
        if (!m) continue;
        for (var k = 0; k < m.length; k++)
            if (!LYRIC_MARKERS.test(m[k])) out.push(m[k]);
    }
    return out;
}

function lyricsMatch(a, b, threshold) {
    if (threshold === undefined) threshold = 0.8;
    var la = lyricWords(a), lb = lyricWords(b), k;
    var wa = {}, wb = {}, na = 0, nb = 0, common = 0;
    for (k = 0; k < la.length; k++) if (!wa["w:" + la[k]]) { wa["w:" + la[k]] = 1; na++; }
    for (k = 0; k < lb.length; k++) if (!wb["w:" + lb[k]]) { wb["w:" + lb[k]] = 1; nb++; }
    if (!na || !nb) return false;
    for (k in wa) if (wb[k]) common++;
    return common / Math.min(na, nb) >= threshold;
}

// ---------------------------------------------------------------- Farbe (Port von _highlight_bg)
function rgbToHls(r, g, b) {
    var maxc = Math.max(r, g, b), minc = Math.min(r, g, b);
    var l = (minc + maxc) / 2.0;
    if (minc === maxc) return [0.0, l, 0.0];
    var s = l <= 0.5 ? (maxc - minc) / (maxc + minc) : (maxc - minc) / (2.0 - maxc - minc);
    var rc = (maxc - r) / (maxc - minc), gc = (maxc - g) / (maxc - minc), bc = (maxc - b) / (maxc - minc);
    var h;
    if (r === maxc) h = bc - gc;
    else if (g === maxc) h = 2.0 + rc - bc;
    else h = 4.0 + gc - rc;
    h = (h / 6.0) % 1.0;
    if (h < 0) h += 1.0;
    return [h, l, s];
}

function hlsValue(m1, m2, hue) {
    hue = hue % 1.0;
    if (hue < 0) hue += 1.0;
    if (hue < 1 / 6) return m1 + (m2 - m1) * hue * 6.0;
    if (hue < 0.5) return m2;
    if (hue < 2 / 3) return m1 + (m2 - m1) * (2 / 3 - hue) * 6.0;
    return m1;
}

function hlsToRgb(h, l, s) {
    if (s === 0.0) return [l, l, l];
    var m2 = l <= 0.5 ? l * (1.0 + s) : l + s - l * s;
    var m1 = 2.0 * l - m2;
    return [hlsValue(m1, m2, h + 1 / 3), hlsValue(m1, m2, h), hlsValue(m1, m2, h - 1 / 3)];
}

function hex2(v) {
    var s = Math.round(v).toString(16);
    return s.length < 2 ? "0" + s : s;
}

// Markierungsfarbe: Komplementaerton der Notizfarbe (Farbton + 0,5, hell);
// bei grauen/weisen Notizen dunkleres Grau. Port von _highlight_bg.
function highlightBg(color) {
    var raw = String(color || "#FFF59D").replace(/^#/, "");
    raw = raw.slice(-6);
    var r, g, b;
    try {
        r = parseInt(raw.substr(0, 2), 16) / 255.0;
        g = parseInt(raw.substr(2, 2), 16) / 255.0;
        b = parseInt(raw.substr(4, 2), 16) / 255.0;
        if (isNaN(r) || isNaN(g) || isNaN(b)) throw 0;
    } catch (e) {
        r = 1; g = 0.96; b = 0.62;
    }
    var hls = rgbToHls(r, g, b), h = hls[0], l = hls[1], s = hls[2];
    if (s < 0.08) {
        var v = Math.round(Math.max(0.45, l - 0.28) * 255);
        return "#" + hex2(v) + hex2(v) + hex2(v);
    }
    h = (h + 0.5) % 1.0;
    var rgb = hlsToRgb(h, 0.80, 0.65);
    return "#" + hex2(rgb[0] * 255) + hex2(rgb[1] * 255) + hex2(rgb[2] * 255);
}

// ---------------------------------------------------------------- Zeilen + Markierung
// Port von _lyric_rows + dem Text-Zweig aus _build. bg = Markierungsfarbe.
// words (optional) = [[zeilen_ms, [[wort_ms, wort], ...]], ...] aus dem lyricsfile von
// lrclib: das aktuelle Wort der markierten Zeile wird zusätzlich unterstrichen.
// Rueckgabe: {plain, html, offset, word} (offset = Dokumentposition der aktuellen Zeile
// oder -1, word = Index des aktuellen Worts oder -1)
function buildLyrics(head, text, synced, status, posMs, bg, words) {
    var wmap = {};
    if (words) {
        for (var wi = 0; wi < words.length; wi++) {
            if (words[wi] && words[wi].length > 1) wmap[String(words[wi][0])] = words[wi][1];
        }
    }
    var curMs = null;
    if (synced && status === "Playing" && posMs !== null && posMs !== undefined) {
        var past = null;
        for (var i = 0; i < synced.length; i++) {
            if (synced[i][0] <= posMs) past = synced[i][0];
            else break;
        }
        if (past !== null) curMs = past;
    }
    var rows = [];           // [klartext, html]
    var relOffset = -1;
    var curWord = -1;
    var pos = 0;
    var j = 0;               // Zeiger in synced fuer Zeilen ohne Stempel (z. B. SYLT)
    var lines = String(text).split("\n");
    for (var k = 0; k < lines.length; k++) {
        var line = lines[k];
        var m = LRC_RE.exec(line.trim());
        var disp, hit;
        if (m) {
            var stamps = [], re = /\[(\d+):(\d+(?:[.:]\d+)?)\]/g, mm;
            while ((mm = re.exec(m[1])) !== null) {
                var sec = parseFloat(mm[2].replace(":", "."));
                stamps.push(Math.round((parseInt(mm[1], 10) * 60 + sec) * 1000));
            }
            disp = m[2].trim();
            hit = curMs !== null && stamps.indexOf(curMs) >= 0;
            while (j < synced.length && stamps.indexOf(synced[j][0]) >= 0) j++;
        } else {
            disp = line;
            hit = false;
            if (synced && j < synced.length && disp.trim() === String(synced[j][1]).trim()) {
                hit = curMs !== null && synced[j][0] === curMs;
                j++;
            }
        }
        var shown = disp ? esc(disp) : "&nbsp;";
        if (hit && relOffset < 0) {
            relOffset = pos;
            var wl = curMs !== null ? wmap[String(curMs)] : null;
            if (wl && wl.length) {
                var joined = "", k2;
                for (k2 = 0; k2 < wl.length; k2++) joined += wl[k2][1];
                if (joined === disp) {
                    var idx = -1;
                    if (posMs !== null && posMs !== undefined) {
                        for (k2 = 0; k2 < wl.length; k2++) if (wl[k2][0] <= posMs) idx = k2;
                    }
                    if (idx >= 0) {
                        curWord = idx;
                        shown = "";
                        for (k2 = 0; k2 < wl.length; k2++)
                            shown += (k2 === idx ? "<u>" + esc(wl[k2][1]) + "</u>" : esc(wl[k2][1]));
                    }
                }
            }
            rows.push([disp, "<p style='margin:0;text-align:center'><b><span style='background-color:" + bg + "'>" +
                       shown + "</span></b></p>"]);
        } else {
            rows.push([disp, "<p style='margin:0;text-align:center'>" + shown + "</p>"]);
        }
        pos += (disp ? disp.length : 1) + 1;   // leere Zeile = &nbsp; = 1 Zeichen
    }
    var plain = head + "\n" + rows.map(function (r) { return r[0]; }).join("\n");
    var html = "<p>" + esc(head) + "</p>" + rows.map(function (r) { return r[1]; }).join("");
    var offset = relOffset >= 0 ? head.length + 1 + relOffset : -1;
    return { plain: plain, html: html, offset: offset, word: curWord };
}

// Info-Anzeige ohne Lyrics (Zeilen sind bereits uebersetzt): {plain, html}
function buildInfo(head, infoText, rows) {
    var plain = head + "\n" + infoText + (rows.length ? "\n" + rows.join("\n") : "");
    var html = "<p>" + esc(head) + "</p><p style='text-align:center'><i>" + esc(infoText) + "</i></p>" +
               rows.map(function (r) { return "<p style='text-align:center'>" + esc(r) + "</p>"; }).join("");
    return { plain: plain, html: html };
}

// Kein Player: {plain, html}
function buildNoPlayer(head, sub) {
    return { plain: head + "\n" + sub,
             html: "<p>" + esc(head) + "</p><p style='text-align:center'>" + esc(sub) + "</p>" };
}
