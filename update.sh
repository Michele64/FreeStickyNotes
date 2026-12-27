#!/usr/bin/env bash
# update.sh - lokale Installation von Free Sticky Notes aktualisieren (Linux, macOS)
#
# Holt den neuesten Stand aus dem Git-Repository (git pull) und installiert Plasmoid und/oder Qt-App neu,
# aber nur, was auf diesem Rechner schon installiert ist und dessen Version sich geändert hat.
# Windows: install_win.bat im Ordner qt\ erneut ausführen.
#
# Aufruf:  ./update.sh                 alles Installierte aktualisieren
#          ./update.sh plasmoid|qt     nur eines von beiden
#          ./update.sh --check         nur Versionen anzeigen (installiert / Repository), nichts ändern
#          ./update.sh --force         auch bei gleicher Version neu installieren
#          ./update.sh --no-pull       ohne git pull (z. B. entpacktes ZIP statt Git-Checkout)
#          ./update.sh --no-restart    Plasma-Shell nach der Plasmoid-Installation nicht neu starten
#          ./update.sh --download [plasmoid|qt|all]
#                                      statt git: neuestes GitHub-Release laden (nach /tmp), entpacken und dessen install.sh ausführen
#                                      (so aktualisieren sich die Apps selbst: Einstellungen -> Über -> Update)
#          ./update.sh --latest plasmoid|qt     nur die neueste veröffentlichte Version ausgeben
set -euo pipefail
cd "$(dirname "$0")"

WHAT=all; CHECK=0; FORCE=0; PULL=1; RESTART=1; DOWNLOAD=0; LATEST=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        plasmoid|qt|all) WHAT="$1" ;;
        --check) CHECK=1 ;;
        --force) FORCE=1 ;;
        --no-pull) PULL=0 ;;
        --no-restart) RESTART=0 ;;
        --download) DOWNLOAD=1 ;;
        --latest) shift; LATEST="${1:-}"; [[ "$LATEST" == "plasmoid" || "$LATEST" == "qt" ]] || { echo "--latest braucht plasmoid oder qt" >&2; exit 1; } ;;
        -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
        *) echo "Unbekannte Option: $1" >&2; exit 1 ;;
    esac
    shift
done

ID="org.chesi.freenotes"
PLASMOID_DIR="$HOME/.local/share/plasma/plasmoids/$ID"
QT_APP="$HOME/.local/share/freenotes-qt-app"

repo_plasmoid() { python3 -c "import json;print(json.load(open('plasmoid/metadata.json'))['KPlugin']['Version'])"; }
repo_qt()       { sed -n 's/^APP_VERSION *= *"\(.*\)"/\1/p' qt/app.py | head -1; }
inst_plasmoid() {
    [[ -f "$PLASMOID_DIR/metadata.json" ]] || return 0
    python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['KPlugin']['Version'])" "$PLASMOID_DIR/metadata.json" 2>/dev/null || true
}
inst_qt() {
    local f
    # Puppy Linux installiert systemweit nach /usr/local/apps (install.sh entscheidet danach)
    for f in "$QT_APP/app.py" /usr/local/apps/freenotes-qt/app.py; do
        if [[ -f "$f" ]]; then sed -n 's/^APP_VERSION *= *"\(.*\)"/\1/p' "$f" | head -1; return 0; fi
    done
}

REPO="Michele64/FreeStickyNotes"

