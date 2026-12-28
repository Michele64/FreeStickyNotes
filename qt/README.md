# Free Sticky Notes (Qt)

**Version:** 1.47.2

Eigenständige Version der Haftnotizen für **Xfce, GNOME, KDE, Puppy Linux und andere Desktops** (Qt 6 / PySide6, kein Plasma nötig).
Gleiche Notizfenster wie das Plasma-Widget: Rich-Text mit Markdown beim Tippen, Bilder, Audio-Mini-Player,
Links/Dateien, Drag & Drop zwischen Notizen, Farben, Schatten, umgeklappte Ecke, Nadel mit drei Zuständen.

## Installation

```
cd FreeStickyNotes-Qt/qt
./install.sh               # installieren/aktualisieren (eine laufende App wird beendet und neu gestartet)
./install.sh --autostart   # zusätzlich beim Anmelden starten (geht auch später im Einstellungsfenster: "Autostart")
./install.sh --remove      # deinstallieren (Notizen bleiben erhalten)
```

Fehlt PySide6, legt das Skript einmalig eine eigene Python-Umgebung an (`pip install PySide6`, braucht Internet). Fehlt pip oder ensurepip, bootstrappt es pip ab 1.46.5 mit der offiziellen `get-pip.py` in einer `venv` ohne vorinstalliertes pip.
Alternativ per Paketmanager (Ubuntu/Debian): `sudo apt install python3-pyside6.qtquick python3-pyside6.qtwidgets python3-pyside6.qtmultimedia python3-pyside6.qtqml`
plus `qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-shapes qml6-module-qtquick-window qml6-module-qtmultimedia`.

Start: `freenotes-qt` oder Anwendungsmenü „Freie Haftnotizen“. Auf Desktops mit Systemabschnitt gilt: Klick = Notizen
ein-/ausblenden, Rechtsklick = Menü (Neue Notiz, Einstellungen, Beenden). **Unter GNOME gibt es ab 1.47.0 bewusst kein
Tray- oder Ersatzsymbol:** Rechtsklick in eine Notiz → **Optionen** öffnet dort das Anwendungsmenü mit Update-Status,
Positionen zurücksetzen, Einstellungen und Beenden. „Neue Notiz“ steht weiterhin direkt oben im Notiz-Kontextmenü. Beim Start bleibt mindestens eine Notiz sichtbar; nach dem Löschen der
letzten Notiz entsteht automatisch eine leere, damit das Menü erreichbar bleibt. Auf anderen Desktops ohne Systemabschnitt
(z. B. Puppy Linux mit JWM) erscheint weiterhin unten rechts ein kleines Symbol mit dem Tray-Menü.

## Daten

`~/.local/share/freenotes-qt/` – `notes.json` (Notizen, mit Vorgängerkopie), `config.json` (Einstellungen), `images/`.
Getrennt vom Plasma-Widget (`~/.local/share/freenotes/`), beide können nebeneinander laufen.

## Liedtexte in Notizen (ab 1.41.0)

