import QtQml
import "tr.js" as T

// Füllt den Übersetzungskatalog, bevor die übrigen Dateien geladen werden
QtObject {
    Component.onCompleted: T.init(catalogJson)
}
