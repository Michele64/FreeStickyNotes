.pragma library
// Übersetzungen: wird beim Start einmalig mit dem Katalog (JSON) gefüllt (siehe Init.qml)
var cat = {};
var lang = "en";
function init(json) {
    try {
        cat = JSON.parse(json);
        lang = cat["__lang"] || "en";
    } catch (e) {
        cat = {};
    }
}
function sub(s, args) {
    return String(s).replace(/%(\d+)/g, function (m, n) {
        var a = args[parseInt(n, 10) - 1];
        return a === undefined ? m : a;
    });
}
function i18n(id) {
    var s = cat[id];
    return sub(typeof s === "string" ? s : id, Array.prototype.slice.call(arguments, 1));
}
// Index der Pluralform (wie Plural-Forms im .po)
function pluralIndex(n) {
    var l = lang.split("_")[0];
    if (l === "ja" || l === "zh")
        return 0;
    if (l === "fr" || l === "pt")
        return n > 1 ? 1 : 0;
    if (l === "pl")
        return n === 1 ? 0 : ((n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20)) ? 1 : 2);
    return n !== 1 ? 1 : 0;
}
function i18np(singular, plural, n) {
    var e = cat[singular];
    var s;
    if (e && typeof e !== "string" && e.length > 0)
        s = e[Math.min(pluralIndex(n), e.length - 1)];
    else
        s = n !== 1 ? plural : singular;
    return sub(s, Array.prototype.slice.call(arguments, 2));
}