Das Notensymbol in der Titelleiste einer Notiz startet/stoppt die Liedtext-Anzeige des gerade laufenden
Musikplayers (MPRIS, daher Linux) direkt in dieser Notiz: Das Symbol ist durchgestrichen, solange die Funktion
in der Notiz inaktiv ist, und normal, sobald die Anzeige läuft (Hintergrund nur bei Hover, nicht im Aktiv-Zustand). Start nur bei leerer Notiz, immer nur eine Notiz
gleichzeitig (Wechsel leert die vorherige), die aktive Notiz wird nicht synchronisiert und ist während der
Anzeige schreibgeschützt; Stoppen leert sie wieder. Der gewählte Zustand bleibt über einen Neustart der App
erhalten: Die Notiz wird leer gespeichert, nach dem Start erscheint der Liedtext wieder in derselben Notiz –
die ursprüngliche Sync-Einstellung der Notiz bleibt dabei erhalten. Quellen der Reihe nach: eingebettete Tags in der
Audiodatei, eine .lrc/.txt-Datei mit gleichem Namen daneben, optional die Online-Suche bei lrclib.net
(überträgt Interpret/Titel/Album/Dauer; in den Einstellungen abschaltbar) und optional das Schreiben
gefundener Texte in die Audiodatei (ebenfalls einstellbar, standardmäßig aus; vorhandene
ungetimte Liedtexte werden nur nach einem Inhaltsabgleich durch getimte ersetzt). Bei synchronisierten Texten wird die aktuelle Zeile fett in der Komplementärfarbe der Notiz markiert und die Notiz scrollt
mit (Teleprompter, oberes Drittel). Die Position wird zwischen den MPRIS-Abtastungen (1×/s) hochgerechnet, damit die
Markierung – besonders das aktuelle Wort – nicht nachhinkt und keine Wörter überspringt. Haben die gefundenen Lyrics Zeitstempel, steht hinter der Quelle zusätzlich
„timed“ (z. B. „eingebettet · timed“). Liefert lrclib zusätzlich Wort-Zeitstempel, ist in der markierten
Zeile außerdem das gerade gesungene Wort unterstrichen und hinter der Quelle steht „word“ statt „timed“
(die Online-Suche wird dafür einmal pro Titel auch dann gefragt, wenn die Datei schon getimte Lyrics hat –
übernommen wird sie nur bei übereinstimmendem Text). Sind die lokalen Lyrics nicht getimt, die Online-Treffer aber schon,
ersetzen die getimten Online-Lyrics die lokalen in der Anzeige. Fehlen der getimten Fassung die
Strophenumbrüche (lrclib führt sie nur im Klartext mit), werden sie daraus übernommen, solange beide
Fassungen zeilengleich sind. Ist außerdem „Einbetten“ aktiv, wird der
Datei-Tag ersetzt – aber nur nach einem **Inhaltsabgleich**: Stimmen die vorhandenen und die getimten Lyrics
inhaltlich überein (Zeitstempel, Ad-libs in Klammern, Refrain-Marken und Formatierung werden dabei
ignoriert; verglichen werden die Wörter), wird der ungetimte Tag durch den
getimten ersetzt; bei abweichendem Inhalt bleibt die Datei unverändert. Voraussetzung: `mutagen` (install.sh installiert es bei Bedarf nach).

Auch der **notiz-interne Player** wird erkannt: Er spricht kein MPRIS, meldet seinen Zustand deshalb
direkt an den Lyrics-Controller (beim Abspielen alle 500 ms die Position für die Zeilenmarkierung).
Spielt er, hat er Vorrang vor externen Playern; ist er nur pausiert, gilt das nur, wenn kein externer
Player läuft (dann bleibt die Anzeige eingefroren stehen).

## Bedienung

* Nadel anklicken: lose ↔ gepinnt (hinter anderen Fenstern, nicht verschiebbar). Modifikator (Standard Strg) + Klick: immer im Vordergrund.
* Rechtsklick in der Notiz: Menü (Formatierung, Farben, Schriftgröße, Löschen …).
* Bilder, Links und Dateien lassen sich in andere Notizen ziehen; Audio-Player mit Strg+Ziehen.
* **Farbwähler:** Markiert man einen Farbwert wie `#2980b9` (`#rgb`, `#rrggbb`, `#rrggbbaa`; Doppelklick auf die Ziffern genügt), erscheint ein Popup mit Farbfläche, Farbtonregler, Hex-Feld und Vorschau; „Übernehmen“ (Enter) ersetzt den Text, Esc/✕ schließt
* Bilder aus der Zwischenablage (Strg+V) liest die App direkt über Qt – `wl-clipboard`/`xclip` sind hier nicht nötig (nur das Plasmoid braucht sie).
* Markierter Text lässt sich per Drag & Drop kopieren (in andere Notizen oder Programme); Text von außen wird an der Einfügemarke eingefügt.

## Hinweise zu Desktops

* **Xfce / X11:** alles funktioniert (Positionen, Pinnen, immer im Vordergrund, kein Taskleisteneintrag). Für den Schatten muss der Xfce-Compositor aktiv sein (Einstellungen → Fenstermanager-Feinabstimmung → Compositor).
* **GNOME / Wayland:** Wayland erlaubt Programmen keine festen Fensterpositionen und kein „immer oben/unten“. Notizen öffnen dort an einer vom System gewählten Stelle und merken sich ihre Position nicht; Pinnen/Vordergrund hat keine Wirkung. Verschieben mit der Maus funktioniert.
* **KDE:** läuft ebenfalls, dort ist das Plasma-Widget die bessere Wahl (Positionen, Pinnen).
* **JWM und andere schlanke Fenstermanager (Puppy Linux):** Sie kennen kein `_NET_WM_MOVERESIZE`, können Fenster also nicht für ein Programm verschieben. Die App erkennt das (`_NET_SUPPORTED`) und verschiebt die Notizen dann selbst; auf KWin, Xfwm und Wayland bleibt es beim ruckelfreien Verschieben durch den Fenstermanager.

