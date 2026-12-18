// Free Sticky Notes 1.18.5 - Mini-Markdown für Notizen (Vorschau, Checkboxen, Titel, Hilfsfunktionen)
// Unterstützt: # Überschriften, **fett**, *kursiv*, ~~durchgestrichen~~, `code`, - Listen, 1. Listen,
//              - [ ] / - [x] Checkboxen, [Text](Ziel), automatische Links, ![](img:Name) bzw. ![](file:///...)
.pragma library

function esc(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

// URL für ein Bild: "img:name.png" -> Bilderordner, sonst unverändert
function imageUrl(ref, imgDirUrl) {
    ref = String(ref).trim();
    if (ref.indexOf("img:") === 0)
        return imgDirUrl + ref.substring(4);
    return ref;
}

// Namen aller eingebetteten Bilder (für die Größenabfrage); liefert die URLs
function imageRefs(src, imgDirUrl) {
    var out = [], seen = {};
    var re = /!\[[^\]]*\]\(([^)\s]+)\)/g, m;
    while ((m = re.exec(String(src))) !== null) {
        var u = imageUrl(m[1], imgDirUrl);
        if (!seen[u]) { seen[u] = true; out.push(u); }
    }
    return out;
}

// Inline-Formatierung einer (bereits nicht escapten) Zeile
function inline(line, o) {
    var holders = [];
    function hold(html) { holders.push(html); return "\u0001" + (holders.length - 1) + "\u0002"; }

    // Bilder
    line = line.replace(/!\[([^\]]*)\]\(([^)\s]+)\)/g, function (all, alt, ref) {
        var url = imageUrl(ref, o.imgDirUrl);
        var sz = (o.sizes && o.sizes[url]) || (o.sizeOf ? o.sizeOf(url) : null);
        var w = o.maxWidth > 0 ? o.maxWidth : 0;
        if (sz && sz.w > 0)
            w = (w > 0) ? Math.min(w, sz.w) : sz.w;
        return hold('<img src="' + esc(url) + '"' + (w > 0 ? ' width="' + Math.round(w) + '"' : "") + '>');
    });
    // Links [Text](Ziel)
    line = line.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, function (all, text, url) {
        return hold('<a href="' + esc(url) + '" style="color:' + o.linkColor + '">' + esc(text) + "</a>");
    });
    // Code
    line = line.replace(/`([^`]+)`/g, function (all, c) { return hold("<code>" + esc(c) + "</code>"); });
    // freie URLs
    line = line.replace(/(^|[\s(])((?:https?|ftp):\/\/[^\s<)]+|file:\/\/\/[^\s<)]+)/g, function (all, pre, url) {
        return pre + hold('<a href="' + esc(url) + '" style="color:' + o.linkColor + '">' + esc(url) + "</a>");
    });
    line = esc(line);
    line = line.replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
               .replace(/(^|[^*\w])\*([^*\s][^*]*)\*/g, "$1<i>$2</i>")
               .replace(/(^|[^\w])_([^_\s][^_]*)_(?!\w)/g, "$1<i>$2</i>")
               .replace(/~~([^~]+)~~/g, "<s>$1</s>");
    return line.replace(/\u0001(\d+)\u0002/g, function (all, i) { return holders[parseInt(i)]; });
}

// Quelltext -> HTML für Text{ textFormat: RichText }.
// o: { fontSize, imgDirUrl, sizes: {url:{w,h}}, maxWidth, linkColor }
function toHtml(src, o) {
    o = o || {};
    o.linkColor = o.linkColor || "#0b5cad";
    var fs = o.fontSize || 15;
    var lines = String(src).split("\n");
    var out = [];
    for (var i = 0; i < lines.length; ++i) {
        var l = lines[i];
        var m;
        if (l.trim() === "") { out.push(o.editable ? "<div><br></div>" : "<br>"); continue; }
        if ((m = /^(#{1,3})\s+(.*)$/.exec(l))) {
            var scale = [1.5, 1.3, 1.15][m[1].length - 1];
            if (o.editable)
                out.push('<div><span style="font-size:' + Math.round(fs * scale) + 'px;font-weight:700">' + inline(m[2], o) + "</span></div>");
            else
                out.push('<div style="font-size:' + Math.round(fs * scale) + 'px"><b>' + inline(m[2], o) + "</b></div>");
        } else if ((m = /^(\s*)[-*+]\s+\[([ xX])\]\s?(.*)$/.exec(l))) {
            var done = m[2] !== " ";
            if (o.editable) {
                out.push("<div>" + (done ? "\u2611 " : "\u2610 ") + inline(m[3], o) + "</div>");
                continue;
            }
            var ind = new Array(Math.floor(m[1].length / 2) + 1).join("&nbsp;&nbsp;&nbsp;&nbsp;");
            out.push("<div>" + ind + '<a href="fsn:chk:' + i + '" style="text-decoration:none;color:' + (o.textColor || "#222222") + '">' + (done ? "&#9745;" : "&#9744;") + "</a>&nbsp;"
                     + (done ? "<s>" + inline(m[3], o) + "</s>" : inline(m[3], o)) + "</div>");
        } else if ((m = /^(\s*)[-*+]\s+(.*)$/.exec(l))) {
            if (o.editable) {
                out.push("<div>\u2022 " + inline(m[2], o) + "</div>");
                continue;
            }
            var ind2 = new Array(Math.floor(m[1].length / 2) + 1).join("&nbsp;&nbsp;&nbsp;&nbsp;");
            out.push("<div>" + ind2 + "&bull;&nbsp;" + inline(m[2], o) + "</div>");
        } else if ((m = /^(\s*)(\d+)[.)]\s+(.*)$/.exec(l))) {
            out.push("<div>" + m[2] + ".&nbsp;" + inline(m[3], o) + "</div>");
        } else {
            out.push("<div>" + inline(l, o) + "</div>");
        }
    }
    return out.join("");
}

// Checkbox in Zeile idx umschalten
function toggleCheck(src, idx) {
    var lines = String(src).split("\n");
    if (idx < 0 || idx >= lines.length)
        return src;
    lines[idx] = lines[idx].replace(/^(\s*[-*+]\s+)\[([ xX])\]/, function (all, pre, c) {
        return pre + (c === " " ? "[x]" : "[ ]");
    });
    return lines.join("\n");
}

// Erste sinnvolle Zeile als Titel, ohne Markdown-Zeichen
function titleLine(src) {
    var lines = String(src).split("\n");
    for (var i = 0; i < lines.length; ++i) {
        var l = lines[i].trim();
        if (l === "")
            continue;
        l = l.replace(/!\[[^\]]*\]\([^)]*\)/g, "[Bild]")
             .replace(/^[\u2022\u2610\u2611]\s+/, "")
             .replace(/^#{1,6}\s+/, "")
             .replace(/^[-*+]\s+\[[ xX]\]\s*/, "")
             .replace(/^[-*+]\s+/, "")
             .replace(/\[\]\([^)]*\)/g, "")
             .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
             .replace(/(\*\*|__|~~|`)/g, "")
             .replace(/(^|\s)[*_]([^*_]+)[*_](?=\s|$)/g, "$1$2")
             .trim();
        if (l !== "")
            return l;
    }
    return "";
}