# neuesten veröffentlichtes Release einer Komponente: gibt "Version URL-des-ZIPs" aus.
# Atom-Feed UND GitHub-API werden beide abgefragt und das Maximum genommen: Der Feed allein
# hinkt bei frischen Releases hinterher und meldete dann faelschlich "bereits die neueste Version".
remote_info() {
    python3 - "$1" "${FSN_RELEASE_API:-https://api.github.com/repos/$REPO/releases?per_page=30}" <<'PY'
import json, re, sys, urllib.request
comp, api = sys.argv[1], sys.argv[2]        # api: Test-Hook FSN_RELEASE_API
feed_best = None                               # bestes Release aus dem Atom-Feed (kann veraltet sein)
import os
feed_url = os.environ.get("FSN_RELEASE_FEED", "")   # Test-Hook: Feed-URL überschreiben (z. B. file:// für Mocks)
if not feed_url and "FSN_RELEASE_API" not in os.environ and "api.github.com/repos/" in api:
    feed_url = "https://github.com/%s/releases.atom" % api.split("api.github.com/repos/")[1].split("/releases")[0]
if feed_url:
    # Zuerst der Atom-Feed der Release-Seite: zählt nicht gegen das Anfragelimit der GitHub-API (60 pro Stunde ohne Anmeldung)
    try:
        base = feed_url.rsplit("/releases.atom", 1)[0]
        feed = urllib.request.urlopen(urllib.request.Request(feed_url, headers={"User-Agent": "freenotes-update"}), timeout=20).read().decode("utf-8", "replace")
        pat = r"/releases/tag/(qt-v(\d+\.\d+\.\d+))\"" if comp == "qt" else r"/releases/tag/(v(\d+\.\d+\.\d+))\""
        found = [(tuple(int(x) for x in m.group(2).split(".")), m.group(2), m.group(1)) for m in re.finditer(pat, feed)]
        if not found and comp == "qt":
            # qt-v-Releases fehlen im Feed teils: v-Versionen per HEAD auf die Qt-Datei prüfen (gleiche Versionsnummer wie das Plasmoid)
            for m in sorted(set(re.findall(r"/releases/tag/v(\d+\.\d+\.\d+)", feed)), key=lambda x: tuple(int(i) for i in x.split(".")), reverse=True)[:6]:
                u = "%s/releases/download/qt-v%s/FreeStickyNotes-Qt-%s.zip" % (base, m, m)
                try:
                    urllib.request.urlopen(urllib.request.Request(u, method="HEAD", headers={"User-Agent": "freenotes-update"}), timeout=20)
                    found = [(tuple(int(i) for i in m.split(".")), m, "qt-v" + m)]
                    break
                except Exception:
                    continue
        if found:
            # Nur vormerken, nicht sofort ausgeben: Der Feed hinkt bei frischen Releases
            # hinterher – die API wird immer mit abgefragt und das Maximum genommen.
            v, ver, tag = max(found)
            name = ("FreeStickyNotes-Qt-%s.zip" if comp == "qt" else "FreeStickyNotes-%s.zip") % ver
            feed_best = (v, ver, "%s/releases/download/%s/%s" % (base, tag, name))
    except SystemExit:
        raise
    except Exception:
        pass
req = urllib.request.Request(api,
                             headers={"User-Agent": "freenotes-update", "Accept": "application/vnd.github+json"})
try:
    rels = json.load(urllib.request.urlopen(req, timeout=20))
except Exception:
    rels = []                                   # API nicht erreichbar: Feed-Ergebnis behalten
best = feed_best                                # Maximum aus Feed und API gewinnen
for r in rels:
    if r.get("draft") or r.get("prerelease"):
        continue
    m = re.fullmatch(r"qt-v(\d+\.\d+\.\d+)" if comp == "qt" else r"v(\d+\.\d+\.\d+)", r.get("tag_name", ""))
    if not m:
        continue
    name = ("FreeStickyNotes-Qt-%s.zip" if comp == "qt" else "FreeStickyNotes-%s.zip") % m.group(1)
    url = next((a["browser_download_url"] for a in r.get("assets", []) if a["name"] == name), None)
    v = tuple(int(x) for x in m.group(1).split("."))
    if url and (best is None or v > best[0]):
        best = (v, m.group(1), url)
if not best and "FSN_RELEASE_API" not in __import__("os").environ and "/releases" in api:
    # Release-Liste enthält die Release dieser Komponente nicht (GitHub sortiert nach Commit-Datum): Tags direkt abfragen
    base = api.split("/releases")[0]
    def get(url):
        return json.load(urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "freenotes-update", "Accept": "application/vnd.github+json"}), timeout=20))
    pat = r"qt-v(\d+\.\d+\.\d+)" if comp == "qt" else r"v(\d+\.\d+\.\d+)"
    cand = []
    for t in get(base + "/tags?per_page=100"):
        m = re.fullmatch(pat, t.get("name", ""))
        if m:
            cand.append((tuple(int(x) for x in m.group(1).split(".")), m.group(1), t["name"]))
    for v, ver, tag in sorted(cand, reverse=True)[:5]:
        try:
            r = get(base + "/releases/tags/" + tag)
        except Exception:
            continue
        name = ("FreeStickyNotes-Qt-%s.zip" if comp == "qt" else "FreeStickyNotes-%s.zip") % ver
        url = next((a["browser_download_url"] for a in r.get("assets", []) if a["name"] == name), None)
        if url and not r.get("draft") and not r.get("prerelease"):
            best = (v, ver, url)
            break
if not best:
    sys.exit(2)
print(best[1], best[2])
PY
}

if [[ -n "$LATEST" ]]; then
    remote_info "$LATEST" | cut -d' ' -f1
    exit 0
fi