## Entwicklung

Die QML-Dateien `NoteDialog.qml`, `AudioPlayer.qml`, `main.qml` und `md.js` in `qml/` werden aus dem Plasmoid-Code erzeugt:
`python3 tools/make_qt.py` (im Projektordner). Handgeschrieben sind `app.py`, `qml/Settings.qml`, `qml/ExecSource.qml`, `qml/Init.qml`, `qml/tr.js`.
Test ohne Bildschirm: `QT_QPA_PLATFORM=offscreen python3 app.py --screenshot /tmp/note.png`.
Verschieben ohne Maus: `python3 app.py --move-test` verschiebt das erste Notizfenster um 200/120 und gibt die Positionen aus — auf einem X-Server ohne Fenstermanager (Xvfb) prüft das genau den JWM-Weg.

## Synchronisation mit Nextcloud (ab 1.21.0)

Einstellungen → Tab „Sync“ (Abschnitt „Account“: Server-Adresse, Benutzername, App-Passwort, Ordner; Abschnitt „Notes app“: Notes-App-Abgleich; dazu Intervall); „Jetzt synchronisieren“ auch im Tray-Menü und im Menü der Notiz. Funktionsweise und Format: siehe README.md des Gesamtprojekts (Abschnitt „Synchronisation mit Nextcloud“). Der Abgleich läuft in Python (`scripts/nc_sync.py`) und braucht keine zusätzlichen Programme, auch nicht unter Windows und macOS.

Ab 1.43.0 kann zusätzlich ein vorhandener **Listen-Ordner** (Standard `ShoppingLists`, Einstellungen → Tab „Listen“) bidirektional eingebunden werden. Ab 1.44.0 erscheint **ein Klartext-Haftnotizfenster pro Ordner**, in dem jede direkte `.txt`-, `.md`- oder `.lst`-Datei einen **Tab** bildet. Über `+` und das Tab-Menü lassen sich Dateien anlegen, umbenennen und nach Bestätigung schließen/löschen; entfernte oder umbenannte Serverdateien aktualisieren die Tabs. Alte Listen aus 1.43.0 werden automatisch migriert. Der separate `scripts/list_sync.py`-Kanal mit `list-sync-state.json` ist vom normalen Notizabgleich und der Notes-App vollständig getrennt; Details zu Konflikt-, Lösch- und Schutzregeln stehen im Abschnitt „Listen-Ordner“ der Haupt-README. Auch dieser Abgleich läuft direkt in Python, unter Windows und macOS ohne Shell.

## Dateisymbole (ab 1.8.0)

Dateien in Notizen erhalten ein Symbol je Dateityp. Unter Einstellungen → „Dateisymbole“ wählbar: **Systemsymbole** (aus dem Symbolthema des Desktops; Standard) oder **Textsymbole** (▶ ▤ ☰ … ohne Symbolthema). Das Thema wird automatisch erkannt (gsettings, xfconf, KDE); mit `FSN_ICON_THEME=<Name>` lässt es sich vorgeben.

## Windows (ab 1.9.0)

Voraussetzung: Python 3.10 oder neuer (python.org mit Haken bei „Add python.exe to PATH“, oder `winget install Python.Python.3.12`) und Internet für die einmalige PySide6-Installation (ca. 300 MB). Fehlt pip oder ensurepip, bootstrappt der Installer pip ab 1.46.5 mit der offiziellen `get-pip.py` in der projekt-eigenen `venv`.

```
FreeStickyNotes-Qt\qt\install_win.bat              (Doppelklick, installiert/aktualisiert)
FreeStickyNotes-Qt\qt\install_win.bat -Autostart   (zusätzlich beim Anmelden starten)
FreeStickyNotes-Qt\qt\install_win.bat -Remove      (deinstallieren, Notizen bleiben)
```

Das Skript legt `%LOCALAPPDATA%\freenotes-qt-app` (mit eigener Python-Umgebung) und einen Startmenü-Eintrag „Freie Haftnotizen“ an und startet die App. Das Symbol erscheint im Infobereich der Taskleiste (ggf. unter dem Pfeil „^“): Klick = Notizen ein-/ausblenden, Rechtsklick = Menü. Beim Update wird die laufende App beendet und neu gestartet. Notizen liegen in `%USERPROFILE%\.local\share\freenotes-qt`.