// Zeilenbeginn/-ende zur Position pos
function lineBounds(text, pos) {
    var s = String(text);
    var a = s.lastIndexOf("\n", pos - 1) + 1;
    var b = s.indexOf("\n", pos);
    if (b < 0) b = s.length;
    return { start: a, end: b };
}

// Präfix einer Zeile umschalten. kinds: "h" (# ), "ul" (- ), "chk" (- [ ] )
// Liefert { start, removeLen, insert } (Löschen ab start, dann einfügen) – für ta.remove/insert (Undo bleibt erhalten)
function prefixEdit(text, pos, kind) {
    var b = lineBounds(text, pos);
    var line = String(text).substring(b.start, b.end);
    var cur = "";
    var m;
    if ((m = /^#{1,6}\s+/.exec(line))) cur = "h";
    else if ((m = /^\s*[-*+]\s+\[[ xX]\]\s?/.exec(line))) cur = "chk";
    else if ((m = /^\s*[-*+]\s+/.exec(line))) cur = "ul";
    var removeLen = m ? m[0].length : 0;
    var want = { h: "# ", ul: "- ", chk: "- [ ] " }[kind];
    return { start: b.start, removeLen: removeLen, insert: (cur === kind) ? "" : want };
}

// Auswahl mit Marker umschließen oder (falls schon umschlossen) entfernen.
// Liefert { unwrap: bool, ... } – Anwendung per remove/insert in QML.
function wrapInfo(text, a, b, marker) {
    var s = String(text);
    var ml = marker.length;
    if (a >= ml && s.substr(a - ml, ml) === marker && s.substr(b, ml) === marker)
        return { unwrap: true, a: a, b: b, ml: ml };
    if (b - a >= 2 * ml && s.substr(a, ml) === marker && s.substr(b - ml, ml) === marker)
        return { unwrap: true, inner: true, a: a, b: b, ml: ml };
    return { unwrap: false, a: a, b: b, ml: ml };
}

var imageExt = ["png", "jpg", "jpeg", "gif", "bmp", "webp", "svg"];
function isImageFile(name) {
    var m = /\.([A-Za-z0-9]+)$/.exec(String(name));
    return !!m && imageExt.indexOf(m[1].toLowerCase()) >= 0;
}

// Markdown-Quelltext für den Export: img:-Verweise auf absolute file://-Pfade umstellen
function exportMarkdown(src, imgDirUrl) {
    return String(src).replace(/\]\(img:([^)\s]+)\)/g, function (all, n) { return "](" + imgDirUrl + n + ")"; });
}