if [[ $DOWNLOAD -eq 1 ]]; then
    COMPS=()
    case "$WHAT" in
        plasmoid) COMPS=(plasmoid) ;;
        qt) COMPS=(qt) ;;
        *) [[ -n "$(inst_plasmoid)" ]] && COMPS+=(plasmoid); [[ -n "$(inst_qt)" ]] && COMPS+=(qt) ;;
    esac
    [[ ${#COMPS[@]} -gt 0 ]] || { echo "Nichts installiert, was aktualisiert werden könnte."; exit 0; }
    FAILED=0
    for C in "${COMPS[@]}"; do
        echo; echo "=== $C ==="
        echo "[1/4] Neueste Version auf GitHub suchen"
        if ! INFO=$(remote_info "$C" 2>/dev/null); then echo "Keine Antwort von GitHub (Internet? Release vorhanden?)." >&2; FAILED=1; continue; fi
        RV=${INFO%% *}; URL=${INFO#* }
        if [[ "$C" == "qt" ]]; then CUR=$(inst_qt); else CUR=$(inst_plasmoid); fi
        echo "  installiert: ${CUR:--}   neueste: $RV"
        if [[ "$CUR" == "$RV" && $FORCE -eq 0 ]]; then echo "Bereits die neueste Version installiert."; continue; fi
        TMP=$(mktemp -d /tmp/fsn-update.XXXXXX)
        echo "[2/4] Herunterladen nach $TMP"
        if command -v curl >/dev/null; then curl -fL --progress-bar --connect-timeout 20 --max-time 300 --speed-limit 1024 --speed-time 30 -o "$TMP/release.zip" "$URL" || { echo "Download fehlgeschlagen oder Zeit überschritten." >&2; rm -rf "$TMP"; FAILED=1; continue; }
        else python3 -c "import sys,urllib.request;urllib.request.urlretrieve(sys.argv[1],sys.argv[2])" "$URL" "$TMP/release.zip" || { echo "Download fehlgeschlagen." >&2; rm -rf "$TMP"; FAILED=1; continue; }; fi
        echo "[3/4] Entpacken"
        python3 -m zipfile -e "$TMP/release.zip" "$TMP/x" >/dev/null 2>&1 || { echo "Entpacken fehlgeschlagen (kein gültiges ZIP)." >&2; rm -rf "$TMP"; FAILED=1; continue; }
        echo "[4/4] Installieren"
        if [[ "$C" == "qt" ]]; then
            if [[ "$(uname)" == "Darwin" ]]; then ( cd "$TMP/x/FreeStickyNotes-Qt/qt" && bash install_mac.sh ) || FAILED=1
            else ( cd "$TMP/x/FreeStickyNotes-Qt/qt" && bash ./install.sh ) || FAILED=1; fi
        else
            ( cd "$TMP/x/FreeStickyNotes" && if [[ $RESTART -eq 1 ]]; then bash ./install.sh; else bash ./install.sh --no-restart; fi ) || FAILED=1
        fi
        rm -rf "$TMP"
    done
    echo
    if [[ $FAILED -eq 0 ]]; then echo "Update fertig."; else echo "Update nicht vollständig - siehe Meldungen oben." >&2; exit 1; fi
    exit 0
fi

TOTAL=4; N=0
step() { N=$((N+1)); echo; echo "[$N/$TOTAL] $1"; }

step "Git-Stand holen"
if [[ $PULL -eq 1 && $CHECK -eq 0 ]]; then
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1 && git remote get-url origin >/dev/null 2>&1; then
        if ! git diff --quiet || ! git diff --cached --quiet; then
            echo "Lokale Änderungen vorhanden - git pull übersprungen (erst committen oder stashen)."
        else
            git pull --ff-only
        fi
    else
        echo "Kein Git-Checkout mit Remote 'origin' - git pull übersprungen."
    fi
else
    echo "übersprungen"
fi

step "Versionen vergleichen"
PR=$(repo_plasmoid); QR=$(repo_qt); PI=$(inst_plasmoid); QI=$(inst_qt)
printf '  %-10s installiert: %-10s Repository: %s\n' "Plasmoid" "${PI:--}" "$PR"
printf '  %-10s installiert: %-10s Repository: %s\n' "Qt-App" "${QI:--}" "$QR"
if [[ $CHECK -eq 1 ]]; then echo; echo "Nur Prüfung - nichts geändert."; exit 0; fi

DO_P=0; DO_Q=0
if [[ "$WHAT" != "qt" && ( -n "$PI" || "$WHAT" == "plasmoid" ) ]]; then
    if [[ "$PI" != "$PR" || $FORCE -eq 1 ]]; then DO_P=1; fi
fi
if [[ "$WHAT" != "plasmoid" && ( -n "$QI" || "$WHAT" == "qt" ) ]]; then
    if [[ "$QI" != "$QR" || $FORCE -eq 1 ]]; then DO_Q=1; fi
fi

step "Plasmoid"
if [[ $DO_P -eq 1 ]]; then
    if [[ $RESTART -eq 1 ]]; then ./install.sh; else ./install.sh --no-restart; fi
else
    echo "nichts zu tun"
fi

step "Qt-App"
if [[ $DO_Q -eq 1 ]]; then
    if [[ "$(uname)" == "Darwin" ]]; then ( cd qt && bash install_mac.sh ); else ( cd qt && ./install.sh ); fi
else
    echo "nichts zu tun"
fi

echo
if [[ $DO_P -eq 0 && $DO_Q -eq 0 ]]; then
    echo "Alles aktuell. (Nicht installiert? Dann: ./install.sh bzw. cd qt && ./install.sh; mit --force neu installieren.)"
else
    echo "Update fertig."
fi
