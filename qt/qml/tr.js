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
function i18np(singular, plural, n) {
    var e = cat[singular];
    var plur = (lang === "fr") ? (n > 1) : (n !== 1);
    var s = (e && e.length === 2) ? e[plur ? 1 : 0] : (plur ? plural : singular);
    return sub(s, Array.prototype.slice.call(arguments, 2));
}
