// GENERIERT von tools/make_qt.py - nicht von Hand ändern (Quelle: plasmoid/contents/ui/NoteDialog.qml)
/*
 * Ein einzelnes, frei verschiebbares Notizfenster (Version 1.39.12)
 *
 * Eigenständige Qt-Version (aus dem Plasmoid-Code generiert, tools/make_qt.py) - daher können
 * x/y hier direkt gesetzt und gespeichert werden.
 */
import QtQuick
import QtQml
import QtCore
import QtQuick.Controls as QQC2
import QtQuick.Shapes
import QtQuick.Effects
import QtQuick.Window
import "md.js" as MD
import "tr.js" as T

Window {
    id: dlg

    // Von main.qml gesetzt
    property var controller
    property int noteIndex: -1
    property string noteId: ""
    property color noteColor: "#FFF59D"
    // Farbe mit allgemeiner Farbintensität (Einstellung): Sättigung der Notizfarbe skaliert
    // Farbton der Stecknadel: Komplementärfarbe zur Notizfarbe (bei Grau: Rot)
    readonly property real pinHue: {
        var c = dlg.noteColor;
        return c.hslSaturation < 0.08 ? 0.0 : (c.hslHue + 0.5) % 1.0;
    }
    readonly property color paperColor: {
        var f = dlg.controller && dlg.controller.colorIntensity !== undefined ? dlg.controller.colorIntensity : 1;
        var c = dlg.noteColor;
        return Qt.hsla(c.hslHue, Math.min(1, c.hslSaturation * f), c.hslLightness, c.a);
    }
    // Transparenz des Papiers (Einstellung, 0–90 %): nur Hintergrund, Text bleibt deckend
    readonly property real paperAlpha: dlg.controller && dlg.controller.paperTransparency !== undefined
                                       ? 1 - dlg.controller.paperTransparency : 1
    function pa(c) { return Qt.rgba(c.r, c.g, c.b, c.a * dlg.paperAlpha); }
    property int fontSize: 15
    property bool pinned: false
    property bool syncFlag: false            // Notiz wird mit Nextcloud abgeglichen
    property bool notesFlag: true            // ... und zusätzlich mit der Notes-App (nur wirksam bei aktivem Notes-App-Abgleich)
    property bool listNote: false            // ein Fenster pro Listen-Ordner, reine Textdateien in Tabs
    property string listPath: ""             // Name des Listen-Ordners
    property string listFolderKey: ""
    property string listTabs: "[]"           // JSON: [{id, path, text}, ...]
    property var tabModel: []
    property int currentTab: -1
    property string currentFileId: ""
    property string currentFilePath: ""
    property bool tabInputVisible: false
    property string tabInputMode: "new"
    property string tabInputValue: ""
    property string tabInputFolderKey: ""
    property string tabInputFileId: ""
    property string tabInputFilePath: ""
    property string menuFolderKey: ""
    property string menuFileId: ""
    property string menuFilePath: ""
    property bool tabRebuild: false
    property real tabScrollMemory: 0
    readonly property bool notesMirrored: !listNote && syncFlag && notesFlag && controller.notesAppOn
    property bool alwaysTop: false           // immer im Vordergrund (dritter Zustand der Nadel)
    property int noteW: 280
    property int noteH: 260
    property string startText: ""      // Klartext-Spiegel (alte Notizen: Markdown)
    property string startHtml: ""      // Rich-Text der Notiz (ab 1.18.5)
    property string titleLine: MD.titleLine(startText)

    onListTabsChanged: if (listNote) rebuildTabs()
    function tabTitle(path) {
        return String(path || "").replace(/\.(txt|md|lst)$/i, "");
    }
    function tabById(id) {
        for (var i = 0; i < tabModel.length; ++i)
            if (tabModel[i] && tabModel[i].id === id)
                return tabModel[i];
        return null;
    }
    function rebuildTabs() {
        tabRebuild = true;
        var tabs = [];
        try { tabs = JSON.parse(listTabs || "[]"); } catch (e) { tabs = []; }
        if (!Array.isArray(tabs))
            tabs = [];
        // Tabs alfabetisch nach Dateiname (ohne Endung); Gross-/Kleinschreibung nur als Tiebreak
        tabs.sort(function (a, b) {
            var ta = tabTitle(a ? a.path : ""), tb = tabTitle(b ? b.path : "");
            return ta.toLowerCase().localeCompare(tb.toLowerCase()) || ta.localeCompare(tb);
        });
        var oldId = currentFileId, oldIndex = currentTab, found = -1;
        for (var i = 0; i < tabs.length; ++i)
            if (tabs[i] && tabs[i].id === oldId) { found = i; break; }
        if (found < 0 && tabs.length > 0)
            found = Math.max(0, Math.min(oldIndex < 0 ? 0 : oldIndex, tabs.length - 1));
        tabModel = tabs;
        currentTab = tabs.length ? found : -1;
        currentFileId = currentTab >= 0 ? String(tabs[currentTab].id || "") : "";
        currentFilePath = currentTab >= 0 ? String(tabs[currentTab].path || "") : "";
        loadCurrentTab(false);
        Qt.callLater(function () {
            tabView.contentX = tabScrollMemory;
            if (currentTab >= 0)
                tabView.positionViewAtIndex(currentTab, ListView.Contain);   // aktiven Tab nicht ausserhalb der Sicht lassen
            tabRebuild = false;
        });
    }
    function loadCurrentTab(force) {
        if (!listNote || !editor.ready)
            return;
        var tab = currentTab >= 0 && currentTab < tabModel.length ? tabModel[currentTab] : null;
        var plain = tab ? String(tab.text || "") : "";
        var pos = editor.cursorPosition;
        if (force || editor.getText(0, editor.length) !== plain) {
            fmtBusy = true;
            editor.text = plain;                   // PlainText, niemals Markdown/HTML umwandeln
            fmtBusy = false;
            editor.cursorPosition = force ? 0 : Math.min(pos, editor.length);
        }
        titleLine = MD.titleLine(plain);
    }
    function selectTab(index) {
        if (!listNote || index < 0 || index >= tabModel.length || index === currentTab)
            return;
        syncNote();                                // letzte Eingaben vor dem Wechsel ausdrücklich speichern
        currentTab = index;
        currentFileId = String(tabModel[index].id || "");
        currentFilePath = String(tabModel[index].path || "");
        loadCurrentTab(true);
        editor.forceActiveFocus();
    }
    function applyListExternal(id, plain) {
        if (listNote && id === currentFileId)
            applyExternal("", plain);
    }
    function showTabInput(mode, targetId, targetPath, targetFolder) {
        if (!listNote)
            return;
        ctx.visible = false;
        tabInputMode = mode;
        tabInputFileId = targetId !== undefined ? String(targetId || "") : currentFileId;
        tabInputFilePath = targetPath !== undefined ? String(targetPath || "") : currentFilePath;
        tabInputFolderKey = targetFolder !== undefined ? String(targetFolder || "") : listFolderKey;
        tabInputValue = mode === "rename" ? tabInputFilePath : "";
        tabInputVisible = true;
        Qt.callLater(function () {
            tabInputField.text = dlg.tabInputValue;
            tabInputField.forceActiveFocus();
            tabInputField.selectAll();
        });
    }
    function acceptTabInput() {
        var name = tabInputField.text.trim();
        if (!controller.validListTabName(name)) {
            showToast(T.i18n("Invalid filename. Use .txt, .md or .lst without folder separators."));
            return;
        }
        var ok = tabInputMode === "new" ? controller.createListTab(tabInputFolderKey, name)
                                        : controller.renameListTab(tabInputFolderKey, tabInputFileId, name);
        if (!ok) {
            showToast(T.i18n("List sync is not ready."));
            return;
        }
        tabInputVisible = false;
        editor.forceActiveFocus();
    }

    function firstLineOf(t) {
        var lines = String(t).split("\n");
        for (var i = 0; i < lines.length; ++i) {
            var l = lines[i].trim();
            if (l !== "")
                return l;
        }
        return "";
    }

    readonly property int minW: 200
    readonly property int minH: 140
    readonly property color textColor: controller.textColor
    // Icon-Raster (gilt fuer alle Titelleisten-Icons): 20x20-Buttons, Reihe-Abstand 2, rechts 4;
    // alle Icons mittig in der Schaltflaeche; Strichstaerke ueberall 1,5 px (Referenz: Sync-Wolke
    // mit 1,5 Einheiten bei 17 px Breite). Fuell-Punkte (Menue) 2,5 px.
    // Neu-Tab-Icon (Klammer mit Plus) als SVG-Data-URL in Textfarbe – gleiches Muster wie die
    // Sync-Wolke: skaliert scharf, ohne Shader auch auf Software-Renderern sichtbar.
    // Eigens auf 54x31.5-Raster gezeichnet (Mitte 27,17; viewBox auf den Ink-Rahmen zugeschnitten):
    // stroke-width 4,5 Einheiten = 1,5 px bei 18 px Breite; Klammer hoeher als breit flach, damit der
    // Plus bei gleichem Pixel-Abstand groesser wird (Arme je 14 Einheiten = quadratisch).
    readonly property string newTabIcon: "data:image/svg+xml;utf8," + encodeURIComponent(
        '<svg xmlns="http://www.w3.org/2000/svg" width="54" height="31.5" viewBox="0 1.25 54 31.5">'
        + '<g fill="none" stroke="' + textColor + '" stroke-width="4.5" stroke-linecap="round" stroke-linejoin="round">'
        + '<path d="M 2.5 30.5 L 4 30.5 Q 6 30.5 6 27.5 L 6 8.5 Q 6 3.5 11 3.5 L 43 3.5 Q 48 3.5 48 8.5 L 48 27.5 Q 48 30.5 50 30.5 L 51.5 30.5"/>'
        + '<path d="M 27 10 L 27 24"/>'
        + '<path d="M 20 17 L 34 17"/>'
        + '</g></svg>')
    property bool confirmDelete: false

    // ---- Liedtext-Funktion (Plasmoid + Qt-App; die Engine sitzt in main.qml) ----
    readonly property bool lyricsActive: controller.lyricsNoteId === noteId
    onNoteColorChanged: if (lyricsActive) controller.lyricsSetColor(noteId, noteColor)   // Markierung folgt der Notizfarbe
    function toggleLyrics() {
        if (dlg.listNote)
            return;
        if (lyricsActive) { controller.lyricsToggle(noteId); return; }
        if (editor.getText(0, editor.length).trim() !== "") {
            showToast(T.i18n("Lyrics only start in an empty note"));
            return;
        }
        controller.lyricsToggle(noteId);
    }
    function applyLyrics(html, plain, lineOffset) {
        // Eigener Text-Renderer (Glyph-Cache, Graustufen) statt TextArea: glattere Darstellung.
        // Der Editor bleibt unberührt und ist während der Anzeige ausgeblendet; die Notiz
        // bleibt im Modell leer (wie bisher).
        lyricsText.text = html;
        // Geometrie-Orakel: Text kennt kein positionToRectangle, der unsichtbare TextEdit
        // schon (gleiches QTextDocument-Layout, gleiche Breite/Schrift/Innenabstände).
        // Text hier explizit zuweisen – ein Binding würde erst im nächsten Event-Loop greifen.
        lyricsMeasure.text = html;
        titleLine = MD.titleLine(plain);   // Binding ist nach dem ersten syncNote gebrochen, daher explizit setzen
        if (lineOffset >= 0 && lyricsMeasure.width > 0) {
            var y = lyricsMeasure.positionToRectangle(Math.min(lineOffset, lyricsMeasure.length)).y;
            if (y - lyricsScroll.contentY > lyricsScroll.height / 3)
                lyricsScroll.contentY = Math.max(0, y - lyricsScroll.height / 3);
        }
    }
    function clearLyrics() {
        lyricsText.text = "";
        lyricsMeasure.text = "";
        titleLine = "";
    }

    // Fenstertitel dient KWin-Skript zur Zuordnung der Position (siehe scripts/)
    // Suffix ":P" = auf den Desktop gepinnt (das KWin-Skript setzt dann "Immer im Hintergrund")
    // Suffix ":T" = immer im Vordergrund
    title: "FSN:" + noteId + (pinned ? ":P" : (alwaysTop ? ":T" : ""))
    onPinnedChanged: controller.readPositionsSoon()
    onAlwaysTopChanged: controller.readPositionsSoon()
    // Nadel: Klick = lose <-> gepinnt (Desktop, hinter Fenstern); Modifikator + Klick (Einstellung) = immer im Vordergrund ein/aus
    function togglePin(mods) {
        if (mods & controller.topModifier) {
            if (alwaysTop)
                controller.updateNote(noteIndex, { alwaysTop: false });
            else
                controller.updateNote(noteIndex, { pinned: false, alwaysTop: true });
        } else if (alwaysTop) {
            controller.updateNote(noteIndex, { alwaysTop: false });
        } else if (pinned) {
            controller.updateNote(noteIndex, { pinned: false });
        } else {
            controller.pinNote(noteId);     // liest erst die aktuelle Position, dann wird gepinnt
        }
    }
    onActiveChanged: {
        if (!active) {
            ctx.visible = false;          // Klick außerhalb der Notiz (anderes Fenster, Desktop) schließt das Menü
            tabInputVisible = false;
            controller.readPositionsSoon();
        }
    }

    // ---------- Inhalte: Markdown-Vorschau, Formatierung, Bilder ----------
    readonly property string homeUrl: StandardPaths.writableLocation(StandardPaths.HomeLocation).toString()
    readonly property string imgDirUrl: homeUrl + "/.local/share/freenotes-qt/images/"
    readonly property string imgDirPath: urlToPath(homeUrl) + "/.local/share/freenotes-qt/images"
    property var imgSizes: ({})            // url -> { w, h }
    property var imgRefs: []               // alle eingebetteten Bild-URLs der Notiz
    property string toast: ""
    property int imgSeq: 0
    property var imgCallbacks: ({})

    function urlToPath(u) {
        var p = decodeURIComponent(String(u).replace(/^file:\/\//, ""));
        return /^\/[A-Za-z]:[\/\\]/.test(p) ? p.substring(1) : p;
    }
    function shq(str) { return "'" + String(str).replace(/'/g, "'\\''") + "'"; }

    function showToast(msg) {
        toast = msg;
        toastTimer.restart();
    }

    function setImgSize(url, w, h) {
        if (imgSizes[url] && imgSizes[url].w === w)
            return;
        var o = {};
        for (var k in imgSizes)
            o[k] = imgSizes[k];
        o[url] = { w: w, h: h };
        imgSizes = o;
    }

    function updateImgRefs(src) {
        var r = MD.imageRefs(src, imgDirUrl);
        if (r.join("\n") !== imgRefs.join("\n"))
            imgRefs = r;
    }

    // ---------- WYSIWYG-Editor ----------
    property bool fmtBusy: false
    property bool dropActive: false          // Datei wird gerade über die Notiz gezogen
    property bool debugRects: false          // Strg+Alt+D: zeigt, wo Qt Cursor und Mauszeiger im Text vermutet

    function focusEditor() { editor.forceActiveFocus(); }

    // Zeilengrenzen um Position pos im Klartext (Absätze: \n oder U+2029)
    function lineAt(pos) {
        var t = editor.getText(0, editor.length);
        var a = pos;
        while (a > 0 && t[a - 1] !== "\n" && t[a - 1] !== " ") a--;
        var e = pos;
        while (e < t.length && t[e] !== "\n" && t[e] !== " ") e++;
        return { start: a, end: e, text: t.substring(a, e) };
    }

    function insertHtml(pos, html) {
        if (dlg.listNote)
            return;                            // Listen bleiben verlustfrei reiner Text, nie HTML
        fmtBusy = true;
        editor.insert(pos, html);
        fmtBusy = false;
    }

    function replaceRange(a, b, html) {
        if (dlg.listNote)
            return;
        fmtBusy = true;
        editor.remove(a, b);
        editor.insert(a, html);
        fmtBusy = false;
    }

    function headHtml(txt) {
        return '<span style="font-size:' + Math.round(fontSize * 1.5) + 'px;font-weight:700">' + MD.escHtml(txt) + '</span>';
    }

    // Markdown beim Tippen sofort umsetzen
    function autoFormat() {
        if (fmtBusy || dlg.listNote)
            return;
        var pos = editor.cursorPosition;
        var ln = lineAt(pos);
        var before = ln.text.substring(0, pos - ln.start);
        var lead = before.replace(/\u200b/g, "");      // Zeilenanfangs-Tests ohne unsichtbare Trenner
        var whole = ln.text.replace(/\u200b/g, "");
        var m;
        // Zeilenanfang
        if ((m = /^(#{1,3}) $/.exec(lead)) && whole === lead) {
            replaceRange(ln.start, ln.end, headHtml("​"));
            editor.cursorPosition = ln.start + 1;
            return;
        }
        if (/^[-*] $/.test(lead) && whole === lead) {
            replaceRange(ln.start, ln.end, "• ");
            return;
        }
        if (/^(- )?\[ ?\] $/.test(lead) && whole === lead) {
            replaceRange(ln.start, ln.end, "☐ ");
            return;
        }
        // Inline: **fett** und *kursiv* – beim Tippen des schließenden Zeichens
        if ((m = /\*\*([^*\s][^*]*)\*\*$/.exec(before))) {
            var s0 = ln.start + before.length - m[0].length;
            replaceRange(s0, pos, "<b>" + MD.escHtml(m[1]) + "</b>​");
            return;
        }
        if ((m = /(^|[^*])\*([^*\s][^*]*)\*$/.exec(before)) && before.slice(-2) !== "**") {
            var s1 = ln.start + before.length - m[2].length - 2;
            replaceRange(s1, pos, "<i>" + MD.escHtml(m[2]) + "</i>​");
            return;
        }
    }

    // Nach Enter: Listen fortsetzen, Überschrift-Format nicht mitnehmen
    function afterEnter() {
        var pos = editor.cursorPosition;
        if (pos < 1)
            return;
        var prev = lineAt(pos - 1);
        if (prev.text.trim() === "" && prev.start > 0 && lineAt(prev.start - 1).text.trim().charAt(0) === "|") {
            dlg.convertTables();
            return;
        }
        var og = /^(\d+)\. (.*)$/.exec(prev.text.replace(/[​]/g, ""));
        if (og) {
            if (og[2].trim() === "")
                replaceRange(prev.start, prev.end, "");       // leere Nummernzeile beendet die Liste
            else
                insertHtml(pos, (parseInt(og[1]) + 1) + ". ");
            return;
        }
        var g = /^([•☐☑]) ?/.exec(prev.text);
        if (g) {
            if (prev.text.replace(/[​]/g, "").trim() === g[1]) {
                replaceRange(prev.start, prev.end, "");       // leere Listenzeile beendet die Liste
                return;
            }
            insertHtml(pos, (g[1] === "•" ? "•" : "☐") + " ");
            return;
        }
        var f = editor.getFormattedText(prev.start, Math.max(prev.start, prev.end));
        var fm = /font-size:\s*(\d+)px/.exec(f);
        if (fm && parseInt(fm[1]) > fontSize + 2 && /font-weight:\s*(600|700)/.test(f))
            insertHtml(pos, '<span style="font-size:' + fontSize + 'px;font-weight:400">​</span>');
    }

    function hasFmt(re) {
        var a = editor.selectionStart, b = editor.selectionEnd;
        return a !== b && re.test(editor.getFormattedText(a, b));
    }

    function fmtWrap(marker) {
        var a = editor.selectionStart, b = editor.selectionEnd;
        if (a === b) {
            showToast(T.i18n("Select some text first."));
            return;
        }
        var sel = editor.getText(a, b);
        if (sel.indexOf("￼") >= 0) {
            showToast(T.i18n("Select text only (no images)."));
            return;
        }
        var bold = marker === "**", strike = marker === "~~";
        var on = hasFmt(strike ? /line-through/ : (bold ? /font-weight:\s*(600|700)/ : /font-style:\s*italic/));
        var tag = strike ? "s" : (bold ? "b" : "i");
        var inner = MD.escHtml(sel);
        var html;
        if (on) {
            html = strike ? '<span style="text-decoration:none">' + inner + "</span>"
                          : (bold ? '<span style="font-weight:400">' + inner + "</span>" : '<span style="font-style:normal">' + inner + "</span>");
        } else {
            html = "<" + tag + ">" + inner + "</" + tag + ">";
        }
        replaceRange(a, b, html);
        editor.select(a, a + sel.length);
        syncNote();
    }

    function fmtLine(kind) {
        var pos = editor.cursorPosition;
        var ln = lineAt(pos);
        var t = ln.text.replace(/​/g, "");
        var glyph = /^[•☐☑] /.exec(t);
        if (kind === "ol") {
            var num = /^\d+\. /.exec(t);
            if (num) {
                replaceRange(ln.start, ln.start + num[0].length, "");
            } else {
                var n = 1;
                if (ln.start > 0) {
                    var pv = lineAt(ln.start - 1), pm = /^(\d+)\. /.exec(pv.text.replace(/​/g, ""));
                    if (pm) n = parseInt(pm[1]) + 1;
                }
                if (glyph)
                    replaceRange(ln.start, ln.start + 2, n + ". ");
                else
                    insertHtml(ln.start, n + ". ");
            }
        } else if (kind === "ul" || kind === "chk") {
            var want = kind === "ul" ? "• " : "☐ ";
            if (glyph) {
                var cur = glyph[0];
                if (cur === want || (kind === "chk" && cur === "☑ "))
                    replaceRange(ln.start, ln.start + 2, "");
                else
                    replaceRange(ln.start, ln.start + 2, want);
            } else {
                insertHtml(ln.start, want);
            }
        } else if (kind === "h") {
            var f = editor.getFormattedText(ln.start, ln.end);
            var hm = /font-size:\s*(\d+)px/.exec(f);
            var isHead = !!hm && parseInt(hm[1]) > fontSize + 2 && /font-weight:\s*(600|700)/.test(f);
            var plain = ln.text.replace(/​/g, "");
            if (isHead)
                replaceRange(ln.start, ln.end, '<span style="font-size:' + fontSize + 'px;font-weight:400">' + MD.escHtml(plain) + "</span>");
            else
                replaceRange(ln.start, ln.end, headHtml(plain));
            editor.cursorPosition = Math.min(editor.length, ln.start + plain.length + (isHead ? 1 : 0));
        }
        syncNote();
    }

    // Link genau unter dem Punkt (x|y in Editor-Koordinaten) – nur wenn der Punkt wirklich auf dem Linktext liegt.
    // (editor.linkAt() liefert auch für leere Zeilen neben einem Link dessen Adresse zurück.)
    function linkUnder(x, y) {
        var pos = editor.positionAt(x, y);
        for (var k = 0; k < 2; ++k) {
            var c = pos - k;
            if (c < 0 || c >= editor.length)
                continue;
            var r0 = editor.positionToRectangle(c);
            var r1 = editor.positionToRectangle(c + 1);
            var right = (r1.y === r0.y && r1.x > r0.x) ? r1.x : r0.x + 1;
            if (y < r0.y || y > r0.y + r0.height || x < r0.x || x > right)
                continue;
            var m = /<a\b[^>]*href="([^"]*)"/.exec(editor.getFormattedText(c, c + 1));
            if (m)
                return m[1].replace(/&amp;/g, "&");
        }
        return "";
    }

    // Element (Bild oder Link) unter Position x,y im Editor samt Textbereich; null wenn keines
    function elementUnder(x, y) {
        var pos = editor.positionAt(x, y);
        for (var k = 0; k < 2; ++k) {
            var c = pos - k;
            if (c < 0 || c >= editor.length)
                continue;
            var r0 = editor.positionToRectangle(c);
            var r1 = editor.positionToRectangle(c + 1);
            var right = (r1.y === r0.y && r1.x > r0.x) ? r1.x : r0.x + 1;
            if (y < r0.y || y > r0.y + r0.height || x < r0.x || x > right)
                continue;
            var fh = editor.getFormattedText(c, c + 1);
            var mi = /<img\b[^>]*src="([^"]*)"/.exec(fh);
            if (mi && !isIconSrc(mi[1]) && editor.getText(c, c + 1) === "\ufffc") {
                var src = mi[1].replace(/&amp;/g, "&");
                var nm = decodeURIComponent(src.substring(src.lastIndexOf("/") + 1));
                return { kind: "img", url: nm, text: "", start: c, end: c + 1 };
            }
            var ma = /<a\b[^>]*href="([^"]*)"/.exec(fh);
            if (ma && ma[1].indexOf("audio:") !== 0) {
                var href = ma[1], a = c, b = c + 1, same = function (i) {
                    var m2 = /<a\b[^>]*href="([^"]*)"/.exec(editor.getFormattedText(i, i + 1));
                    return m2 && m2[1] === href;
                };
                while (a > 0 && c - a < 300 && same(a - 1)) a--;
                while (b < editor.length && b - c < 300 && same(b)) b++;
                var txt = editor.getText(a, b).replace(/[\u200b\ufffc]/g, "");
                var mic = /<img\b[^>]*src="([^"]*)"/.exec(editor.getFormattedText(a, a + 1));
                return { kind: "link", url: href.replace(/&amp;/g, "&"), text: txt, icon: (mic && isIconSrc(mic[1])) ? mic[1].replace(/&amp;/g, "&") : "", start: a, end: b };
            }
        }
        return null;
    }

    // ---- Elemente verschieben (Bild, Link/Datei, Audio-Player), auch in andere Notizen ----
    property var dragSrc: null
    function startDrag(el) {
        if (!el || dragProxy.Drag.active)
            return;
        dragSrc = el;
        var payload = { src: noteId, kind: el.kind, url: el.url, text: el.text, icon: el.icon || "", start: el.start, end: el.end };
        var plain = el.kind === "img" ? el.text : (el.kind === "audio" ? el.url : (el.text || el.url));
        dragProxy.Drag.mimeData = { "application/x-fsn": JSON.stringify(payload), "text/plain": plain };
        dragProxy.Drag.active = true;
    }

    // ---- markierten Text per Drag & Drop woandershin kopieren (andere Notiz, andere Programme) ----
    function selectionMime() {
        var a = editor.selectionStart, b = editor.selectionEnd;
        if (a === b)
            return null;
        var plain = editor.selectedText.replace(/[\u2028\u2029]/g, "\n").replace(/[\u200b\ufffc]/g, "");
        var html = editor.getFormattedText(a, b).replace(/<img\b[^>]*>/gi, "");        // Datei-Symbole nicht mitgeben
        return { "text/plain": plain, "text/html": html };
    }
    function startTextDrag() {
        if (dragProxy.Drag.active)
            return;
        var m = selectionMime();
        if (!m)
            return;
        dragSrc = null;
        dragProxy.Drag.supportedActions = Qt.CopyAction;           // Text wird nur kopiert, nie verschoben
        dragProxy.Drag.proposedAction = Qt.CopyAction;
        dragProxy.Drag.mimeData = m;
        dragProxy.Drag.active = true;
    }

    // Element entfernen (Audio: samt eigener Zeile)
    function removeElement(el) {
        var removed = el.end - el.start;
        fmtBusy = true;
        if (el.kind === "audio") {
            var t = editor.getText(0, editor.length);
            var a = el.start, b = el.end;
            if (b < t.length && t[b] === "\n")
                b++;
            else if (a > 0 && t[a - 1] === "\n")
                a--;
            editor.remove(a, b);
            removed = b - a;
        } else if (el.kind === "link") {
            var e2 = el.end;
            // folgendes ZWSP/Leerzeichen mitnehmen
            var tt = editor.getText(e2, Math.min(editor.length, e2 + 2));
            var extra = 0;
            if (tt[0] === "\u200b") { extra = 1; if (tt[1] === " ") extra = 2; }
            editor.remove(el.start, e2 + extra);
            removed = e2 + extra - el.start;
        } else if (el.kind === "img") {
            // Zeilenumbruch bzw. Absatzende, das insertImage um das Bild gelegt hat, mit entfernen
            var ti = editor.getText(Math.max(0, el.start - 1), Math.min(editor.length, el.end + 1));
            var pc = el.start > 0 ? ti[0] : "", nc = ti[ti.length - 1];
            var ia = el.start, ib = el.end;
            if (el.start > 0 && pc === "\u2028")
                ia--;
            else if (el.end < editor.length && (nc === "\n" || nc === "\u2029"))
                ib++;
            editor.remove(ia, ib);
            removed = ib - ia;
        } else {
            editor.remove(el.start, el.end);
        }
        fmtBusy = false;
        scanAudio();
        syncNote();
        return removed;
    }

    // Abgelegtes Element an der Einfügemarke einsetzen; liefert true bei Verschieben innerhalb derselben Notiz
    function dropElement(pl) {
        var same = pl.src === noteId;
        if (pl.kind === "img" && !same && notesMirrored) {      // Bild bleibt in der Quellnotiz
            showToast(T.i18n("Notes synced with the Notes app cannot contain images. Turn off the Notes app sync for this note first."));
            return true;
        }
        var pos = editor.cursorPosition;
        if (same) {
            if (pos >= pl.start && pos <= pl.end)
                return true;                  // auf sich selbst abgelegt
            var removed = removeElement(pl);
            if (pos > pl.start)
                pos = Math.max(pl.start, pos - removed);
            editor.cursorPosition = pos;
        }
        if (pl.kind === "img") {
            insertImage(pl.url, "same");
        } else if (pl.kind === "link") {
            insertHtml(pos, '<a href="' + MD.escHtml(pl.url) + '">' + (pl.icon ? iconTag(pl.icon) : "") + MD.escHtml(pl.text || pl.url) + "</a>\u200b ");
            syncNote();
            Qt.callLater(dlg.remarkLinks);
        } else if (pl.kind === "audio") {
            insertHtml(pos, '<a href="audio:' + MD.escHtml(pl.url) + '">\u266A</a>');
            editor.cursorPosition = pos + 1;
            scanAudio();
            syncNote();
        }
        return same;
    }

    // Kästchen ☐/☑ umschalten (Klick darauf)
    function toggleCheckAt(x, y) {
        var p = editor.positionAt(x, y);
        var ln = lineAt(p);
        if (p - ln.start > 2)
            return false;
        var t = editor.getText(ln.start, ln.start + 1);
        if (t !== "☐" && t !== "☑")
            return false;
        replaceRange(ln.start, ln.start + 1, t === "☐" ? "☑" : "☐");
        syncNote();
        return true;
    }

    // Audio-URLs aus einem HTML-String (für den No-op-Vergleich in applyExternal)
    function audioUrlsOf(html) {
        var urls = [], re = /<a\b[^>]*href="audio:([^"]*)"/g, m;
        while ((m = re.exec(html)) !== null)
            urls.push(m[1].replace(/&amp;/g, "&"));
        return urls;
    }

    // Inhalt von außen ersetzt (Abgleich mit Nextcloud): Editor neu füllen; das Modell ist bereits aktualisiert
    function applyExternal(html, plain) {
        var pos = editor.cursorPosition;
        if (dlg.listNote) {
            if (editor.getText(0, editor.length) === plain)
                return;
            fmtBusy = true;
            editor.text = plain;
            fmtBusy = false;
            editor.cursorPosition = Math.min(pos, editor.length);
            dlg.titleLine = MD.titleLine(plain);
            return;
        }
        // No-op-Abgleich nicht in den Editor schreiben: Das Ersetzen des Textdokuments lässt scanAudio
        // die Player-Liste neu aufbauen – eine laufende Wiedergabe würde dabei zerstört.
        var curHtml = MD.cleanHtml(editor.text);
        if (MD.htmlToPlain(curHtml, dlg.fontSize) === MD.htmlToPlain(MD.cleanHtml(html), dlg.fontSize)
                && JSON.stringify(audioUrlsOf(curHtml)) === JSON.stringify(audioUrlsOf(html))) {
            return;
        }
        fmtBusy = true;
        editor.text = MD.fixHtml(html);
        fmtBusy = false;
        editor.cursorPosition = Math.min(pos, editor.length);
        dlg.titleLine = MD.titleLine(plain);
        dlg.updateImgRefs(plain);
        dlg.scanAudio();
        fitTimer.restart();
    }

    // |a|b|-Zeilen in eine Tabelle umwandeln (beim Verlassen des Editors und nach einer Leerzeile unter den Zeilen)
    function convertTables() {
        var h = MD.tablesToHtml(editor.text);
        if (h === null)
            return;
        var pos = editor.cursorPosition;
        fmtBusy = true;
        editor.text = MD.fixHtml(h);
        fmtBusy = false;
        editor.cursorPosition = Math.min(pos, editor.length);
        syncNote();
        fitTimer.restart();
    }

    // Tabellen als |a|b|-Zeilen zeigen, damit Zeilen/Spalten ergänzt oder gelöscht werden können (werden beim Verlassen wieder zur Tabelle)
    function tablesAsText() {
        var h = MD.tablesToText(editor.text);
        if (h === null)
            return;
        fmtBusy = true;
        editor.text = MD.fixHtml(h);
        fmtBusy = false;
        syncNote();
        fitTimer.restart();
        editor.forceActiveFocus();
    }

    // Notiz speichern: HTML + Klartext-Spiegel (Titel, Export)
    function syncNote() {
        if (dlg.listNote) {
            var listPlain = editor.getText(0, editor.length).replace(/\r\n?/g, "\n");
            dlg.titleLine = MD.titleLine(listPlain);
            if (editor.ready && dlg.currentFileId !== "")
                dlg.controller.updateListFile(dlg.listFolderKey, dlg.currentFileId, { text: listPlain });
            return;
        }
        var html = MD.cleanHtml(editor.text);
        var plain = MD.htmlToPlain(html, dlg.fontSize);
        dlg.titleLine = MD.titleLine(plain);
        dlg.updateImgRefs(plain);
        if (editor.ready)
            dlg.controller.updateNote(dlg.noteIndex, { text: plain, html: html });
    }

    function imageSize(url) {
        probe.source = url;
        if (probe.status === Image.Ready)
            return { w: probe.implicitWidth, h: probe.implicitHeight };
        return null;
    }

    function imageHtml(name) {
        var url = imgDirUrl + name;
        var sz = imageSize(url);
        var maxW = dlg.imgMaxWidth();
        if (!sz)
            return '<img src="' + url + '" width="' + Math.round(maxW) + '">';
        var w = Math.min(sz.w, maxW), h = Math.round(sz.h * w / sz.w);
        return '<img src="' + url + '" width="' + Math.round(w) + '" height="' + h + '">';
    }

    // Maximale Bildbreite: unabhängig davon, ob gerade eine Scrollleiste sichtbar ist (sonst springen die Bilder hin und her)
    function imgMaxWidth() { return Math.max(60, scroll.width - 16 - 24); }

    // Bilder an die aktuelle Notizbreite anpassen (nach Größenänderung und beim Laden)
    function fitImages() {
        relabelTimer.restart();
        if (!editor.ready || scroll.width < 80)
            return;
        var maxW = dlg.imgMaxWidth();
        var changed = false;
        var html = editor.text.replace(/<img\b[^>]*>/gi, function (tag) {
            var m = /src="([^"]*)"/.exec(tag);
            if (!m)
                return tag;
            if (isIconSrc(m[1]))
                return tag;           // Dateisymbole behalten ihre feste Größe
            var sz = imageSize(m[1]);
            if (!sz)
                return tag;
            var w = Math.min(sz.w, maxW), h = Math.round(sz.h * w / sz.w);
            var cw = /width="(\d+)"/.exec(tag);
            if (cw && Math.abs(parseInt(cw[1]) - w) < 2)
                return tag;
            changed = true;
            return '<img src="' + m[1] + '" width="' + Math.round(w) + '" height="' + h + '" />';
        });
        if (!changed)
            return;
        var pos = editor.cursorPosition;
        fmtBusy = true;
        editor.text = html;
        fmtBusy = false;
        editor.cursorPosition = Math.min(pos, editor.length);
        syncNote();
    }

    // Audio-Zeilen: "♪"-Link (href="audio:…") am Zeilenanfang; darüber liegt der Minimalplayer
    property var audioItems: []
    property bool audioMissing: false
    onAudioMissingChanged: if (audioMissing) showToast(T.i18n("Audio needs the Qt Multimedia QML module (qml6-module-qtmultimedia)."))
    function scanAudio() {
        if (dlg.listNote) {
            audioItems = [];
            return;
        }
        var t = editor.getText(0, editor.length);
        var res = [], k = 0;
        for (var i = 0; i < t.length; ++i) {
            if (t[i] !== "\u266A")
                continue;
            var m = /href="audio:([^"]*)"/.exec(editor.getFormattedText(i, i + 1));
            if (!m)
                continue;
            var atStart = (i === 0 || t[i - 1] === "\n" || t[i - 1] === "\u2029");
            var atEnd = (i + 1 >= t.length || t[i + 1] === "\n" || t[i + 1] === "\u2029");
            if (!atStart || !atEnd) {
                // Player immer in eigener Zeile: Absatzumbruch davor/danach im HTML ergänzen (ein Einfügen von "\n" wirkt im Rich-Text nicht)
                var html = editor.text, n = -1, pp = '<p style="margin-top:0px; margin-bottom:0px;">';
                var fixed = html.replace(/<a\b[^>]*href="audio:[^"]*"[^>]*>[\s\S]*?<\/a>/g, function (mm) {
                    n++;
                    if (n !== k)
                        return mm;
                    return (atStart ? "" : "</p>" + pp) + mm + (atEnd ? "" : "</p>" + pp);
                });
                var cp = editor.cursorPosition;
                fmtBusy = true;
                editor.text = fixed;
                fmtBusy = false;
                editor.cursorPosition = Math.min(editor.length, cp + 1);
                Qt.callLater(function () { dlg.scanAudio(); dlg.syncNote(); });
                return;
            }
            k++;
            res.push({ pos: i, url: m[1].replace(/&amp;/g, "&") });
        }
        if (JSON.stringify(res) !== JSON.stringify(audioItems)) {
            audioItems = res;
            // Modell der Player abgleichen, ohne bestehende Player neu zu erzeugen (sonst stoppt die Wiedergabe und große Dateien werden neu geladen)
            for (var j = 0; j < res.length; ++j) {
                if (j < audioModel.count && audioModel.get(j).url === res[j].url) {
                    if (audioModel.get(j).pos !== res[j].pos)
                        audioModel.setProperty(j, "pos", res[j].pos);
                } else if (j + 1 < audioModel.count && audioModel.get(j + 1).url === res[j].url) {
                    audioModel.remove(j);
                    j--;
                } else {
                    audioModel.insert(j, { pos: res[j].pos, url: res[j].url });
                }
            }
            while (audioModel.count > res.length)
                audioModel.remove(audioModel.count - 1);
        }
    }

    // Bild immer in eigener Zeile: steht es hinter Text in derselben Zeile (Absatz), lässt sich der letzte Buchstabe davor nicht mehr
    // markieren (Qt zählt ihn beim Zeilenumbruch vor dem Bild nicht mit). Daher Zeilenumbruch davor, Absatzende dahinter.
    // mode: "new" = frisch eingefügt/kopierte Datei, "move" = Bild aus einer anderen Notiz gezogen (Datei gehört dort weiter dazu), "same" = in derselben Notiz verschoben
    function insertImage(name, mode) {
        if (dlg.listNote) {
            showToast(T.i18n("Listen-Notizen enthalten nur reinen Text."));
            return;
        }
        if (mode !== "same" && notesMirrored) {      // Notes-App-Abgleich kann keine Bilder
            if (mode !== "move")
                runCmd("rm -f -- " + shq(imgDirPath + "/" + name), function () {});     // nur die neu angelegte Datei verwerfen
            showToast(T.i18n("Notes synced with the Notes app cannot contain images. Turn off the Notes app sync for this note first."));
            return;
        }
        var pos = editor.cursorPosition;
        var prev = pos > 0 ? editor.getText(pos - 1, pos) : "\n";
        var lead = (prev === "\n" || prev === "\u2028" || prev === "\u2029") ? "" : "<br>";
        var next = pos < editor.length ? editor.getText(pos, pos + 1) : "";
        var tail = (next === "\n" || next === "\u2028" || next === "\u2029") ? "" : '<p style="margin-top:0px; margin-bottom:0px;"></p>';
        insertHtml(pos, lead + imageHtml(name) + tail);
        editor.cursorPosition = pos + (lead !== "" ? 1 : 0) + 2;
        syncNote();
    }

    function insertText(txt) {
        var pos = editor.cursorPosition;
        editor.insert(pos, txt);
        editor.cursorPosition = pos + txt.length;
    }

    // Befehl im Hintergrund ausführen; cb(stdout, exitCode)
    function runCmd(cmd, cb) {
        imgSeq++;
        imgCallbacks[imgSeq] = cb;
        imgExec.connectSource(cmd + " # FSN-IMG " + imgSeq);
    }

    function newImageBase() {
        return noteId + "-" + Date.now().toString(36) + (imgSeq % 100);
    }

    function scriptPath(name) {
        var url = Qt.resolvedUrl("../scripts/" + name).toString();
        return urlToPath(url);
    }

    // Bild aus der Zwischenablage; falls keines vorhanden ist: normales Einfügen (nur wenn textFallback)
    function pasteSmart(textFallback) {
        if (dlg.listNote) {
            editor.paste();                          // nur Text, niemals ein Bild aus der Zwischenablage
            return;
        }
        runCmd("sh " + shq(scriptPath("paste_image.sh")) + " " + shq(imgDirPath) + " " + shq(newImageBase()), function (out) {
            var r = String(out).trim();
            if (r.indexOf("OK ") === 0) {
                focusEditor();
                insertImage(r.substring(3).trim());
            } else if (textFallback) {
                focusEditor();
                Qt.callLater(function () { editor.paste(); });
            } else if (r === "NOTOOL") {
                showToast(T.i18n("Install wl-clipboard (or xclip) to paste images."));
            } else {
                showToast(T.i18n("No image in the clipboard."));
            }
        });
    }

    // Symbol vor dem Dateinamen eines Datei-Links, nach Dateiendung: Systemsymbol (image://icon/NAME, vom
    // Symbolthema) oder - Einstellung "Textsymbole" - ein einfaches Textzeichen, das ohne Emoji-Schrift auskommt.
    readonly property var fileKinds: [
        ["\u25B6", "video-x-generic", "mp4 m4v mkv webm avi mov wmv flv mpg mpeg ogv ts m2ts 3gp vob"],
        ["\u25A4", "application-pdf", "pdf"],
        ["\u2630", "x-office-document", "doc docx odt rtf txt md tex log"],
        ["\u25A6", "x-office-spreadsheet", "xls xlsx ods csv tsv"],
        ["\u25E7", "x-office-presentation", "ppt pptx odp key"],
        ["\u229E", "package-x-generic", "zip tar gz tgz bz2 xz 7z rar zst deb rpm snap flatpak"],
        ["\u2637", "application-epub+zip", "epub mobi azw azw3 fb2 lit djvu cbz cbr"],
        [">_", "text-x-script", "py js ts sh php html htm css json xml yml yaml c h cpp java qml rs go sql ini conf"],
        ["\u2699", "application-x-executable", "exe msi appimage bin run desktop"],
        ["\u25C9", "application-x-cd-image", "iso img dmg"],
        ["Aa", "font-x-generic", "ttf otf woff woff2"],
        ["\u25B3", "applications-graphics", "stl obj step stp dwg dxf svg"]
    ]
    // Dateisymbole sind reine Anzeige-Bilder: image://icon/NAME (Qt-Version) oder eine Symboldatei des Themes (.../icons/...)
    function isIconSrc(src) {
        return /^image:\/\/icon\//.test(src) || /\/icons\/[^"]*\.(svg|png)$/i.test(src);
    }
    function iconSrc(name) {
        var c = dlg.controller;
        if (!c)
            return "";
        if (c.iconPaths && c.iconPaths[name])
            return c.iconPaths[name];
        return c.hasIconProvider ? "image://icon/" + name : "";
    }
    function iconTag(src) {
        return '<img src="' + src + '" width="16" height="16" style="vertical-align: middle">';
    }
    function fileMarker(name, strict) {
        var m = /\.([^.\/]+)$/.exec(name);
        var e = m ? m[1].toLowerCase() : "";
        var useIcons = !dlg.controller || dlg.controller.fileIcons !== 0;
        var kind = -1;
        for (var i = 0; i < fileKinds.length; ++i)
            if ((" " + fileKinds[i][2] + " ").indexOf(" " + e + " ") >= 0) { kind = i; break; }
        if (kind < 0 && strict)
            return "";
        var src = useIcons ? iconSrc(kind < 0 ? "application-octet-stream" : fileKinds[kind][1]) : "";
        if (src)
            return iconTag(src) + "\u2009";
        return (kind < 0 ? "\u25AA" : MD.escHtml(fileKinds[kind][0])) + "\u2009";   // Textsymbol (auch Rückfall)
    }

    // Dateiname für den Link-Text: passt er nicht in die Notizbreite, wird er in der Mitte gekürzt (xxx…xxx.yy, Endung bleibt)
    function nameFit(name) {
        // verfügbare Textbreite = Editorbreite ohne Innenabstand, abzüglich Symbol (16 px + Leerraum) und etwas Sicherheit gegen Umbruch
        var maxW = Math.max(60, (editor.width > 0 ? editor.width - editor.leftPadding - editor.rightPadding : imgMaxWidth()) - 20);
        nameMetrics.text = name;
        if (nameMetrics.advanceWidth <= maxW)
            return name;
        var m = /(\.[A-Za-z0-9]{1,6})$/.exec(name);
        var ext = m ? m[1] : "";
        var base = name.substring(0, name.length - ext.length);
        function cand(k) {
            var h = Math.ceil(k / 2), t = Math.floor(k / 2);
            return base.substring(0, h) + "\u2026" + (t > 0 ? base.substring(base.length - t) : "") + ext;
        }
        var lo = 2, hi = Math.max(2, base.length - 1), best = 2;
        while (lo <= hi) {
            var mid = (lo + hi) >> 1;
            nameMetrics.text = cand(mid);
            if (nameMetrics.advanceWidth <= maxW) { best = mid; lo = mid + 1; } else { hi = mid - 1; }
        }
        return cand(best);
    }

    // Dateiname aus dem Link-Ziel (letzter Pfadteil, dekodiert)
    function linkBaseName(href) {
        var seg = href.split(/[?#]/)[0].replace(/\/$/, "");
        seg = seg.substring(seg.lastIndexOf("/") + 1);
        try { return decodeURIComponent(seg); } catch (e) { return seg; }
    }

    // Datei-Links (mit Symbol am Anfang) in Ordnung bringen: Symbol passend zur Einstellung "Dateisymbole" und Dateiendung,
    // Text = Dateiname, passend zur Notizbreite gekürzt, und jeder Link in einer eigenen Zeile. Idempotent.
    property bool titleResynced: false
    function remarkLinks() {
        if (!editor.ready || scroll.width < 80)
            return;
        if (!titleResynced) {
            titleResynced = true;        // einmal pro Fenster: Titel/Klartext-Spiegel aus dem aktuellen Inhalt neu bilden
            Qt.callLater(dlg.syncNote);
        }
        var syms = [">_", "\u25AA"];
        for (var k = 0; k < fileKinds.length; ++k)
            syms.push(fileKinds[k][0]);
        var cands = [];
        syms.forEach(function (x) {
            cands.push(x, MD.escHtml(x));
            cands.push(Array.from(x).map(function (c) { return "&#" + c.codePointAt(0) + ";"; }).join(""));
        });
        // Qt legt ein Bild im Link oft in einen eigenen <a>-Block: wieder zusammenfassen
        var html = editor.text.replace(/(<a\b[^>]*href="([^"]*)"[^>]*>(?:<(?!img\b)[^>]+>)*<img\b[^>]*>)<\/a><a\b[^>]*href="\2"[^>]*>/g, "$1");
        html = html.replace(/(<a\b[^>]*href="([^"]*)"[^>]*>)([\s\S]*?)(<\/a>)/g, function (all, open, href, inner, close) {
            var lead = /^(?:<(?!img\b)[^>]+>)*/.exec(inner)[0];
            var rest = inner.substring(lead.length);
            var im = /^<img\b[^>]*src="([^"]*)"[^>]*>/.exec(rest);
            if (im) {
                if (!isIconSrc(im[1]))
                    return all;
                rest = rest.substring(im[0].length);
            } else {
                var hit = "";
                for (var i = 0; i < cands.length; ++i)
                    if (cands[i] !== "" && rest.indexOf(cands[i]) === 0 && cands[i].length > hit.length)
                        hit = cands[i];
                if (hit === "")
                    return all;
                rest = rest.substring(hit.length);
            }
            var h = href.replace(/&amp;/g, "&");
            var seg = linkBaseName(h);
            var mk = fileMarker(seg, /^https?:/i.test(h));
            // Text nach dem Symbol (ohne führenden Leerraum) durch den gekürzten Dateinamen ersetzen
            var rt = /^(?:<[^>]+>)*/.exec(rest)[0];
            var tail = rest.substring(rt.length).replace(/^[^<]*/, "");
            return "\u0001" + open + lead + mk + rt + MD.escHtml(nameFit(seg)) + tail + close + "\u0002";
        });
        // jeder Datei-Link steht allein in seinem Absatz
        var ignorable = /^(?:\u200b|&#8203;|&nbsp;|&thinsp;|&#8201;|<br\s*\/?>|\s|\u00a0)*/;
        var para = '<p style="margin-top:0px; margin-bottom:0px; margin-left:0px; margin-right:0px; -qt-block-indent:0; text-indent:0px;">';
        html = html.replace(/<p\b([^>]*)>([\s\S]*?)<\/p>/g, function (all, attrs, content) {
            if (content.indexOf("\u0001") < 0)
                return all;
            var pieces = [], last = 0, re = /\u0001([\s\S]*?)\u0002/g, mm;
            while ((mm = re.exec(content)) !== null) {
                pieces.push({ a: false, h: content.substring(last, mm.index) });
                pieces.push({ a: true, h: mm[1] });
                last = re.lastIndex;
            }
            pieces.push({ a: false, h: content.substring(last) });
            var isEmpty = function (h) { return h.replace(ignorable, "").replace(/^(?:<\/?(?:span|b|i|u)\b[^>]*>)*$/, "") === ""; };
            if (pieces.length === 3 && isEmpty(pieces[0].h) && isEmpty(pieces[2].h))
                return "<p" + attrs + ">" + pieces[0].h + pieces[1].h + pieces[2].h + "</p>";
            var out = "";
            for (var q = 0; q < pieces.length; ++q) {
                var pc = pieces[q];
                if (pc.a) {
                    var nx = pieces[q + 1];
                    var keep = ignorable.exec(nx.h)[0];
                    nx.h = nx.h.substring(keep.length);
                    out += para + pc.h + keep + "</p>";
                } else if (!isEmpty(pc.h)) {
                    out += "<p" + attrs + ">" + pc.h + "</p>";
                }
            }
            return out;
        });
        html = html.replace(/[\u0001\u0002]/g, "");
        if (html === editor.text)
            return;
        var pos = editor.cursorPosition;
        fmtBusy = true;
        editor.text = html;
        fmtBusy = false;
        editor.cursorPosition = Math.min(pos, editor.length);
        scanAudio();
        syncNote();
    }

    // Dateien per Drag & Drop: Bilder kopieren und einbetten, andere Dateien als Link
    function dropFiles(urls) {
        if (dlg.listNote) {
            showToast(T.i18n("Listen-Notizen enthalten nur reinen Text."));
            return;
        }
        focusEditor();
        for (var i = 0; i < urls.length; ++i) {
            var u = urls[i].toString();
            if (u.indexOf("file://") !== 0) {
                // Web-Link (z. B. aus dem Browser gezogen)
                if (/^[a-z][a-z0-9+.-]*:\/\//i.test(u)) {
                    var p1 = editor.cursorPosition;
                    // Netzwerk-Dateien (smb://, sftp://, ftp:// …) bekommen das Dateisymbol; bei http(s) nur bei bekannter Dateiendung
                    var seg = u.split(/[?#]/)[0].replace(/\/$/, "");
                    seg = decodeURIComponent(seg.substring(seg.lastIndexOf("/") + 1));
                    var mk = fileMarker(seg, /^https?:/i.test(u));
                    insertHtml(p1, '<a href="' + MD.escHtml(u) + '">' + mk + MD.escHtml(mk !== "" ? nameFit(seg) : decodeURIComponent(u.replace(/^[a-z]+:\/\//i, "")).replace(/\/$/, "")) + "</a>\u200b ");
                    syncNote();
                    if (mk !== "")
                        Qt.callLater(dlg.remarkLinks);
                }
                continue;
            }
            var path = urlToPath(u);
            var base = path.substring(path.lastIndexOf("/") + 1);
            if (/\.(mp3|ogg|oga|opus|flac|wav|m4a|aac|wma|mka)$/i.test(base)) {
                var pa = editor.cursorPosition;
                insertHtml(pa, '<a href="audio:' + MD.escHtml(u) + '">\u266A</a>');
                editor.cursorPosition = pa + 1;
                scanAudio();        // stellt die eigene Zeile für den Player sicher
                syncNote();
            } else if (MD.isImageFile(base)) {
                var ext = base.substring(base.lastIndexOf(".") + 1).toLowerCase();
                var name = newImageBase() + "." + ext;
                imgSeq++;
                (function (n) {
                    runCmd("mkdir -p " + shq(imgDirPath) + " && cp -- " + shq(path) + " " + shq(imgDirPath + "/" + n), function (out, code) {
                        if (code === 0)
                            insertImage(n);
                        else
                            showToast(T.i18n("Could not copy the image."));
                    });
                })(name);
            } else {
                var pos0 = editor.cursorPosition;
                // Dateien: nur Link (Klick öffnet im Standard-Programm), mit Symbol je nach Dateityp
                insertHtml(pos0, '<a href="' + u + '">' + fileMarker(base) + MD.escHtml(nameFit(base)) + "</a>\u200b ");
                syncNote();
                Qt.callLater(dlg.remarkLinks);
            }
        }
    }

    // ---- eigenständige Qt-Version: Fenster statt Plasma-Dialog ----
    color: "transparent"
    width: wrap.implicitWidth
    height: wrap.implicitHeight
    // Notizfenster ohne Rahmen und ohne Taskleisteneintrag; gepinnt = hinter anderen Fenstern, Vordergrund = immer oben
    flags: Qt.FramelessWindowHint | (Qt.platform.os === "osx" ? Qt.Window : Qt.Tool)     // macOS: Tool-Fenster verschwinden beim Wechsel in ein anderes Programm
           | (pinned ? Qt.WindowStaysOnBottomHint : 0) | (alwaysTop ? Qt.WindowStaysOnTopHint : 0)
    onXChanged: if (visible) controller.readPositionsSoon()
    onYChanged: if (visible) controller.readPositionsSoon()
    // Verschieben: übernimmt der Fenstermanager? app.py prüft _NET_WM_MOVERESIZE (JWM unter Puppy Linux: nein)
    readonly property bool useSystemMove: (typeof systemMove !== "undefined" ? systemMove : true)
    // Ohne Fenstermanager-Hilfe verschiebt die App selbst (Backend.beginMove folgt der Maus)
    function startWindowMove() { backend.beginMove(dlg); }
    function stopWindowMove() { backend.endMove(); }

    // Position so begrenzen, dass die Notiz immer erreichbar auf einem Bildschirm bleibt
    function clampPos(nx, ny) {
        var scr = Qt.application.screens;
        if (!scr || scr.length === 0)
            return { x: nx, y: ny };
        var minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
        for (var i = 0; i < scr.length; ++i) {
            var s = scr[i];
            var sx, sy, sw, sh;
            if (s.virtualX !== undefined) {
                // Qt.application.screens liefert Screen-Objekte (virtualX/virtualY/width/height)
                sx = s.virtualX; sy = s.virtualY; sw = s.width; sh = s.height;
            } else if (s.geometry !== undefined) {
                sx = s.geometry.x; sy = s.geometry.y; sw = s.geometry.width; sh = s.geometry.height;
            } else {
                return { x: nx, y: ny };
            }
            minX = Math.min(minX, sx);
            minY = Math.min(minY, sy);
            maxX = Math.max(maxX, sx + sw);
            maxY = Math.max(maxY, sy + sh);
        }
        if (!(maxX > minX) || !(maxY > minY))
            return { x: nx, y: ny };
        return {
            x: Math.max(minX - dlg.noteW + 80, Math.min(nx, maxX - 80)),
            y: Math.max(minY, Math.min(ny, maxY - 60))
        };
    }

    Component.onCompleted: {
        var p = clampPos(dlg.x, dlg.y);
        dlg.x = p.x;
        dlg.y = p.y;
        if (dlg.listNote)
            dlg.rebuildTabs();
    }

    // Hinweis: dlg.x/dlg.y sind nach dem Start nicht mehr die tatsächliche Fensterposition (KWin verschiebt das Fenster, Qt erfährt
    // es unter Wayland nicht). Die Position steht im Modell (controller.readPositions) und wird hier nicht überschrieben.
    // Beim Ausblenden wird dlg.x/y aus dem Modell nachgezogen, damit das Fenster beim Einblenden wieder dort erscheint.
    onVisibleChanged: {
        if (!visible) {
            var o = controller.getNote(noteIndex);
            if (o) {
                dlg.x = o.nx;
                dlg.y = o.ny;
            }
        }
    }

    function commitGeometry() {
        controller.updateNote(noteIndex, {
            nw: Math.round(dlg.savedW > 0 ? dlg.savedW : dlg.noteW), nh: Math.round(dlg.savedH > 0 ? dlg.savedH : dlg.noteH)     // währenddessen vergrößert (Menü/Farbwähler): die eigentliche Größe speichern
        });
    }

    function activate() {
        if (typeof dlg.requestActivate === "function")
            dlg.requestActivate();
        editor.forceActiveFocus();
    }

    property int savedH: -1
    property int savedW: -1          // Breite vor dem Vergrößern für den Farbwähler

    // ---- Farbwähler: erscheint, wenn genau ein Farbwert (#rgb, #rrggbb, #rrggbbaa) markiert ist ----
    property var colorSel: null
    property string colorDone: ""

    function colorSelection() {
        var a = editor.selectionStart, b = editor.selectionEnd;
        if (b - a < 3 || b - a > 9)
            return null;
        var t = editor.getText(a, b);
        if (/^[0-9a-fA-F]{3}$|^[0-9a-fA-F]{6}$|^[0-9a-fA-F]{8}$/.test(t) && a > 0 && editor.getText(a - 1, a) === "#") {
            a -= 1;                                   // Doppelklick markiert nur die Ziffern ohne "#"
            t = "#" + t;
        }
        return /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(t) ? { a: a, b: b, text: t } : null;
    }

    function checkColorSelection() {
        if (!editor.ready || editorPtr.active)
            return;
        var sel = colorSelection();
        if (!sel) {
            colorDone = "";
            closeColorPicker();
            return;
        }
        var key = sel.a + ":" + sel.b + ":" + sel.text;
        if (key === colorDone || (colorPop.visible && colorSel && colorSel.a === sel.a && colorSel.b === sel.b && colorSel.text === sel.text))
            return;
        openColorPicker(sel);
    }

    function openColorPicker(sel) {
        if (ctx.visible)
            return;
        colorSel = sel;
        colorPop.load(sel.text);
        colorPop.applyLabel = T.i18n("Apply");
        colorPop.copyLabel = T.i18n("Copy");
        colorPop.pasteLabel = T.i18n("Paste");
        var need = colorPop.height + 16, needW = colorPop.width + 16;
        if (bg.height < need && dlg.savedH < 0) {     // zu niedrige/schmale Notiz: nur solange der Farbwähler offen ist vergrößern (wie beim Menü)
            dlg.savedH = dlg.noteH;
            dlg.noteH = need;
        }
        if (bg.width < needW && dlg.savedW < 0) {
            dlg.savedW = dlg.noteW;
            dlg.noteW = needW;
        }
        var h = colorPop.height;
        var end = editor.mapToItem(bg, 0, 0);
        var r = editor.positionToRectangle(sel.b);
        var y = end.y + r.y + r.height + 6;
        if (y + h > bg.height - 4)                    // unten kein Platz: über der Markierung anzeigen
            y = end.y + editor.positionToRectangle(sel.a).y - h - 6;
        colorPop.x = Math.max(4, Math.min(end.x + r.x - 24, bg.width - colorPop.width - 4));
        colorPop.y = Math.max(4, Math.min(y, bg.height - h - 4));
        colorPop.visible = true;
    }

    function closeColorPicker() {
        if (!colorPop.visible)
            return;
        colorPop.visible = false;
        colorSel = null;
        if (dlg.savedH > 0 && !ctx.visible) {
            dlg.noteH = dlg.savedH;
            dlg.savedH = -1;
        }
        if (dlg.savedW > 0) {
            dlg.noteW = dlg.savedW;
            dlg.savedW = -1;
        }
    }

    function applyColor(hex) {
        var s = colorSel;
        if (!s)
            return;
        if (hex !== s.text) {
            editor.remove(s.a, s.b);
            editor.insert(s.a, hex);
        }
        colorDone = s.a + ":" + (s.a + hex.length) + ":" + hex;     // neue Markierung nicht gleich wieder anbieten
        editor.select(s.a, s.a + hex.length);
        closeColorPicker();
        editor.forceActiveFocus();
    }

    function openMenu(px, py, app) {
        closeColorPicker();
        dlg.menuFolderKey = dlg.listFolderKey;
        dlg.menuFileId = dlg.currentFileId;
        dlg.menuFilePath = dlg.currentFilePath;
        dlg.confirmDelete = false;
        ctx.appMenu = app === true;
        ctx.buildActions();
        // Menü immer vollständig anzeigen (ohne Scrollen): ist die Notiz zu niedrig,
        // wird sie nur solange das Menü offen ist vergrößert.
        var need = ctx.contentH + 16;
        if (bg.height < need && dlg.savedH < 0) {
            dlg.savedH = dlg.noteH;
            dlg.noteH = need;
        }
        if (bg.width < ctx.width + 8 && dlg.savedW < 0) {
            dlg.savedW = dlg.noteW;             // lange Update-Texte: nur solange das Menü offen ist verbreitern
            dlg.noteW = ctx.width + 8;
        }
        ctx.x = Math.max(4, Math.min(px, bg.width - ctx.width - 4));
        ctx.y = Math.max(4, Math.min(py, bg.height - ctx.height - 4));
        ctx.visible = true;
    }

    function closeMenu() {
        ctx.visible = false;
        if (dlg.savedH > 0) {
            dlg.noteH = dlg.savedH;
            dlg.savedH = -1;
        }
        if (dlg.savedW > 0) {
            dlg.noteW = dlg.savedW;
            dlg.savedW = -1;
        }
    }

    // Fenster = Notiz + Rand für den Schatten (Einstellung "Schatten"); die Notiz selbst ist `bg`
    Item {
        id: wrap
        ListModel { id: audioModel }      // Player-Liste (in mainItem, weil Dialog nur einen Item-Kindknoten erlaubt)
        Timer { id: relabelTimer; interval: 300; onTriggered: dlg.remarkLinks() }
        Timer { id: colorTimer; interval: 350; onTriggered: dlg.checkColorSelection() }
        TextMetrics { id: nameMetrics; font: editor.font }
        Connections {
            target: dlg.controller
            ignoreUnknownSignals: true
            function onFileIconsChanged() { Qt.callLater(dlg.remarkLinks); }
            function onAppUpdateTextChanged() { if (ctx.appMenu) ctx.buildActions(); }
            function onIconPathsChanged() {
                // Symboldateien sind jetzt bekannt: Reste von image://icon/ (Plasma) durch echte Symbole ersetzen
                if (!dlg.controller.hasIconProvider && editor.text.indexOf("image://icon/") >= 0)
                    Qt.callLater(dlg.remarkLinks);
            }
        }
        readonly property int shadowN: 12          // Anzahl Schattenschichten = Breite des Schattens in px
        readonly property int shadowM: dlg.controller.showShadow ? shadowN + 2 : 0   // schmaler Rand: weniger Fläche, die Klicks abfängt
        implicitWidth: dlg.noteW + 2 * shadowM
        implicitHeight: dlg.noteH + 2 * shadowM
        width: implicitWidth
        height: implicitHeight

        // Schatten: viele gestapelte, abgerundete Umrisse des Blattes (inkl. abgeschnittener Ecke), nach außen immer schwächer
        Repeater {
            model: dlg.controller.showShadow ? wrap.shadowN : 0
            delegate: Shape {
                required property int index
                readonly property real e: index + 1
                // Deckkraft so, dass die Gesamtstärke quadratisch bis 0 ausläuft (letzte Schicht praktisch unsichtbar)
                readonly property real a: 0.40 * (2 * (1 - e / wrap.shadowN) + 1 / wrap.shadowN) / wrap.shadowN
                readonly property real r: 4 + e
                readonly property real w: bg.width
                readonly property real h: bg.height
                readonly property real c: bg.cut ? bg.corner : 0
                readonly property bool pin: dlg.pinned
                readonly property real rc: 6 + 1.5 * e                    // Rundung der Schnittenden
                readonly property real tg: c > 0 ? 0.4142 * rc : 0        // Tangentenlänge (Knick 45°)
                readonly property real vx1: c > 0 ? c - 0.4142 * e : -e + r
                readonly property real vy2: c > 0 ? h - c + 0.4142 * e - tg : h + e - r
                // Innenkontur (Loch): wie die Schattenkontur, aber mit ie = -0.5 knapp innerhalb des Blattrands
                readonly property real ie: -0.5
                readonly property real ri: 4 + ie
                readonly property real rci: 6 + 1.5 * ie
                readonly property real tgi: c > 0 ? 0.4142 * rci : 0
                readonly property real vx1i: c > 0 ? c - 0.4142 * ie : -ie + ri
                readonly property real vy2i: c > 0 ? h - c + 0.4142 * ie - tgi : h + ie - ri
                readonly property real t0: bg.rad         // gepinnt: Schatten beginnt unterhalb der runden oberen Ecken
                x: bg.x; y: bg.y     // kein Versatz nach unten: sonst entsteht unten ein 5 px breiter gleichfarbiger Streifen
                width: bg.width; height: bg.height
                z: -1
                ShapePath {
                    fillRule: ShapePath.OddEvenFill      // Loch in Blattform: Schatten nur außerhalb des Blatts
                    fillColor: Qt.rgba(0, 0, 0, a * dlg.paperAlpha)   // Schatten macht die Transparenz mit
                    strokeColor: "transparent"
                    // gepinnt: kein Schatten an der Oberkante, an den Seiten keilförmig von oben (0) nach unten (voll)
                    startX: pin ? 0 : -e + r; startY: pin ? t0 : -e
                    PathLine { x: pin ? w : w + e - r; y: pin ? t0 : -e }
                    PathArc { x: pin ? w : w + e; y: pin ? t0 : -e + r; radiusX: r; radiusY: r }
                    PathLine { x: w + e; y: h + e - r }
                    PathArc { x: w + e - r; y: h + e; radiusX: r; radiusY: r }
                    // Enden des Schrägschnitts: weich gerundet statt spitz (Radius wächst mit dem Abstand)
                    PathLine { x: vx1 + tg; y: h + e }
                    PathArc { x: vx1 - tg * 0.7071; y: h + e - tg * 0.7071; radiusX: rc; radiusY: rc }
                    PathLine { x: -e + tg * 0.7071; y: vy2 + tg + tg * 0.7071 }
                    PathArc { x: -e; y: vy2; radiusX: rc; radiusY: rc }
                    PathLine { x: pin ? 0 : -e; y: pin ? t0 : -e + r }
                    PathArc { x: pin ? 0 : -e + r; y: pin ? t0 : -e; radiusX: r; radiusY: r }
                    PathMove { x: pin ? 0 : -ie + ri; y: pin ? t0 : -ie }
                    PathLine { x: pin ? w : w + ie - ri; y: pin ? t0 : -ie }
                    PathArc { x: pin ? w : w + ie; y: pin ? t0 : -ie + ri; radiusX: ri; radiusY: ri }
                    PathLine { x: w + ie; y: h + ie - ri }
                    PathArc { x: w + ie - ri; y: h + ie; radiusX: ri; radiusY: ri }
                    PathLine { x: vx1i + tgi; y: h + ie }
                    PathArc { x: vx1i - tgi * 0.7071; y: h + ie - tgi * 0.7071; radiusX: rci; radiusY: rci }
                    PathLine { x: -ie + tgi * 0.7071; y: vy2i + tgi + tgi * 0.7071 }
                    PathArc { x: -ie; y: vy2i; radiusX: rci; radiusY: rci }
                    PathLine { x: pin ? 0 : -ie; y: pin ? t0 : -ie + ri }
                    PathArc { x: pin ? 0 : -ie + ri; y: pin ? t0 : -ie; radiusX: ri; radiusY: ri }
                }
            }
        }

    Rectangle {
        id: bg
        x: wrap.shadowM
        y: wrap.shadowM
        implicitWidth: dlg.noteW
        implicitHeight: dlg.noteH
        width: dlg.noteW
        height: dlg.noteH
        color: "transparent"

        // Unsichtbare Bildprobe (synchron) für die Originalgröße eingefügter Bilder
        Image { id: probe; visible: false; asynchronous: false; cache: false }

        ExecSource {
            id: imgExec
            engine: "executable"
            connectedSources: []
            onNewData: (source, data) => {
                disconnectSource(source);
                var m = /FSN-IMG (\d+)/.exec(source);
                if (!m)
                    return;
                var cb = dlg.imgCallbacks[m[1]];
                delete dlg.imgCallbacks[m[1]];
                if (cb)
                    cb(String(data["stdout"] || ""), Number(data["exit code"]));
            }
        }
        Connections {                       // Abgleich mit Nextcloud hat den Inhalt dieser Notiz ersetzt
            target: dlg.controller
            function onExternalNote(id, html, plain) {
                if (dlg.listNote)
                    dlg.applyListExternal(id, plain);   // nur der betroffene Datei-Tab, nicht das Ordnerfenster
                else if (id === dlg.noteId)
                    dlg.applyExternal(html, plain);
            }
        }
        Timer { id: toastTimer; interval: 3500; onTriggered: dlg.toast = "" }

        // ---- Haftnotiz-Papier mit deutlich umgeblätterter Ecke unten links (nach Zeichnung des Nutzers) ----
        // Die Ecke ist schräg abgeschnitten. Die Klappe liegt auf der Schnittkante: flache, leicht
        // durchhängende Oberkante, Spitze bei (34|37) und eine geschwungene Rechtskante, die rechts
        // neben dem Schnitt auf die Unterkante trifft (Maße in px, von der Ecke aus gemessen).
        readonly property bool cut: dlg.controller.showCorner   // Einstellung "Papierecke anzeigen"
        readonly property real corner: 27     // Länge der Schnittkante an jeder Seite
        readonly property real rad: 4         // Radius der übrigen Ecken
        readonly property real fy: height - corner
        // Punkte der Klappenkurve (linke Spitze -> untere Spitze), um e schräg nach oben rechts verschoben;
        // der Versatz wird zu beiden Spitzen hin 0, damit der Schatten dort weich ausläuft
        function flapPts(e) {
            var H = height;
            var segs = [
                { q: true, a: [3.8, -23.2], c: [11, -22.4], b: [19.5, -21.5] },
                { q: true, a: [19.5, -21.5], c: [21.4, -21.3], b: [21.1, -19.2] },
                { q: false, a: [21.1, -19.2], c1: [20.7, -12], c2: [22.8, -6.5], b: [26.5, -1] }
            ];
            var N = 10, pts = [], n = segs.length * N;
            for (var i = 0; i < segs.length; ++i) {
                var g = segs[i];
                for (var k = (i === 0 ? 0 : 1); k <= N; ++k) {
                    var t = k / N, u = 1 - t, x, y;
                    if (g.q) {
                        x = u * u * g.a[0] + 2 * u * t * g.c[0] + t * t * g.b[0];
                        y = u * u * g.a[1] + 2 * u * t * g.c[1] + t * t * g.b[1];
                    } else {
                        x = u * u * u * g.a[0] + 3 * u * u * t * g.c1[0] + 3 * u * t * t * g.c2[0] + t * t * t * g.b[0];
                        y = u * u * u * g.a[1] + 3 * u * u * t * g.c1[1] + 3 * u * t * t * g.c2[1] + t * t * t * g.b[1];
                    }
                    var f = (i * N + k) / n;
                    var w = Math.pow(Math.sin(Math.PI * f), 0.7);
                    pts.push(Qt.point(x + 0.5 + e * w, H + y - 0.5 - e * w));
                }
            }
            return pts;
        }
        Shape {
            id: paper
            anchors.fill: parent
            z: -1
            layer.enabled: true
            layer.samples: 4

            // Blatt
            ShapePath {
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: bg.height
                    GradientStop { position: 0.0; color: dlg.pa(Qt.lighter(dlg.paperColor, 1.03)) }
                    GradientStop { position: 1.0; color: dlg.pa(Qt.darker(dlg.paperColor, 1.02)) }
                }
                strokeColor: dlg.pa(Qt.darker(dlg.paperColor, 1.3))
                strokeWidth: 1
                startX: bg.rad + 0.5
                startY: 0.5
                PathLine { x: bg.width - bg.rad - 0.5; y: 0.5 }
                PathArc { x: bg.width - 0.5; y: bg.rad + 0.5; radiusX: bg.rad; radiusY: bg.rad }
                PathLine { x: bg.width - 0.5; y: bg.height - bg.rad - 0.5 }
                PathArc { x: bg.width - bg.rad - 0.5; y: bg.height - 0.5; radiusX: bg.rad; radiusY: bg.rad }
                // mit Ecke: (fast) gerader Schnitt; ohne Ecke: normal gerundete Ecke
                PathLine { x: bg.cut ? bg.corner : bg.rad + 0.5; y: bg.height - 0.5 }
                PathArc { x: 0.5; y: bg.cut ? bg.fy : bg.height - bg.rad - 0.5
                          radiusX: bg.cut ? 400 : bg.rad; radiusY: bg.cut ? 400 : bg.rad }
                PathLine { x: 0.5; y: bg.rad + 0.5 }
                PathArc { x: bg.rad + 0.5; y: 0.5; radiusX: bg.rad; radiusY: bg.rad }
            }

        }

        // Klappe samt Schatten (nur mit Papierecke)
        Shape {
            id: flapShape
            anchors.fill: parent
            z: 5                 // liegt über dem Text: Text läuft unter der Ecke durch
            visible: bg.cut
            layer.enabled: true
            layer.samples: 4

            // weicher Schatten der Klappe auf dem Blatt (mehrere dünne Lagen); jede Lage ist die Kurve der Klappe,
            // schräg nach oben rechts (weg von der Kante) verschoben - der Versatz läuft zu den Spitzen hin gegen 0
            ShapePath { fillColor: Qt.rgba(0, 0, 0, 0.022); strokeColor: "transparent"; startX: bg.flapPts(0.5)[0].x; startY: bg.flapPts(0.5)[0].y; PathPolyline { path: bg.flapPts(0.5) } }
            ShapePath { fillColor: Qt.rgba(0, 0, 0, 0.022); strokeColor: "transparent"; startX: bg.flapPts(1)[0].x; startY: bg.flapPts(1)[0].y; PathPolyline { path: bg.flapPts(1) } }
            ShapePath { fillColor: Qt.rgba(0, 0, 0, 0.022); strokeColor: "transparent"; startX: bg.flapPts(1.5)[0].x; startY: bg.flapPts(1.5)[0].y; PathPolyline { path: bg.flapPts(1.5) } }
            ShapePath { fillColor: Qt.rgba(0, 0, 0, 0.022); strokeColor: "transparent"; startX: bg.flapPts(2)[0].x; startY: bg.flapPts(2)[0].y; PathPolyline { path: bg.flapPts(2) } }
            ShapePath { fillColor: Qt.rgba(0, 0, 0, 0.022); strokeColor: "transparent"; startX: bg.flapPts(2.5)[0].x; startY: bg.flapPts(2.5)[0].y; PathPolyline { path: bg.flapPts(2.5) } }
            ShapePath { fillColor: Qt.rgba(0, 0, 0, 0.022); strokeColor: "transparent"; startX: bg.flapPts(3)[0].x; startY: bg.flapPts(3)[0].y; PathPolyline { path: bg.flapPts(3) } }
            // Klappe nach Bildvorlage ecke2.jpg: dunkel-olivfarben an der Schnittkante,
            // cremig-hell zur Spitze, ohne Kontur
            ShapePath {
                fillGradient: LinearGradient {
                    x1: 13.5; y1: bg.height - 13.5
                    x2: 21.5; y2: bg.height - 21.5
                    GradientStop { position: 0.00; color: Qt.darker(dlg.paperColor, 1.4) }
                    GradientStop { position: 0.20; color: Qt.darker(dlg.paperColor, 1.12) }
                    GradientStop { position: 0.55; color: Qt.tint(dlg.paperColor, "#D0FFFFFF") }
                    GradientStop { position: 1.00; color: Qt.tint(dlg.paperColor, "#80FFFFFF") }
                }
                strokeColor: "transparent"
                startX: 3.8; startY: bg.height - 23.2
                PathQuad { x: 19.5; y: bg.height - 21.5
                           controlX: 11; controlY: bg.height - 22.4 }
                PathQuad { x: 21.1; y: bg.height - 19.2
                           controlX: 21.4; controlY: bg.height - 21.3 }
                PathCubic { x: 26.5; y: bg.height - 1
                            control1X: 20.7; control1Y: bg.height - 12; control2X: 22.8; control2Y: bg.height - 6.5 }
                PathLine { x: 3.8; y: bg.height - 23.2 }
            }
        }

        // "Positionen zurücksetzen" aus dem Widget-Menü
        // (muss innerhalb des mainItem stehen: PlasmaCore.Dialog akzeptiert nur Items als Kinder)
        Connections {
            target: dlg.controller
            function onResetCounterChanged() {
                var o = dlg.controller.getNote(dlg.noteIndex);
                if (o) {
                    dlg.x = o.nx;
                    dlg.y = o.ny;
                }
            }
        }

        // ---- Kopfzeile: Griff zum Verschieben ----
        Rectangle {
            id: header
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: 24
            radius: 5
            color: dlg.pa(Qt.darker(dlg.paperColor, 1.08))

            // untere Ecken eckig lassen
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: parent.radius
                color: parent.color
            }

            // Verschieben übernimmt der Fenstermanager (KWin): ruckelfrei unter Wayland und X11.
            // Eine eigene Positionsberechnung ist unter Wayland nicht zuverlässig möglich.
            Item {
                id: dragArea
                anchors { left: parent.left; right: buttons.left; top: parent.top; bottom: parent.bottom }

                HoverHandler {
                    cursorShape: dlg.pinned ? Qt.ArrowCursor : Qt.OpenHandCursor
                }
                DragHandler {
                    id: moveHandler
                    enabled: !dlg.pinned
                    target: null
                    acceptedButtons: Qt.LeftButton
                    grabPermissions: PointerHandler.CanTakeOverFromAnything
                    // Fenstermanager verschiebt (ruckelfrei: KWin, Xfwm, Wayland). Kennt er
                    // _NET_WM_MOVERESIZE nicht (JWM unter Puppy Linux), verschiebt die App das Fenster selbst.
                    onActiveChanged: {
                        if (!active || dlg.pinned) {
                            dlg.stopWindowMove();
                            return;
                        }
                        ctx.visible = false;
                        dlg.activate();
                        if (dlg.useSystemMove) {
                            if (typeof dlg.startSystemMove === "function")
                                dlg.startSystemMove();
                            else
                                console.warn("freenotes: startSystemMove() nicht verfügbar");
                        } else {
                            dlg.startWindowMove();
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: dlg.pinned
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.ArrowCursor
                    onPressed: mouse => { dlg.activate(); mouse.accepted = true; }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: eventPoint => {
                        var p = dragArea.mapToItem(bg, eventPoint.position.x, eventPoint.position.y);
                        dlg.openMenu(p.x, p.y);
                    }
                }

                // Titel = erste nicht leere Zeile der Notiz (leer: Platzhalter-Punkte)
                Text {
                    anchors { left: parent.left; right: parent.right; leftMargin: 28; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    text: dlg.titleLine !== "" ? dlg.titleLine : "· · ·"
                    horizontalAlignment: dlg.titleLine !== "" ? Text.AlignLeft : Text.AlignHCenter
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: dlg.titleLine !== "" ? dlg.textColor : Qt.darker(dlg.paperColor, 2.4)
                    font.pixelSize: 13
                    font.bold: dlg.titleLine !== ""
                }
            }

            // Stecknadel (Komplementärfarbe der Notiz): gepinnte Notizen bleiben auf dem Desktop (hinter anderen Fenstern) und lassen sich nicht verschieben
            Item {
                id: pinItem
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 22

                Item {
                    id: pinGlyph
                    anchors.fill: parent
                    rotation: (dlg.pinned || dlg.alwaysTop) ? 0 : -20
                    transformOrigin: Item.Bottom
                    opacity: 1.0
                    Behavior on rotation { NumberAnimation { duration: 150 } }

                    // Nadel: nach dem Eindrücken (gepinnt) kürzer, weil sie tiefer im Papier steckt
                    Rectangle {
                        x: 8; y: head.y + 10
                        width: 2; height: dlg.pinned ? 6 : 11; radius: 1
                        color: "#8d8d8d"
                        Behavior on height { NumberAnimation { duration: 150 } }
                    }
                    // runder Kopf
                    Rectangle {
                        id: head
                        x: 3; y: dlg.pinned ? 4 : 0
                        width: 12; height: 12; radius: 6
                        Behavior on y { NumberAnimation { duration: 150 } }
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.hsla(dlg.pinHue, 0.85, 0.62, 1) }
                            GradientStop { position: 1.0; color: Qt.hsla(dlg.pinHue, 0.75, 0.38, 1) }
                        }
                    }
                    // Glanzpunkt
                    Rectangle { x: 5.5; y: head.y + 2; width: 3.5; height: 2.5; radius: 1.25; color: "#ffffff"; opacity: 0.7 }
                }

                MouseArea {
                    id: pinArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: mouse => dlg.togglePin(mouse.button === Qt.MiddleButton ? controller.topModifier : mouse.modifiers)   // Mittelklick = immer im Vordergrund ein/aus
                    QQC2.ToolTip.visible: containsMouse
                    QQC2.ToolTip.delay: 600
                    QQC2.ToolTip.text: dlg.alwaysTop ? T.i18n("Click, middle click or %1 + click: back to normal window", dlg.controller.topModifierName)
                        : (dlg.pinned ? T.i18n("Click: unpin from desktop") : T.i18n("Click: pin to desktop")) + "\n" + T.i18n("Middle click or %1 + click: always on top", dlg.controller.topModifierName)
                }
            }

            Row {
                id: buttons
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 2

                // Liedtext-Funktion: Notensymbol startet/stoppt die Liedtext-Anzeige in dieser Notiz
                Rectangle {
                    visible: !dlg.listNote
                    width: 20; height: 20; radius: 3
                    color: lrBtnArea.containsMouse ? Qt.darker(dlg.paperColor, 1.2) : "transparent"   // Hintergrund nur bei Hover
                    Item {
                        anchors.centerIn: parent
                        width: 12; height: 12
                        Rectangle { x: 0.5; y: 7; width: 6; height: 4.5; radius: 2.2; color: dlg.textColor; rotation: -20 }
                        Rectangle { x: 5.6; y: 0.5; width: 1.4; height: 9; color: dlg.textColor }
                        Rectangle { x: 5.6; y: 0.5; width: 4.5; height: 1.4; color: dlg.textColor }
                        Rectangle { x: 8.7; y: 1.2; width: 1.4; height: 3.2; color: dlg.textColor }
                        // inaktiv: Symbol durchgestrichen, bei aktiver Liedtext-Anzeige normal
                        // Diagonale von oben links nach unten rechts: die Note selbst liest sich von
                        // unten links nach oben rechts, ein gegenlaeufiger Strich wuerde mit ihr verschmelzen
                        Rectangle {
                            objectName: "lrStrike"
                            x: -1; y: 5.35; width: 14; height: 1.3; radius: 0.65
                            color: dlg.textColor; rotation: 45
                            visible: !dlg.lyricsActive
                        }
                    }
                    MouseArea {
                        id: lrBtnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: dlg.toggleLyrics()
                    }
                    QQC2.ToolTip.visible: lrBtnArea.containsMouse
                    QQC2.ToolTip.delay: 500
                    QQC2.ToolTip.text: dlg.lyricsActive ? T.i18n("Stop lyrics") : T.i18n("Show lyrics in this note (note must be empty)")
                }

                // Sync-Anzeige (Umriss-Wolke wie die anderen Symbole): Notiz wird abgeglichen; ruhig = in Ordnung, pulsierend = läuft gerade, rot = Fehler. Klick: Einstellungen
                Rectangle {
                    id: syncInd
                    visible: (dlg.controller.syncOn && dlg.syncFlag) || (dlg.listNote && dlg.controller.listSyncOn)
                    width: 20
                    height: 20
                    radius: 3
                    color: syncArea.containsMouse ? Qt.darker(dlg.paperColor, 1.2) : "transparent"
                    readonly property string st: dlg.listNote ? dlg.controller.listSyncState : dlg.controller.syncState
                    readonly property color tint: st === "error" ? "#c0392b" : dlg.textColor
                    property real pulse: 1.0
                    SequentialAnimation on pulse {
                        running: syncInd.visible && syncInd.st === "busy"
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.1; duration: 450; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 1.0; duration: 450; easing.type: Easing.InOutSine }
                    }
                    Item {
                        anchors.centerIn: parent
                        width: 17; height: 12
                        opacity: syncInd.st === "busy" ? syncInd.pulse : (syncInd.st === "error" ? 1.0 : 0.9)
                        scale: syncInd.st === "busy" ? 1.0 + 0.3 * syncInd.pulse : 1.0
                        // SVG statt Shape: wird von Qt selbst geglättet gerendert (unabhängig von Multisampling/Grafiktreiber), Farbe per Data-URL
                        Image {
                            anchors.fill: parent
                            sourceSize: Qt.size(68, 48)            // 4-fach gerendert, wird glatt verkleinert (auch bei HiDPI scharf)
                            smooth: true
                            mipmap: true
                            source: "data:image/svg+xml;utf8," + encodeURIComponent(
                                '<svg xmlns="http://www.w3.org/2000/svg" width="17" height="12" viewBox="0 0 17 12">'
                                + '<path d="M3.6 11H12.96A2.76 2.76 0 0 0 12.96 5.5A3.5 3.5 0 0 0 6.5 5.5A3.1 3.1 0 0 0 3.6 11Z" fill="none" stroke="'
                                + syncInd.tint + '" stroke-width="1.5" stroke-linejoin="round" stroke-linecap="round"/></svg>')
                        }
                        // Fehler: Ausrufezeichen im Inneren
                        Text {
                            visible: syncInd.st === "error"
                            anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: 1 }
                            text: "!"
                            color: syncInd.tint
                            font.pixelSize: 8
                            font.bold: true
                        }
                    }
                    MouseArea {
                        id: syncArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: dlg.listNote ? dlg.controller.listSyncNow(true) : dlg.controller.syncNow(true)
                    }
                    QQC2.ToolTip.visible: syncArea.containsMouse
                    QQC2.ToolTip.delay: 500
                    QQC2.ToolTip.text: st === "busy" ? T.i18n("Syncing …") : (st === "error" ? T.i18n("Sync failed – click to retry") : T.i18n("Sync active – click to sync now"))
                }

                Repeater {
                    model: [
                        { glyph: "+", tip: "new" },
                        { glyph: "⋯", tip: "menu" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property string actionTip: modelData.tip === "new" ? (dlg.listNote ? T.i18n("New tab") : T.i18n("New note")) : T.i18n("Options")
                        width: 20
                        height: 20
                        radius: 3
                        color: btnArea.containsMouse ? Qt.darker(dlg.paperColor, 1.2) : "transparent"
                        // Symbole gezeichnet (statt Schriftzeichen), damit beide exakt auf einer Linie liegen;
                        // fuer Listen-Fenster stattdessen das Neu-Tab-Icon (SVG-Data-URL dlg.newTabIcon) in Textfarbe
                        Item {
                            anchors.centerIn: parent
                            width: 20; height: 20
                            Rectangle { visible: modelData.tip === "new" && !dlg.listNote; anchors.centerIn: parent; width: 10; height: 1.5; color: dlg.textColor }
                            Rectangle { visible: modelData.tip === "new" && !dlg.listNote; anchors.centerIn: parent; width: 1.5; height: 10; color: dlg.textColor }
                            Image {
                                visible: modelData.tip === "new" && dlg.listNote
                                anchors.centerIn: parent
                                // Item-Verhaeltnis = Icon-Verhaeltnis (54:31.5 = 18:10.5) wie bei der Wolke
                                // (17:12): so kann kein Qt-Build das Icon verzerren, auch wenn er die SVG
                                // in Item-Groesse statt sourceSize rasterisiert.
                                width: 18; height: 10.5
                                source: dlg.newTabIcon
                                // PreserveAspectFit noetig: Image streckt standardmaessig.
                                fillMode: Image.PreserveAspectFit
                                // sourceSize trifft das viewBox-Verhältnis exakt (54:31.5 = 216:126),
                                // 4-fach rasterisiert für HiDPI.
                                sourceSize: Qt.size(216, 126)
                                smooth: true
                            }
                            Row {
                                visible: modelData.tip !== "new"
                                anchors.centerIn: parent
                                spacing: 2
                                Repeater {
                                    model: 3
                                    Rectangle { width: 2.5; height: 2.5; radius: 1.25; color: dlg.textColor }
                                }
                            }
                        }
                        MouseArea {
                            id: btnArea
                            objectName: modelData.tip
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: {
                                if (modelData.tip === "new") {
                                    if (dlg.listNote)
                                        dlg.showTabInput("new");
                                    else
                                        dlg.controller.addNote(dlg.noteIndex);
                                } else {
                                    dlg.openMenu(bg.width - 200, header.height);
                                }
                            }
                        }
                        QQC2.ToolTip.visible: btnArea.containsMouse
                        QQC2.ToolTip.delay: 500
                        QQC2.ToolTip.text: actionTip
                        
                    }
                }
            }
        }

        // ---- Datei-Tabs des Listen-Ordners; bei normalen Notizen Hoehe 0 ----
        Rectangle {
            id: tabStrip
            anchors { left: parent.left; right: parent.right; top: header.bottom }
            height: dlg.listNote ? 34 : 0
            visible: dlg.listNote
            clip: true
            color: dlg.pa(Qt.darker(dlg.paperColor, 1.04))
            // Schwellwert gegen die Streifenbreite (nicht die pfeilabhaengige TabView-Breite),
            // damit sichtbarkeit <-> breite keine Binding-Loop bildet.
            readonly property bool overflow: tabView.contentWidth > tabStrip.width - 60

            // Pfeile an den Enden nur bei ueberlaufender Leiste; deaktiviert, wenn in die
            // Richtung nichts mehr kommt. Der Neu-Tab-Plus sitzt in der Titelleiste.
            Rectangle {
                id: tabLeftBtn
                objectName: "tabLeftBtn"
                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: 2; topMargin: 3; bottomMargin: 3 }
                width: 20
                radius: 3
                visible: tabStrip.overflow
                // Gleiches Stilprinzip wie die Titelleisten-Icons: transparent, Hover-Hintergrund,
                // gezeichneter Chevron in Textfarbe; deaktiviert nur blass statt grauem Button.
                property bool enabled: tabView.contentX > 1
                opacity: enabled ? 1.0 : 0.35
                color: leftArea.containsMouse && enabled ? Qt.darker(dlg.paperColor, 1.2) : "transparent"
                signal clicked()
                onClicked: tabView.contentX = Math.max(0, tabView.contentX - Math.max(140, tabView.width * 0.7))
                Shape {
                    anchors.centerIn: parent
                    width: 7; height: 12
                    ShapePath {
                        strokeColor: dlg.textColor
                        strokeWidth: 1.5
                        fillColor: "transparent"
                        joinStyle: ShapePath.RoundJoin
                        capStyle: ShapePath.RoundCap
                        startX: 5.5; startY: 1.5
                        PathLine { x: 1.5; y: 6 }
                        PathLine { x: 5.5; y: 10.5 }
                    }
                }
                MouseArea {
                    id: leftArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: parent.enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.clicked()
                }
                QQC2.ToolTip.visible: leftArea.containsMouse
                QQC2.ToolTip.delay: 500
                QQC2.ToolTip.text: T.i18n("Scroll tabs left")
            }
            Rectangle {
                id: tabRightBtn
                objectName: "tabRightBtn"
                anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 2; topMargin: 3; bottomMargin: 3 }
                width: 20
                radius: 3
                visible: tabStrip.overflow
                property bool enabled: tabView.contentX < tabView.contentWidth - tabView.width - 1
                opacity: enabled ? 1.0 : 0.35
                color: rightArea.containsMouse && enabled ? Qt.darker(dlg.paperColor, 1.2) : "transparent"
                signal clicked()
                onClicked: tabView.contentX = Math.min(tabView.contentWidth - tabView.width, tabView.contentX + Math.max(140, tabView.width * 0.7))
                Shape {
                    anchors.centerIn: parent
                    width: 7; height: 12
                    ShapePath {
                        strokeColor: dlg.textColor
                        strokeWidth: 1.5
                        fillColor: "transparent"
                        joinStyle: ShapePath.RoundJoin
                        capStyle: ShapePath.RoundCap
                        startX: 1.5; startY: 1.5
                        PathLine { x: 5.5; y: 6 }
                        PathLine { x: 1.5; y: 10.5 }
                    }
                }
                MouseArea {
                    id: rightArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: parent.enabled
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.clicked()
                }
                QQC2.ToolTip.visible: rightArea.containsMouse
                QQC2.ToolTip.delay: 500
                QQC2.ToolTip.text: T.i18n("Scroll tabs right")
            }

            ListView {
                id: tabView
                objectName: "tabView"
                x: tabLeftBtn.visible ? tabLeftBtn.x + tabLeftBtn.width + 2 : 4
                y: 3
                width: parent.width - x - (tabRightBtn.visible ? tabRightBtn.width + 4 : 4)
                height: parent.height - 6
                orientation: ListView.Horizontal
                spacing: 2
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                onContentXChanged: if (!dlg.tabRebuild) dlg.tabScrollMemory = contentX
                model: dlg.tabModel
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: 128
                    height: 26
                    radius: 3
                    color: dlg.currentTab === index ? Qt.darker(dlg.paperColor, 1.18) : "transparent"
                    border.width: dlg.currentTab === index ? 1 : 0
                    border.color: Qt.darker(dlg.paperColor, 1.35)
                    Text {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                                  leftMargin: 6; rightMargin: 6 }
                        text: dlg.tabTitle(modelData.path)
                        elide: Text.ElideRight
                        color: dlg.textColor
                        font.pixelSize: 12
                        font.bold: dlg.currentTab === index
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                dlg.selectTab(index);
                                var p = mapToItem(bg, mouse.x, mouse.y);
                                dlg.openMenu(p.x, p.y);
                            } else {
                                dlg.selectTab(index);
                            }
                        }
                        QQC2.ToolTip.visible: containsMouse
                        QQC2.ToolTip.delay: 500
                        QQC2.ToolTip.text: modelData.path
                    }
                }
            }

            // Mausrad scrollt die Tab-Leiste horizontal; NoButton lässt Klicks zu den Tabs durch.
            MouseArea {
                anchors.fill: tabView
                acceptedButtons: Qt.NoButton
                hoverEnabled: false
                onWheel: wheel => {
                    var step = wheel.angleDelta.y !== 0 ? -wheel.angleDelta.y : wheel.angleDelta.x;
                    if (step === 0)
                        return;
                    tabView.contentX = Math.max(0, Math.min(tabView.contentWidth - tabView.width, tabView.contentX + step));
                    wheel.accepted = true;
                }
            }
        }

        // ---- Textbereich: ein einziger WYSIWYG-Editor (Bilder bleiben beim Tippen sichtbar) ----
        Timer { id: fitTimer; interval: 200; onTriggered: dlg.fitImages() }
        // Schlichtes Flickable statt ScrollView: der Plasma-Stil der ScrollView reservierte unten Platz (Text reichte nicht bis zum Rand)
        // Maske in Form des Blattes: Text wird an der schrägen Papierecke abgeschnitten (nichts ragt unter der Ecke heraus)
        Item {
            id: textMask
            visible: false
            layer.enabled: true
            width: scroll.width; height: scroll.height
            Shape {
                anchors.fill: parent
                ShapePath {
                    fillColor: "black"; strokeColor: "transparent"
                    startX: 0; startY: 0
                    PathLine { x: scroll.width; y: 0 }
                    PathLine { x: scroll.width; y: scroll.height }
                    PathLine { x: bg.corner - scroll.x + 1; y: scroll.height }
                    PathLine { x: -scroll.x; y: bg.fy - scroll.y }
                    PathLine { x: 0; y: bg.fy - scroll.y }
                }
            }
        }
        Flickable {
            id: scroll
            visible: !dlg.lyricsActive                   // während der Liedtext-Anzeige übernimmt lyricsScroll
            layer.enabled: bg.cut && GraphicsInfo.api !== GraphicsInfo.Software   // Shader-Maske nur mit GPU/RHI-Backend
            layer.effect: MultiEffect { maskEnabled: true; maskSource: textMask }
            onWidthChanged: fitTimer.restart()
            anchors { left: parent.left; right: parent.right; top: tabStrip.bottom; bottom: parent.bottom
                      leftMargin: 4; rightMargin: 4; bottomMargin: 0 }   // Text reicht bis zum unteren Rand (unter die Papierecke)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            bottomMargin: 34   // Platz am Textende über Ecke/Anfasser (kein bottomPadding: der schneidet den Text 34 px über dem Rand ab)
            QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                // nur beim Scrollen oder wenn die Maus darüber ist sichtbar (der Plasma-Stil zeigt ihn sonst immer)
                opacity: (active || hovered || pressed) ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 250 } }
            }

            QQC2.TextArea.flickable: QQC2.TextArea {
                id: editor
                objectName: "noteEditor"
                property bool ready: false
                textFormat: dlg.listNote ? TextEdit.PlainText : TextEdit.RichText
                wrapMode: TextEdit.Wrap
                selectByMouse: true
                persistentSelection: true
                readOnly: dlg.lyricsActive   // während der Liedtext-Anzeige schreibgeschützt
                color: dlg.textColor
                selectionColor: Qt.darker(dlg.paperColor, 1.6)
                selectedTextColor: "white"
                placeholderText: T.i18n("Write something…")
                placeholderTextColor: Qt.darker(dlg.paperColor, 1.7)
                font.pixelSize: dlg.fontSize
                font.hintingPreference: Font.PreferFullHinting   // schärfere Glyphen (Qt ignoriert die System-Subpixel-Einstellung)
                bottomPadding: 0          // nicht erhöhen: Qt schneidet den Text sonst genau um diesen Betrag über dem unteren Rand ab (Platz am Ende: scroll.bottomMargin)
                background: null
                onSelectionStartChanged: if (ready) colorTimer.restart()
                onSelectionEndChanged: if (ready) colorTimer.restart()
                PointHandler {                    // passiv: nur um zu wissen, ob gerade mit der Maus markiert wird
                    id: editorPtr
                    acceptedButtons: Qt.LeftButton
                    onActiveChanged: if (!active) colorTimer.restart()
                }
                Component.onCompleted: {
                    if (dlg.listNote) {
                        dlg.rebuildTabs();          // .txt/.md/.lst unverändert als Klartext anzeigen
                    } else {
                        var h = MD.fixHtml(dlg.startHtml);
                        if (h === "" && dlg.startText !== "") {
                            // alte Notiz (Markdown/Klartext) -> Editor-HTML
                            h = MD.toHtml(dlg.startText, { editable: true, fontSize: dlg.fontSize, imgDirUrl: dlg.imgDirUrl,
                                                           maxWidth: dlg.imgMaxWidth(),
                                                           sizeOf: dlg.imageSize, textColor: dlg.textColor, linkColor: "#0b5cad" });
                        }
                        if (h !== "")
                            text = h;
                        dlg.updateImgRefs(dlg.startText);
                    }
                    ready = true;
                    if (dlg.listNote)
                        dlg.loadCurrentTab(true);
                    dlg.scanAudio();
                    fitTimer.restart();
                    if ((dlg.listNote && dlg.currentFileId === "") || (!dlg.listNote && dlg.startText === "" && dlg.startHtml === ""))
                        forceActiveFocus();
                }
                Keys.onPressed: event => {
                    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
                    if (!dlg.listNote && ((ctrl && event.key === Qt.Key_V) || ((event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_Insert))) {
                        event.accepted = true;
                        dlg.pasteSmart(true);
                    } else if (!dlg.listNote && ctrl && event.key === Qt.Key_B) {
                        event.accepted = true;
                        dlg.fmtWrap("**");
                    } else if (!dlg.listNote && ctrl && event.key === Qt.Key_I) {
                        event.accepted = true;
                        dlg.fmtWrap("*");
                    } else if (ctrl && (event.modifiers & Qt.AltModifier) && event.key === Qt.Key_D) {
                        event.accepted = true;
                        dlg.debugRects = !dlg.debugRects;
                    } else if (!dlg.listNote && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !ctrl) {
                        Qt.callLater(function () { dlg.afterEnter(); });
                    }
                }
                onTextChanged: {
                    if (dlg.fmtBusy || !ready)   // programmatische Ersetzungen nicht zurückmelden
                        return;                  // (applyExternal & Co. rufen syncNote/scanAudio selbst)
                    dlg.autoFormat();
                    dlg.syncNote();
                    dlg.scanAudio();
                }

                // Einfügestrich beim Drag & Drop: folgt der Maus und blinkt (auch wenn das Notizfenster nicht den Fokus hat)
                Rectangle {
                    id: dragCaret
                    visible: dlg.dropActive
                    property bool on: true
                    x: editor.cursorRectangle.x - 1; y: editor.cursorRectangle.y
                    width: 2; height: editor.cursorRectangle.height
                    color: dlg.textColor
                    opacity: on ? 1 : 0
                    z: 60
                    Timer {
                        interval: 500; repeat: true; running: dragCaret.visible
                        onRunningChanged: dragCaret.on = true
                        onTriggered: dragCaret.on = !dragCaret.on
                    }
                }

                // Diagnose (Strg+Alt+D): rot = Zeile des Textcursors laut Qt, grün = Zeile unter dem Mauszeiger laut Qt
                Rectangle {
                    visible: dlg.debugRects
                    x: editor.cursorRectangle.x; y: editor.cursorRectangle.y
                    width: editor.width - 20; height: editor.cursorRectangle.height
                    color: "#33FF0000"; border.color: "red"; z: 50
                }
                Rectangle {
                    visible: dlg.debugRects && overlay.hoverRect.height > 0
                    x: overlay.hoverRect.x; y: overlay.hoverRect.y
                    width: editor.width - 40; height: overlay.hoverRect.height
                    color: "#3300CC00"; border.color: "green"; z: 50
                }

                // Minimalplayer über den ♪-Zeilen
                Repeater {
                    model: audioModel
                    delegate: Item {
                        id: pitem
                        required property int index
                        required property int pos
                        required property string url
                        readonly property rect r: { editor.contentHeight; editor.width; return editor.positionToRectangle(pitem.pos); }
                        x: editor.leftPadding
                        y: r.y
                        width: editor.width - editor.leftPadding - editor.rightPadding
                        height: r.height      // exakt die Zeilenhöhe: der Player darf nicht in die nächste Zeile ragen
                        Loader {
                            anchors.fill: parent
                            source: "AudioPlayer.qml"
                            onLoaded: {
                                item.hub = dlg.controller;
                                item.paper = Qt.binding(function () { return dlg.paperColor; });
                                item.fontSize = Qt.binding(function () { return dlg.fontSize; });
                                item.ink = Qt.binding(function () { return dlg.textColor; });
                                item.source = pitem.url;
                                item.dragRequested.connect(function () {
                                    dlg.startDrag({ kind: "audio", url: pitem.url, text: "", start: pitem.pos, end: pitem.pos + 1 });
                                });
                            }
                            onStatusChanged: if (status === Loader.Error) dlg.audioMissing = true
                        }
                    }
                }
                onActiveFocusChanged: {
                    if (activeFocus)
                        ctx.visible = false;
                    else if (ready)
                        dlg.convertTables();
                }
            }
        }

        // Liedtext-Anzeige: eigener Text-Renderer (Glyph-Cache/Graustufen) statt TextArea –
        // der Editor zeichnet über QTextDocument/FreeType (LCD-Subpixel) und wirkt dadurch
        // unruhiger. Die Notiz ist während der Anzeige ohnehin schreibgeschützt und bleibt im
        // Modell leer; gescrollt wird per Teleprompter über die Zeilenposition (positionToRectangle).
        Flickable {
            id: lyricsScroll
            visible: dlg.lyricsActive
            anchors { left: parent.left; right: parent.right; top: tabStrip.bottom; bottom: parent.bottom
                      leftMargin: 4; rightMargin: 4; bottomMargin: 0 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            contentWidth: width
            contentHeight: lyricsText.implicitHeight
            bottomMargin: 34   // Platz am Textende über Ecke/Anfasser (wie beim Editor)
            QQC2.ScrollBar.vertical: QQC2.ScrollBar {
                opacity: (active || hovered || pressed) ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 250 } }
            }
            Text {
                id: lyricsText
                width: parent.width
                leftPadding: 6; rightPadding: 6; topPadding: 6
                textFormat: Text.RichText
                wrapMode: Text.WordWrap
                font.pixelSize: dlg.fontSize
                color: dlg.textColor
            }
            // Unsichtbarer Zwilling zu lyricsText, nur zum Ausmessen der Zeilenposition
            // (positionToRectangle gibt es auf TextEdit, nicht auf Text). Wird nie gezeichnet.
            TextEdit {
                id: lyricsMeasure
                visible: false
                width: lyricsText.width
                leftPadding: 6; rightPadding: 6; topPadding: 6
                textFormat: TextEdit.RichText
                font.pixelSize: dlg.fontSize
            }
        }

        // Hinweis (z. B. kein Bild in der Zwischenablage)
        Rectangle {
            visible: dlg.toast !== ""
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 30 }
            width: Math.min(parent.width - 16, toastText.implicitWidth + 16)
            height: toastText.implicitHeight + 8
            radius: 4
            color: "#CC333333"
            Text {
                id: toastText
                anchors.centerIn: parent
                width: parent.width - 12
                text: dlg.toast
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                color: "white"
                font.pixelSize: 12
            }
        }

        // Dateien auf die Notiz ziehen: Bilder einbetten, sonstige Dateien als Link
        DropArea {
            id: dropArea
            anchors.fill: parent
            // Beim Ziehen folgt die Einfügemarke (Cursor) der Maus, damit man sieht, wo das Element landet
            function followCaret(d) {
                var q = mapToItem(editor, d.x, d.y);
                editor.forceActiveFocus();
                editor.cursorPosition = editor.positionAt(q.x, q.y);
            }
            onEntered: drag => { dlg.dropActive = true; followCaret(drag); }
            onPositionChanged: drag => followCaret(drag)
            onExited: dlg.dropActive = false
            onDropped: drop => {
                dlg.dropActive = false;
                followCaret(drop);
                if (dlg.listNote && (drop.formats.indexOf("application/x-fsn") >= 0 || drop.hasUrls)) {
                    showToast(T.i18n("Listen-Notizen enthalten nur reinen Text."));
                    drop.accept(Qt.CopyAction);
                    return;
                }
                if (drop.formats.indexOf("application/x-fsn") >= 0) {
                    var pl = null;
                    try { pl = JSON.parse(drop.getDataAsString("application/x-fsn")); } catch (e) { pl = null; }
                    if (pl) {
                        var internal = dlg.dropElement(pl);
                        drop.accept(internal ? Qt.CopyAction : Qt.MoveAction);
                    }
                    return;
                }
                if (drop.hasUrls) {
                    dlg.dropFiles(drop.urls);
                } else if (drop.hasText && /^\s*[a-z][a-z0-9+.-]*:\/\/\S+\s*$/i.test(drop.text)) {
                    dlg.dropFiles([drop.text.trim()]);
                } else if (drop.hasText && drop.text.length > 0) {                  // Text (aus dieser oder einer anderen Notiz/einem anderen Programm) an der Einfügemarke einfügen
                    editor.insert(editor.cursorPosition, drop.text.replace(/\r\n?/g, "\n"));
                    drop.accept(Qt.CopyAction);
                }
            }
        }

        // Ein Überzug für den Textbereich: Rechtsklick = Menü; Klick auf Link oder ☐/☑ wird beim LOSLASSEN ausgeführt
        // (öffnet ein anderes Programm, würde sonst das Loslassen nie ankommen und die Maus "hängen" bleiben);
        // alles andere geht an den Editor weiter. Handcursor über Links.
        Item {
            id: dragProxy
            width: 1
            height: 1
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
            Drag.proposedAction: Qt.MoveAction
            Drag.onDragFinished: dropAction => {
                if (dropAction === Qt.MoveAction && dlg.dragSrc)
                    dlg.removeElement(dlg.dragSrc);
                dlg.dragSrc = null;
                dragProxy.Drag.supportedActions = Qt.CopyAction | Qt.MoveAction;      // nach einem Text-Drag zurücksetzen
                dragProxy.Drag.proposedAction = Qt.MoveAction;
            }
        }

        MouseArea {
            id: overlay
            anchors.fill: scroll
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            cursorShape: (hoverIsLink || overIcon) ? Qt.PointingHandCursor : (overBar ? Qt.ArrowCursor : Qt.IBeamCursor)
            property bool hoverIsLink: false
            property bool overIcon: false      // über Play/Pause eines Players
            property bool overBar: false       // über dem Rest eines Players
            property string overAudioUrl: ""   // Datei des Players unter der Maus (für den Pfad-Tooltip)
            QQC2.ToolTip.visible: (overBar || overIcon) && !pressed && overAudioUrl !== ""
            QQC2.ToolTip.delay: 500
            QQC2.ToolTip.text: decodeURIComponent(String(overAudioUrl).replace(/^file:\/\//, ""))
            property rect hoverRect: Qt.rect(0, 0, 0, 0)
            property var pending: null
            function hit(x, y) {
                if (dlg.listNote)
                    return null;                 // links normal markieren; rechts bleibt das Kontextmenü aktiv
                var p = mapToItem(editor, x, y);
                var l = dlg.linkUnder(p.x, p.y);
                if (l !== "" && l.indexOf("audio:") !== 0)
                    return { link: l, el: dlg.elementUnder(p.x, p.y) };
                if (l !== "")
                    return null;
                var im = dlg.elementUnder(p.x, p.y);
                if (im && im.kind === "img")
                    return { image: true, el: im };
                var pos = editor.positionAt(p.x, p.y);
                var ln = dlg.lineAt(pos);
                var c = editor.getText(ln.start, ln.start + 1);
                if ((c === "\u2610" || c === "\u2611") && pos - ln.start <= 1)
                    return { check: true, p: p };
                return null;
            }
            property real pressX: 0
            property real pressY: 0
            onPositionChanged: mouse => {
                if (pending && pending.sel && pressed && (Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY)) > 8) {
                    pending = null;
                    dlg.startTextDrag();
                    return;
                }
                if (pending && pending.el && pressed && (Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY)) > 8) {
                    var el = pending.el;
                    pending = null;
                    dlg.startDrag(el);
                    return;
                }
                hoverIsLink = hit(mouse.x, mouse.y) !== null && !pressed;
                var pe = mapToItem(editor, mouse.x, mouse.y), ic = false, br = false, au = "";
                for (var a = 0; a < dlg.audioItems.length; ++a) {
                    var ar = editor.positionToRectangle(dlg.audioItems[a].pos);
                    if (pe.y >= ar.y && pe.y <= ar.y + ar.height && pe.x >= editor.leftPadding) {
                        br = true;
                        au = dlg.audioItems[a].url;
                        ic = pe.x <= editor.leftPadding + ar.height;
                    }
                }
                overIcon = ic;
                overBar = br && !ic;
                overAudioUrl = au;
                if (dlg.debugRects) {
                    var q = mapToItem(editor, mouse.x, mouse.y);
                    hoverRect = editor.positionToRectangle(editor.positionAt(q.x, q.y));
                }
            }
            onExited: { hoverIsLink = false; overIcon = false; overBar = false; overAudioUrl = ""; }
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    var q = mapToItem(bg, mouse.x, mouse.y);
                    dlg.openMenu(q.x, q.y);
                    return;
                }
                if (mouse.button === Qt.LeftButton && editor.selectionStart !== editor.selectionEnd) {
                    var ps = mapToItem(editor, mouse.x, mouse.y);
                    var sp = editor.positionAt(ps.x, ps.y);
                    var sr = editor.positionToRectangle(sp), sn = editor.positionToRectangle(sp + 1);
                    var onText = ps.y >= sr.y && ps.y <= sr.y + sr.height && (sn.y !== sr.y || ps.x <= sn.x + 2);
                    if (onText && sp >= editor.selectionStart && sp < editor.selectionEnd) {
                        pending = { sel: true, p: ps };               // Klick in die Markierung: ziehen = kopieren, einfacher Klick = Markierung aufheben
                        pressX = mouse.x;
                        pressY = mouse.y;
                        return;
                    }
                }
                var h = hit(mouse.x, mouse.y);
                if (!h) { mouse.accepted = false; return; }
                pending = h;
                pressX = mouse.x;
                pressY = mouse.y;
            }
            onReleased: mouse => {
                var h = pending;
                pending = null;
                if (!h || mouse.button !== Qt.LeftButton)
                    return;
                if (h.sel) {                                          // kein Ziehen: normaler Klick -> Markierung aufheben, Cursor setzen
                    editor.forceActiveFocus();
                    editor.cursorPosition = editor.positionAt(h.p.x, h.p.y);
                    return;
                }
                if (h.image) {                                        // Klick auf ein Bild: im Standardprogramm öffnen
                    var iurl = dlg.imgDirUrl + encodeURIComponent(h.el.url);
                    Qt.callLater(function () { Qt.openUrlExternally(iurl); });
                } else if (h.link) {
                    var url = h.link;
                    Qt.callLater(function () { Qt.openUrlExternally(url); });
                } else {
                    dlg.toggleCheckAt(h.p.x, h.p.y);
                }
            }
            onCanceled: pending = null
        }

        // ---- Größe ändern ----
        MouseArea {
            id: grip
            width: 18
            height: 18
            anchors { right: parent.right; bottom: parent.bottom }
            property real px: 0
            property real py: 0
            cursorShape: Qt.SizeFDiagCursor
            onPressed: mouse => {
                px = mouse.x;
                py = mouse.y;
                ctx.visible = false;
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return;
                dlg.noteW = Math.max(dlg.minW, Math.min(900, dlg.noteW + mouse.x - px));
                dlg.noteH = Math.max(dlg.minH, Math.min(900, dlg.noteH + mouse.y - py));
            }
            onReleased: dlg.commitGeometry()

            Canvas {
                anchors.fill: parent
                onPaint: {
                    var c = getContext("2d");
                    c.clearRect(0, 0, width, height);
                    c.strokeStyle = Qt.darker(dlg.paperColor, 1.6);
                    c.lineWidth = 1.2;
                    for (var i = 5; i <= 13; i += 4) {
                        c.beginPath();
                        c.moveTo(width - 2, height - i);
                        c.lineTo(width - i, height - 2);
                        c.stroke();
                    }
                }
            }
        }

        // ---- Dateiname für neuen/umbenannten Tab (ebenfalls kein separates Popup-Fenster) ----
        MouseArea {
            anchors.fill: parent
            visible: dlg.tabInputVisible
            z: 110
            acceptedButtons: Qt.AllButtons
            onPressed: dlg.tabInputVisible = false
        }
        Rectangle {
            visible: dlg.tabInputVisible
            z: 111
            anchors.centerIn: parent
            width: Math.min(380, Math.max(180, bg.width - 24))
            height: 118
            radius: 5
            color: dlg.pa(dlg.paperColor)
            border.width: 1
            border.color: Qt.darker(dlg.paperColor, 1.5)

            Column {
                anchors { fill: parent; margins: 12 }
                spacing: 8
                Text {
                    width: parent.width
                    text: dlg.tabInputMode === "new" ? T.i18n("New tab") : T.i18n("Rename tab")
                    color: dlg.textColor
                    font.pixelSize: 14
                    font.bold: true
                }
                QQC2.TextField {
                    id: tabInputField
                    objectName: "tabInputField"
                    width: parent.width
                    text: dlg.tabInputValue
                    placeholderText: T.i18n("Filename with .txt, .md or .lst")
                    selectByMouse: true
                    onAccepted: dlg.acceptTabInput()
                }
                Row {
                    anchors.right: parent.right
                    spacing: 6
                    QQC2.Button { text: "OK"; onClicked: dlg.acceptTabInput() }
                    QQC2.Button { text: T.i18n("Cancel"); onClicked: dlg.tabInputVisible = false }
                }
            }
        }

        // ---- Kontextmenü (eigenes Overlay, funktioniert unter Wayland ohne Popup-Fenster) ----
        MouseArea {
            // Klick daneben schließt das Menü
            anchors.fill: parent
            visible: ctx.visible
            z: 90
            acceptedButtons: Qt.AllButtons
            onPressed: ctx.visible = false
        }

        Rectangle {
            id: ctx
            objectName: "noteContextMenu"
            visible: false
            z: 100
            width: appMenu ? 380 : 200
            property real contentH: 0
            height: contentH + 8
            radius: 4
            color: "#FAFAFA"
            border.color: "#B0B0B0"
            property var actions: []
            property bool appMenu: false

            onVisibleChanged: {
                if (!visible && dlg.savedH > 0) {
                    dlg.noteH = dlg.savedH;
                    dlg.savedH = -1;
                }
                if (!visible && dlg.savedW > 0) {
                    dlg.noteW = dlg.savedW;
                    dlg.savedW = -1;
                }
            }

            function buildActions() {
                var a = [];
                if (appMenu) {
                    a.push({ text: dlg.controller.appUpdateText || T.i18n("Check for updates …"),
                             run: function () { dlg.controller.appUpdate(); } });
                    a.push({ sep: true });
                    a.push({ text: T.i18n("Reset note positions"), run: function () { dlg.controller.resetPositions(); } });
                    a.push({ text: T.i18n("Settings"), run: function () { dlg.controller.openSettings(); } });
                    a.push({ sep: true });
                    a.push({ text: T.i18n("Quit"), danger: true, run: function () { dlg.controller.appQuit(); } });
                    var ah = 0;
                    for (var ai = 0; ai < a.length; ++ai)
                        ah += a[ai].sep ? 7 : 24;
                    contentH = ah;
                    actions = a;
                    return;
                }
                var ta = editor;
                a.push({ text: T.i18n("New note"), run: function () { dlg.controller.addNote(dlg.noteIndex); } });
                if (dlg.listNote) {
                    a.push({ text: T.i18n("New tab"), enabled: dlg.controller.listSyncOn,
                             run: function () { dlg.showTabInput("new", "", "", dlg.menuFolderKey); } });
                    a.push({ text: T.i18n("Rename tab"), enabled: dlg.controller.listSyncOn && dlg.tabById(dlg.menuFileId) !== null,
                             run: function () { dlg.showTabInput("rename", dlg.menuFileId, dlg.menuFilePath, dlg.menuFolderKey); } });
                }
                if (dlg.controller.gnomeMenu)
                    a.push({ text: T.i18n("Options"), keepOpen: true,
                             run: function () { dlg.controller.appUpdateRefresh(); dlg.openMenu(ctx.x, ctx.y, true); } });
                a.push({ sep: true });
                a.push({ edit: true });
                a.push({ sep: true });
                if (!dlg.listNote) {
                    a.push({ fmt: true });
                    a.push({ sep: true });
                }
                a.push({ size: true });
                a.push({ colors: true });
                a.push({ sep: true });
                if (dlg.controller.syncOn && !dlg.listNote) {
                    a.push({ text: (dlg.syncFlag ? "\u2713 " : "\u2003 ") + T.i18n("Sync note"), keepOpen: true,
                             run: function () { dlg.controller.updateNote(dlg.noteIndex, { sync: !dlg.syncFlag }); ctx.buildActions(); } });
                    if (dlg.controller.notesAppOn && dlg.syncFlag)
                        a.push({ text: (dlg.notesFlag ? "\u2713 " : "\u2003 ") + T.i18n("Sync with Notes app"), keepOpen: true,
                                 run: function () { dlg.controller.updateNote(dlg.noteIndex, { notesFlag: !dlg.notesFlag }); ctx.buildActions(); } });
                    a.push({ text: dlg.controller.syncBusy ? T.i18n("Syncing …") : T.i18n("Sync now"), enabled: dlg.syncFlag && !dlg.controller.syncBusy,
                             run: function () { dlg.controller.syncNow(true); } });
                }
                if (dlg.listNote && dlg.controller.listSyncOn && String(dlg.listFolderKey).indexOf("local|") !== 0)
                    a.push({ text: dlg.controller.listSyncBusy ? T.i18n("Syncing …") : T.i18n("Sync now"), enabled: !dlg.controller.listSyncBusy,
                             run: function () { dlg.controller.listSyncNow(true); } });
                if (dlg.listNote && dlg.controller.localListSyncOn && String(dlg.listFolderKey).indexOf("local|") === 0)
                    a.push({ text: (dlg.controller.localScanBusy || dlg.controller.localBusy) ? T.i18n("Syncing …") : T.i18n("Sync now"),
                             enabled: !dlg.controller.localScanBusy && !dlg.controller.localBusy,
                             run: function () { dlg.controller.localSyncNow(true); } });
                if ((dlg.controller.syncOn && !dlg.listNote) || (dlg.listNote && dlg.controller.listSyncOn))
                    a.push({ sep: true });
                a.push({ text: dlg.listNote ? T.i18n("Clear tab") : T.i18n("Clear note"),
                         enabled: dlg.listNote ? dlg.tabById(dlg.menuFileId) !== null : ta.length > 0,
                         run: function () {
                             if (dlg.listNote)
                                 dlg.controller.clearListFile(dlg.menuFolderKey, dlg.menuFileId);
                             else {
                                 ta.remove(0, ta.length);
                                 ta.forceActiveFocus();
                             }
                         } });
                a.push({
                    text: dlg.confirmDelete ? T.i18n("Click again to delete")
                        : (dlg.listNote ? T.i18n("Close tab") : T.i18n("Delete note")),
                    danger: true,
                    enabled: !dlg.listNote || dlg.tabById(dlg.menuFileId) !== null,
                    tip: dlg.listNote ? (String(dlg.listFolderKey).indexOf("local|") === 0
                                         ? T.i18n("Closing this tab also deletes the file “%1” in the local folder.", dlg.menuFilePath)
                                         : T.i18n("Closing this tab also deletes the file “%1” on Nextcloud.", dlg.menuFilePath))
                        : (dlg.syncFlag && dlg.controller.syncOn ? T.i18n("This note is synced: deleting it removes it on ALL devices and in the Notes app.") : ""),
                    keepOpen: !dlg.confirmDelete,
                    run: function () {
                        if (dlg.confirmDelete) {
                            if (dlg.listNote) {
                                dlg.controller.removeListFile(dlg.menuFolderKey, dlg.menuFileId);
                                dlg.confirmDelete = false;
                            } else {
                                dlg.controller.removeNote(dlg.noteIndex);
                            }
                        } else {
                            dlg.confirmDelete = true;
                            ctx.buildActions();
                        }
                    }
                });
                var h = 0;
                for (var k = 0; k < a.length; ++k)
                    h += a[k].sep ? 7 : ((a[k].colors || a[k].fmt || a[k].size || a[k].edit) ? 28 : 24);
                contentH = h;
                actions = a;
            }

            ListView {
                id: list
                anchors { fill: parent; margins: 4 }
                clip: true
                model: ctx.actions
                interactive: false

                delegate: Item {
                    required property var modelData
                    width: list.width
                    height: modelData.sep ? 7 : ((modelData.colors || modelData.fmt || modelData.size || modelData.edit) ? 28 : 24)

                    // Trennlinie
                    Rectangle {
                        visible: !!modelData.sep
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                        height: 1
                        color: "#D0D0D0"
                    }

                    // Menüeintrag
                    Rectangle {
                        visible: !modelData.sep && !modelData.colors && !modelData.fmt && !modelData.size && !modelData.edit
                        anchors.fill: parent
                        radius: 3
                        color: itemArea.containsMouse && itemArea.enabled ? "#DCEBFA" : "transparent"
                        Text {
                            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                            width: parent.width - 16
                            elide: Text.ElideRight
                            text: modelData.text || ""
                            font.pixelSize: 13
                            color: modelData.danger ? "#B00020" : (modelData.enabled === false ? "#9A9A9A" : dlg.textColor)
                        }
                        MouseArea {
                            id: itemArea
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: modelData.enabled !== false
                            QQC2.ToolTip {
                                id: delTip
                                visible: itemArea.containsMouse && !!modelData.tip
                                delay: 300
                                contentItem: Text {
                                    width: 250
                                    text: modelData.tip || ""
                                    wrapMode: Text.WordWrap
                                    font: delTip.font                                   // Standardschrift der Tooltips (wie alle anderen)
                                    color: palette.toolTipText                          // Theme-Farbe: auch im Dunkelmodus gut lesbar
                                }
                            }
                            onClicked: {
                                var keep = !!modelData.keepOpen;
                                modelData.run();
                                if (!keep)
                                    ctx.visible = false;
                            }
                        }
                    }

                    // Schriftgröße: [−]  Schrift 15  [+]  (Menü bleibt offen)
                    Row {
                        visible: !!modelData.size
                        anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Repeater {
                            model: [-1, 0, 1]
                            delegate: Item {
                                required property int modelData
                                width: modelData === 0 ? list.width - 12 - 2 * 34 - 8 : 34
                                height: 22
                                Rectangle {
                                    visible: parent.modelData !== 0
                                    anchors.fill: parent
                                    radius: 3
                                    color: szArea.containsMouse ? "#DCEBFA" : "#EFEFEF"
                                    border.width: 1
                                    border.color: "#C8C8C8"
                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.parent.modelData < 0 ? "−" : "+"
                                        font.pixelSize: 15
                                        font.bold: true
                                        color: dlg.textColor
                                    }
                                    MouseArea {
                                        id: szArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        QQC2.ToolTip.visible: containsMouse
                                        QQC2.ToolTip.delay: 400
                                        QQC2.ToolTip.text: parent.parent.modelData < 0 ? T.i18n("Smaller font") : T.i18n("Larger font")
                                        onClicked: {
                                            var d = parent.parent.modelData;
                                            dlg.controller.updateNote(dlg.noteIndex, { fontSize: Math.max(8, Math.min(48, dlg.fontSize + d)) });
                                        }
                                    }
                                }
                                Text {
                                    visible: parent.modelData === 0
                                    anchors.centerIn: parent
                                    text: T.i18n("Font") + " " + dlg.fontSize
                                    font.pixelSize: 13
                                    color: dlg.textColor
                                }
                            }
                        }
                    }

                    // Bearbeiten: Rückgängig, Ausschneiden, Kopieren, Einfügen, Alles auswählen (eine Zeile)
                    Row {
                        visible: !!modelData.edit
                        anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Repeater {
                            model: ["undo", "cut", "copy", "paste", "all"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool on: modelData === "undo" ? editor.canUndo : (modelData === "cut" || modelData === "copy") ? editor.selectedText.length > 0 : true
                                width: Math.floor((list.width - 12 - 16) / 5)
                                height: 22
                                radius: 3
                                color: edArea.containsMouse && on ? "#DCEBFA" : "#EFEFEF"
                                border.width: 1
                                border.color: "#C8C8C8"
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData === "undo" ? "\u21B6" : modelData === "cut" ? "\u2702" : modelData === "copy" ? "\u29C9" : modelData === "paste" ? "\u2398" : "\u25A6"
                                    font.pixelSize: 14
                                    color: parent.on ? dlg.textColor : "#B0B0B0"
                                }
                                MouseArea {
                                    id: edArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    enabled: parent.on
                                    QQC2.ToolTip.visible: containsMouse
                                    QQC2.ToolTip.delay: 400
                                    QQC2.ToolTip.text: modelData === "undo" ? T.i18n("Undo") : modelData === "cut" ? T.i18n("Cut") : modelData === "copy" ? T.i18n("Copy") : modelData === "paste" ? T.i18n("Paste") : T.i18n("Select all")
                                    onClicked: {
                                        ctx.visible = false;
                                        if (modelData === "undo") editor.undo();
                                        else if (modelData === "cut") editor.cut();
                                        else if (modelData === "copy") editor.copy();
                                        else if (modelData === "paste") dlg.pasteSmart(true);
                                        else editor.selectAll();
                                    }
                                }
                            }
                        }
                    }

                    // Formatierung: Fett, Kursiv, Überschrift, Liste, Checkbox, Durchgestrichen
                    Row {
                        visible: !!modelData.fmt
                        anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Repeater {
                            model: [
                                { label: "B", tip: "bold" },
                                { label: "I", tip: "italic" },
                                { label: "H", tip: "head" },
                                { label: "•", tip: "ul" },
                                { label: "1.", tip: "ol" },
                                { label: "☐", tip: "chk" },
                                { label: "S", tip: "strike" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                width: 23
                                height: 22
                                radius: 3
                                color: fmtArea.containsMouse ? "#DCEBFA" : "#EFEFEF"
                                border.width: 1
                                border.color: "#C8C8C8"
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    font.pixelSize: 13
                                    font.bold: modelData.tip === "bold"
                                    font.italic: modelData.tip === "italic"
                                    font.strikeout: modelData.tip === "strike"
                                    color: dlg.textColor
                                }
                                MouseArea {
                                    id: fmtArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    QQC2.ToolTip.visible: containsMouse
                                    QQC2.ToolTip.delay: 400
                                    QQC2.ToolTip.text: modelData.tip === "bold" ? T.i18n("Bold") : modelData.tip === "italic" ? T.i18n("Italic")
                                        : modelData.tip === "head" ? T.i18n("Heading") : modelData.tip === "ul" ? T.i18n("Bulleted list") : modelData.tip === "ol" ? T.i18n("Numbered list")
                                        : modelData.tip === "chk" ? T.i18n("Checkbox") : T.i18n("Strikethrough")
                                    onClicked: {
                                        ctx.visible = false;
                                        if (modelData.tip === "bold") dlg.fmtWrap("**");
                                        else if (modelData.tip === "italic") dlg.fmtWrap("*");
                                        else if (modelData.tip === "head") dlg.fmtLine("h");
                                        else if (modelData.tip === "ul") dlg.fmtLine("ul");
                                        else if (modelData.tip === "ol") dlg.fmtLine("ol");
                                        else if (modelData.tip === "chk") dlg.fmtLine("chk");
                                        else dlg.fmtWrap("~~");
                                    }
                                }
                            }
                        }
                    }

                    // Farbfelder
                    Row {
                        visible: !!modelData.colors
                        anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Repeater {
                            model: dlg.controller.noteColors
                            delegate: Rectangle {
                                required property string modelData
                                width: 18
                                height: 18
                                radius: 9
                                color: modelData
                                border.width: Qt.colorEqual(modelData, dlg.noteColor) ? 2 : 1
                                border.color: Qt.colorEqual(modelData, dlg.noteColor) ? "#333333" : "#888888"
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: {
                                        dlg.controller.updateNote(dlg.noteIndex, { noteColor: modelData });
                                        ctx.visible = false;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- Farbwähler (siehe colorSelection) ----
        ColorPicker {
            id: colorPop
            visible: false
            z: 95
            onApplied: hex => dlg.applyColor(hex)
            onDismissed: dlg.closeColorPicker()
        }
    }
    }
}