// ---- Rich-Text-Editor (ab 1.18.5): Notizen werden als HTML gespeichert ----
function looksHtml(s) {
    return /^\s*<(!DOCTYPE|html)/i.test(String(s));
}

// Qt-HTML für die Speicherung: ohne fest eingebaute Schrift, ohne <meta>, Nicht-ASCII als &#…; (kodierungssicher)
// Zeilen der Form |a|b| (zwei oder mehr hintereinander) im Editor-HTML in eine Tabelle umwandeln; null = nichts zu tun
function tablesToHtml(html) {
    var re = /<p\b[^>]*>([\s\S]*?)<\/p>/gi, m, blocks = [];
    while ((m = re.exec(html)) !== null) {
        var plain = m[1].replace(/<[^>]+>/g, "").replace(/&nbsp;|&#160;/g, " ").trim();
        blocks.push({ start: m.index, end: m.index + m[0].length, inner: m[1], row: /^\|.*\|$/.test(plain),
                      sep: /^[\s|:\-]+$/.test(plain) && plain.indexOf("-") >= 0 });
    }
    var out = "", last = 0, changed = false, i = 0;
    while (i < blocks.length) {
        if (!blocks[i].row) { ++i; continue; }
        var j = i;
        while (j + 1 < blocks.length && blocks[j + 1].row && /^\s*$/.test(html.substring(blocks[j].end, blocks[j + 1].start))) ++j;
        if (j > i) {
            var rows = [], first = true;
            for (var k = i; k <= j; ++k) {
                if (blocks[k].sep) continue;
                var parts = blocks[k].inner.split("|");
                parts = parts.slice(1, parts.length - 1);
                var tag = first ? "th" : "td";
                rows.push("<tr>" + parts.map(function (c) { return "<" + tag + ">" + c.trim() + "</" + tag + ">"; }).join("") + "</tr>");
                first = false;
            }
            out += html.substring(last, blocks[i].start) + '<table border="1" cellspacing="0" cellpadding="4">' + rows.join("") + "</table>";
            last = blocks[j].end;
            changed = true;
        }
        i = j + 1;
    }
    return changed ? out + html.substring(last) : null;
}

// Tabellen im Editor-HTML wieder in |a|b|-Textzeilen verwandeln (zum Bearbeiten: Zeilen/Spalten ergänzen oder löschen); null = keine Tabelle
function tablesToText(html) {
    var changed = false;
    var out = String(html).replace(/<table\b[\s\S]*?<\/table>/gi, function (t) {
        var rows = t.match(/<tr\b[\s\S]*?<\/tr>/gi) || [], ps = [];
        rows.forEach(function (r) {
            var cells = (r.match(/<t[dh]\b[\s\S]*?<\/t[dh]>/gi) || []).map(function (c) {
                return c.replace(/^<t[dh]\b[^>]*>/i, "").replace(/<\/t[dh]>$/i, "").replace(/<\/?p\b[^>]*>/gi, "").trim();
            });
            if (cells.length)
                ps.push("<p>|" + cells.join("|") + "|</p>");
        });
        changed = true;
        return ps.join("\n");
    });
    return changed ? out : null;
}

function cleanHtml(html) {
    var h = String(html).replace(/<body style="[^"]*">/i, "<body>").replace(/<meta\b[^>]*>/gi, "");
    return h.replace(/[^\x00-\x7f]/gu, function (c) { return "&#" + c.codePointAt(0) + ";"; });
}

// cp1252-Sonderzeichen (0x80-0x9f) -> Bytewert, für die Reparatur von "UTF-8 als Latin-1/cp1252 gelesen"
var CP1252 = { 0x20ac: 0x80, 0x201a: 0x82, 0x0192: 0x83, 0x201e: 0x84, 0x2026: 0x85, 0x2020: 0x86, 0x2021: 0x87,
               0x02c6: 0x88, 0x2030: 0x89, 0x0160: 0x8a, 0x2039: 0x8b, 0x0152: 0x8c, 0x017d: 0x8e, 0x2018: 0x91,
               0x2019: 0x92, 0x201c: 0x93, 0x201d: 0x94, 0x2022: 0x95, 0x2013: 0x96, 0x2014: 0x97, 0x02dc: 0x98,
               0x2122: 0x99, 0x0161: 0x9a, 0x203a: 0x9b, 0x0153: 0x9c, 0x017e: 0x9e, 0x0178: 0x9f };

// Repariert verstümmelte UTF-8-Zeichen (z. B. "Ã¢Â™Âª" statt ♪; auch mehrfach verstümmelt)
function demojibake(str) {
    var cont = "[\\u0080-\\u00bf\\u0152\\u0153\\u0160\\u0161\\u0178\\u017d\\u017e\\u0192\\u02c6\\u02dc\\u2013\\u2014\\u2018-\\u201a\\u201c-\\u201e\\u2020-\\u2022\\u2026\\u2030\\u2039\\u203a\\u20ac\\u2122]";
    var re = new RegExp("[\\u00c2-\\u00f4]" + cont + "{1,3}", "g");
    var h = String(str);
    for (var pass = 0; pass < 3; ++pass) {
        var changed = false;
        h = h.replace(re, function (m) {
            var enc = "";
            for (var i = 0; i < m.length; ++i) {
                var c = m.charCodeAt(i);
                var by = c < 256 ? c : CP1252[c];
                if (by === undefined) return m;
                enc += "%" + (by < 16 ? "0" : "") + by.toString(16);
            }
            try { var d = decodeURIComponent(enc); changed = true; return d; } catch (e) { return m; }
        });
        if (!changed) break;
    }
    return h;
}

// Gespeichertes Editor-HTML laden: <meta> entfernen, Entitäten >127 auflösen, Verstümmelungen reparieren
function fixHtml(html) {
    var h = String(html).replace(/<meta\b[^>]*>/gi, "");
    h = h.replace(/&#(\d+);/g, function (m, n) { var c = parseInt(n); return c > 127 ? String.fromCodePoint(c) : m; });
    return demojibake(h);
}

// Qt-HTML (aus dem Editor) -> Klartext-Spiegel: Zeilen, **fett**, *kursiv*, [Text](URL), ![](img:NAME)
function htmlToPlain(html, fs) {
    fs = fs || 0;
    var h = String(html);
    var b = h.indexOf("<body");
    if (b >= 0) h = h.substring(h.indexOf(">", b) + 1);
    h = h.replace(/<\/body>[\s\S]*$/i, "");
    h = h.replace(/>\s*\n\s*</g, "><");
    h = h.replace(/<img\b[^>]*src="(?:image:\/\/icon\/|[^"]*\/icons\/)[^"]*"[^>]*>/gi, "");   // Dateisymbole sind nur Anzeige
    h = h.replace(/<a\b[^>]*>(?:\s|&nbsp;|&#8201;|<(?!\/?a\b)[^>]+>)*<\/a>/gi, "");        // Link, der nur das Symbol enthielt (Qt teilt ihn in zwei Blöcke)
    h = h.replace(/<img\b[^>]*src="([^"]*)"[^>]*>/gi, function (m, src) {
        return "![](img:" + src.substring(src.lastIndexOf("/") + 1) + ")";
    });
    h = h.replace(/<a\b[^>]*href="([^"]*)"[^>]*>([\s\S]*?)<\/a>/gi, function (m, href, inner) {
        return "[" + inner.replace(/<[^>]+>/g, "") + "](" + href + ")";
    });
    h = h.replace(/<span style="([^"]*)">([^<]*)<\/span>/gi, function (m, st, t, off, whole) {
        if (t === "") return "";
        var bold = /font-weight:\s*(600|700|bold)/.test(st), it = /font-style:\s*italic/.test(st);
        var strike = /text-decoration:[^;]*line-through/.test(st), code = /font-family:[^;]*(monospace|courier|mono)/i.test(st);
        var px = /font-size:\s*(\d+)px/.exec(st);
        if (bold && px && fs > 0 && parseInt(px[1]) >= fs * 1.1 && /<(p|div|h\d)\b[^>]*>\s*$/i.test(whole.substring(0, off))) {
            var r = parseInt(px[1]) / fs;                    // Überschrift (ganze Zeile fett und größer) -> # / ## / ###
            return (r >= 1.4 ? "# " : (r >= 1.22 ? "## " : "### ")) + t;
        }
        if (code) t = "`" + t + "`";
        if (strike) t = "~~" + t + "~~";
        if (bold && it) return "***" + t + "***";
        if (bold) return "**" + t + "**";
        if (it) return "*" + t + "*";
        return t;
    });
    h = h.replace(/<table\b[\s\S]*?<\/table>/gi, function (t) {      // Tabelle -> Zeilen | a | b | (Trennzeile ergänzt der Abgleich beim Schreiben der .md)
        var rows = t.match(/<tr\b[\s\S]*?<\/tr>/gi) || [], lines = [];
        for (var r = 0; r < rows.length; ++r) {
            var cells = (rows[r].match(/<t[dh]\b[\s\S]*?<\/t[dh]>/gi) || []).map(function (c) {
                return c.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim().replace(/\|/g, "\\|");
            });
            if (cells.length === 0) continue;
            lines.push("| " + cells.join(" | ") + " |");
        }
        return lines.join("\n") + "\n";
    });
    h = h.replace(/<\/(p|div|h\d|li)>/gi, "\n").replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "");
    h = h.replace(/&#(\d+);/g, function (m, n) { return String.fromCodePoint(parseInt(n)); });
    h = h.replace(/&nbsp;/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&amp;/g, "&");
    h = h.replace(/[\u200b\ufffc]/g, "").replace(/\u2029/g, "\n");
    return h.replace(/^\n+/, "").replace(/\n+$/, "").replace(/\n{3,}/g, "\n\n");
}

function escHtml(s) {
    return String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
