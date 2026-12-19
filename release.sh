#!/usr/bin/env bash
# release.sh - Commit, Push und GitHub-Release für Free Sticky Notes
#
# Liest die Versionen nur aus (Plasmoid: plasmoid/metadata.json, Qt-App: qt/app.py) und ändert selbst keine Dateien.
# Die Versionsnummern also vorher im Projekt hochzählen (README.md / freenotes.md bzw. qt/README.md / qt/freenotes-qt.md inklusive).
# Plasmoid und Qt-App tragen immer dieselbe Versionsnummer (wird geprüft).
#
# Aufruf:  ./release.sh                  Plasmoid und Qt-App (nur was noch kein Release/Tag hat)
#          ./release.sh plasmoid         nur das Plasmoid     (Tag v<Version>)
#          ./release.sh qt               nur die Qt-App       (Tag qt-v<Version>)
#          ./release.sh --dry-run        nur prüfen und bauen, nichts committen/pushen/veröffentlichen
#          ./release.sh -m "Nachricht"   eigene Commit-Nachricht
# Voraussetzungen: git, gh (GitHub CLI, angemeldet: gh auth login), zip, python3; Remote "origin" auf GitHub gesetzt
set -euo pipefail
cd "$(dirname "$0")"

WHAT=all; DRY=0; MSG=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        plasmoid|qt|all) WHAT="$1" ;;
        --dry-run) DRY=1 ;;
        -m) shift; MSG="${1:-}" ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        *) echo "Unbekannte Option: $1" >&2; exit 1 ;;
    esac
    shift
done

PV=$(python3 -c "import json;print(json.load(open('plasmoid/metadata.json'))['KPlugin']['Version'])")
QV=$(sed -n 's/^APP_VERSION *= *"\(.*\)"/\1/p' qt/app.py | head -1)
[[ -n "$PV" && -n "$QV" ]] || { echo "Versionen nicht lesbar." >&2; exit 1; }
[[ "$PV" == "$QV" ]] || { echo "Plasmoid ($PV) und Qt-App ($QV) müssen dieselbe Versionsnummer haben." >&2; exit 1; }
DIST="$(pwd)/dist"
TOTAL=7; N=0
step() { N=$((N+1)); echo; echo "[$N/$TOTAL] $1"; }

step "Voraussetzungen prüfen (Plasmoid $PV, Qt-App $QV)"
for c in git zip python3; do command -v "$c" >/dev/null || { echo "$c fehlt." >&2; exit 1; }; done
if [[ $DRY -eq 0 ]]; then
    command -v gh >/dev/null || { echo "gh (GitHub CLI) fehlt: https://cli.github.com" >&2; exit 1; }
    gh auth status >/dev/null 2>&1 || { echo "Nicht bei GitHub angemeldet: gh auth login" >&2; exit 1; }
    git remote get-url origin >/dev/null 2>&1 || { echo "Kein Remote 'origin'. Einmalig: gh repo create FreeStickyNotes --public --source . --remote origin" >&2; exit 1; }
fi

step "Konsistenz prüfen (Versionsangaben, generierter Qt-QML-Code)"
for f in README.md freenotes.md; do grep -q "^\*\*Version:\*\* $PV\$" "$f" || { echo "$f: Zeile '**Version:** $PV' fehlt." >&2; exit 1; }; done
for f in qt/README.md qt/freenotes-qt.md; do grep -q "^\*\*Version:\*\* $QV\$" "$f" || { echo "$f: Zeile '**Version:** $QV' fehlt." >&2; exit 1; }; done
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/r" && cp -r plasmoid qt tools icons translate "$TMP/r/" && python3 "$TMP/r/tools/make_qt.py" >/dev/null
diff -rq qt/qml "$TMP/r/qt/qml" >/dev/null || { echo "qt/qml ist nicht aktuell. Erst: python3 tools/make_qt.py" >&2; exit 1; }
echo "OK"