Ab 1.46.4 setzt die App vor der `QApplication` unter Windows zentral `QT_QPA_PLATFORM=windows:menus=none` und leert `QML_IMPORT_PATH` sowie `QML2_IMPORT_PATH`. Das gilt für Startmenü, direkte Python-Aufrufe, Updates und Autostart. Der Workaround adressiert den beobachteten Stack Overflow im Tray-Kontextmenü; der manuelle Windows-Test ist erfolgt.

Der Autostart liegt einheitlich im Registry-Wert `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\FreieHaftnotizen`. Der Installer übernimmt vorhandene Autostart-Einstellungen, migriert alte Startordner-Verknüpfungen dorthin und entfernt sie beim Deinstallieren zusammen mit dem Registry-Wert.

Anpassungen für Windows: Es gibt keine Unix-Shell, deshalb führt das Programm seine internen Befehle (Notizen sichern, Bild aus der Zwischenablage einfügen, Bild kopieren) selbst aus. Dateisymbole kommen vom Explorer (Einstellung „Dateisymbole“). Bekannte Unterschiede: „Gepinnt“ (hinter allen Fenstern) lässt sich unter Windows nur näherungsweise umsetzen und verschwindet bei „Desktop anzeigen“ (Win+D); die Textmaske an der Papierecke braucht GPU-Rendering.

## macOS (ab 1.8.0, ungetestet auf echter Hardware)

Voraussetzung: Python 3.10 oder neuer (`brew install python` oder python.org) und Internet für die einmalige PySide6-Installation. Fehlt pip oder ensurepip, bootstrappt der Installer pip ab 1.46.5 mit der offiziellen `get-pip.py` in der projekt-eigenen `venv`.

```
cd FreeStickyNotes-Qt/qt
bash install_mac.sh              # installieren/aktualisieren (laufende App wird beendet und neu gestartet)
bash install_mac.sh --autostart  # zusätzlich beim Anmelden starten
bash install_mac.sh --remove     # deinstallieren (Notizen bleiben)
```

Es entsteht `~/Applications/Freie Haftnotizen.app` (ohne Dock-Symbol; Symbol in der Menüleiste: Klick = ein-/ausblenden, Rechtsklick = Menü). Notizen liegen weiter in `~/.local/share/freenotes-qt`.

Anpassungen für macOS: Dateisymbole kommen vom Finder (Einstellung „Dateisymbole“), Bilder aus der Zwischenablage werden per AppleScript gelesen (Bildschirmfoto mit Strg+Cmd+Umschalt+4 und dann in die Notiz einfügen), `base64` wird durch einen kleinen Ersatz (`macos/bin/base64`) ergänzt, Notizfenster sind normale rahmenlose Fenster statt „Tool“-Fenster. Bekannte Unterschiede: „Gepinnt“ (hinter allen Fenstern) hängt vom Qt-Verhalten ab und ist auf dem Mac nicht geprüft; Textmaske an der Papierecke braucht GPU-Rendering.

## Puppy Linux (ab 1.46.0, ungetestet auf echter Hardware)

Puppy läuft als `root` und kennt kein XDG. Die App ist dieselbe – nur die Installation weicht ab:

```
cd FreeStickyNotes-Qt/qt
./install.sh               # installieren/aktualisieren
./install.sh --autostart   # beim Start des Desktops öffnen (legt ~/Startup/freenotes-qt an)
./install.sh --remove      # deinstallieren (Notizen bleiben)
```

Das Skript erkennt Puppy (`/etc/rc.d/PUPSTATE`, `/etc/DISTRO_SPECS`, `/etc/puppy`) und legt die App nach
`/usr/local/apps/freenotes-qt`, den Startbefehl nach `/usr/local/bin/freenotes-qt` (liegt dort im PATH) und den
Menüeintrag nach `/usr/local/share/applications`. Danach laufen `fixmenus` und `jwm -restart`, damit der Eintrag
sofort im Menü steht; das Symbol kommt zusätzlich als PNG nach `/usr/local/lib/X11/pixmaps` (JWM-Menü).

Voraussetzung: 64-Bit, glibc 2.28 oder neuer und Python 3.10 oder neuer – also BookwormPup64 und Verwandte, nicht
Tahrpup/Xenialpup oder 32-Bit. Fehlt Python mit pip auf der Debian-Basis:
`apt update && apt install python3-pip python3-venv`. Die einmalige PySide6-Installation (ca. 300 MB) landet im Programmordner, bei Puppy also im
Save-File; gibt es kein `ensurepip`, holt das Skript die Pakete stattdessen nach `/usr/local/apps/freenotes-qt/pylibs`.