step "Pakete bauen nach dist/"
rm -rf "$DIST"; mkdir -p "$DIST"
if [[ "$WHAT" != "qt" ]]; then
    ( cd plasmoid && zip -qr "$DIST/FreeStickyNotes-$PV.plasmoid" . -x '*__pycache__*' )
    # Gesamtprojekt-ZIP: das komplette Projekt wie die manuellen Archive (plasmoid, qt, tools,
    # translate, icons plus alle Root-Dateien) - ohne .git, dist, __pycache__ und Build-Artefakte.
    mkdir -p "$TMP/p/FreeStickyNotes" && cp -r plasmoid qt icons translate tools install.sh update.sh release.sh README.md freenotes.md LICENSE .gitattributes .gitignore "$TMP/p/FreeStickyNotes/" 2>/dev/null
    find "$TMP/p" \( -name __pycache__ -o -name venv -o -name .venv \) -prune -exec rm -rf {} +
    ( cd "$TMP/p" && zip -qr "$DIST/FreeStickyNotes-$PV.zip" FreeStickyNotes -x '*__pycache__*' '*.pyc' )
fi
if [[ "$WHAT" != "plasmoid" ]]; then
    mkdir -p "$TMP/q/FreeStickyNotes-Qt" && cp -r qt icons translate LICENSE update.sh "$TMP/q/FreeStickyNotes-Qt/"
    rm -rf "$TMP/q/FreeStickyNotes-Qt/translate/build_translations.py" "$TMP/q/FreeStickyNotes-Qt/translate/extra_langs.py" "$TMP/q/FreeStickyNotes-Qt/translate/__pycache__"
    find "$TMP/q" \( -name venv -o -name __pycache__ \) -prune -exec rm -rf {} +
    ( cd "$TMP/q" && zip -qr "$DIST/FreeStickyNotes-Qt-$QV.zip" FreeStickyNotes-Qt )
fi
ls -1sh "$DIST"

# Release-Text: der Changelog-Eintrag der Version
notes() { python3 - "$1" "$2" <<'PY'
import re, sys
doc, ver = sys.argv[1], sys.argv[2]
for line in open(doc, encoding="utf-8"):
    if line.startswith("- **%s**" % ver):
        print(re.sub(r"^- \*\*[^*]+\*\* – ", "", line).strip()); break
else:
    print("Version %s" % ver)
PY
}

if [[ $DRY -eq 1 ]]; then
    echo; echo "Trockenlauf beendet: nichts committet, gepusht oder veröffentlicht."
    exit 0
fi

# Archiv-Kopie ins Projektverzeichnis (Elternordner des Repos): das Gesamt-ZIP landet dort
# neben den älteren Archiv-ZIPs (<projekt>/<projekt>-<version>.zip), nicht nur in dist/.
if [[ "$WHAT" != "qt" && -f "$DIST/FreeStickyNotes-$PV.zip" ]]; then
    cp -f "$DIST/FreeStickyNotes-$PV.zip" "../FreeStickyNotes-$PV.zip" && echo "Archiv abgelegt: ../FreeStickyNotes-$PV.zip"
fi

step "Commit"
git add -A
if git diff --cached --quiet; then echo "Keine Änderungen zu committen."; else
    git commit -q -m "${MSG:-Release: Plasmoid $PV, Qt-App $QV}"; echo "Commit erstellt."; fi

step "Push"
git push -u origin HEAD

release() {   # Tag, Titel, Notizen, Dateien...
    local tag="$1" title="$2" notes="$3"; shift 3
    if gh release view "$tag" >/dev/null 2>&1; then echo "Release $tag existiert bereits - übersprungen."; return; fi
    gh release create "$tag" "$@" --title "$title" --notes "$notes" --target "$(git rev-parse HEAD)"
}

step "GitHub-Releases"
if [[ "$WHAT" != "qt" ]]; then
    release "v$PV" "Free Sticky Notes $PV (Plasma)" "$(notes freenotes.md "$PV")" "$DIST/FreeStickyNotes-$PV.plasmoid" "$DIST/FreeStickyNotes-$PV.zip"
fi
if [[ "$WHAT" != "plasmoid" ]]; then
    release "qt-v$QV" "Free Sticky Notes Qt $QV" "$(notes qt/freenotes-qt.md "$QV")" "$DIST/FreeStickyNotes-Qt-$QV.zip"
fi

step "Fertig"
gh release list --limit 4