**Fehlt `libxcb-cursor` (bei BookwormPup64 der Normalfall):** Qt 6.5+ lädt das xcb-Plugin sonst nicht und bricht mit
„Could not load the Qt platform plugin xcb“ ab. `install.sh` prüft das nach der Installation, bietet im Terminal an,
`libxcb-cursor0` gleich per `apt` nachzuinstallieren, und meldet am Ende klar, falls die App noch nicht startet. Von
Hand: `apt update && apt install libxcb-cursor0` oder im Menü → Setup → Puppy Package Manager danach suchen. Ohne
Paketmanager hilft das Debian-Paket `libxcb-cursor0_0.1.4-1_amd64.deb` (ftp.debian.org,
`pool/main/x/xcb-util-cursor/`): mit `dpkg-deb -x` entpacken, die `libxcb-cursor.so.0*` nach
`/usr/lib/x86_64-linux-gnu` kopieren, `ldconfig` – dann genügt ein neuer Start von `freenotes-qt`.

**Kein Systemabschnitt:** Hat die Leiste keinen (JWM kann es, muss aber nicht), erscheint unten rechts ein kleines
Symbol, das dasselbe Menü öffnet (Klick oder Rechtsklick: Neue Notiz, Jetzt synchronisieren, Notizen ein-/ausblenden,
Einstellungen, Beenden …).
Der Autostart-Haken im Einstellungsfenster legt ebenfalls `~/Startup/freenotes-qt` an. Notizen liegen wie überall in
`~/.local/share/freenotes-qt` (bei Puppy unter `/root`). JWM bringt keinen Compositor mit – der Notizschatten bleibt
dort aus, alles andere funktioniert wie unter Xfce. Meldungen (neue Version, Sync-Fehler) brauchen einen
Benachrichtigungsdienst; fehlt er, steht der Update-Stand im Menü des Ersatz-Symbols („Nach Updates suchen …“).

**Symbol im Systemabschnitt:** Bei Puppy laufen die Skripte in `~/Startup` vor der Leiste – beim Autostart gibt es den
Abschnitt also noch nicht. Die App prüft ihn deshalb alle 4 s und meldet das Symbol neu an, sobald er auftaucht (das
Ersatz-Symbol verschwindet dann); fehlt er ganz, bleibt das Ersatz-Symbol unten rechts. Nachsehen mit
`freenotes-qt --shelf-test` (gibt alle 4 s aus, was die App vom Abschnitt hält).

**Verschieben:** JWM kennt `_NET_WM_MOVERESIZE` nicht, kann Fenster also nicht für ein Programm verschieben. Die
Notizen folgen beim Ziehen an der Kopfzeile deshalb der Maus (die App setzt die Fensterposition selbst), und die
Position wird wie gewohnt gespeichert.

## Lizenz

GPL-3.0-or-later, siehe `LICENSE` im Hauptprojekt (Repository: Plasmoid und Qt-Version, Veröffentlichung über `release.sh`, siehe dortige README.md).

## Updates

Die App prüft 15 Sekunden nach dem Start (bei fehlendem Netz bis zu dreimal im Minutenabstand erneut) und danach alle 12 Stunden automatisch und meldet eine neue Version einmal pro Start per Benachrichtigung am Symbol im Systemabschnitt (Klick installiert; abschaltbar unter Allgemein → Updates). Seite „Über“ im Einstellungsfenster: zeigt, ob eine neuere Version auf GitHub liegt; ein Klick installiert sie (Linux/macOS: lädt das Release nach `/tmp`, führt `update.sh --download qt` aus, die App startet neu; Windows: startet `update_win.ps1` lautlos im Hintergrund). Von Hand unter Windows: `update_win.bat` per Doppelklick (`-Check` zeigt nur die Versionen, `-Force` installiert auch bei gleicher Version neu); Protokoll bei lautlosem Start: `%TEMP%\fsn-update.log`.

Das Tray-Menü zeigt oben den Update-Stand („Update verfügbar: Version X – jetzt installieren“ = Klick startet das Update; „Aktuell – Version X“ = Klick öffnet „Über“; „Nach Updates suchen …“ sucht nur und zeigt das Ergebnis im Eintrag). Scheitert ein Update, erscheint eine Meldung, und „Über“ bietet einen neuen Versuch (Details: `/tmp/fsn-update.log`).

Benachrichtigungen testen: `freenotes-qt --notify-test` zeigt sofort eine Test-Meldung; die Ausgabe im Terminal zeigt, welcher Weg genommen wurde (Benachrichtigungsdienst per `gdbus`, sonst Symbol im Systemabschnitt, sonst `notify-send`).
