# Free Sticky Notes (Freie Haftnotizen)

**Version:** 1.47.2

Frei verschiebbare Haftnotizen für **KDE Plasma 6** (Wayland und X11).

Das Widget sitzt als kleines Symbol im Panel (oder auf dem Desktop). Jede Notiz ist ein eigenes
rahmenloses Fenster, das du **ohne Bearbeitungsmodus** an der Kopfzeile überall hinziehen kannst.
Position, Größe, Farbe, Schriftgröße und Text bleiben erhalten.

## Zwei Versionen in einem Repository

| | **Plasmoid** (dieses Dokument) | **Qt-App** |
|---|---|---|
| Für | KDE Plasma 6 (Wayland und X11) | Xfce, GNOME, KDE, Puppy Linux und andere Linux-Desktops, macOS, Windows |
| Ordner | [`plasmoid/`](plasmoid) | [`qt/`](qt) |
| Dokumentation | diese README, [`freenotes.md`](freenotes.md) | [`qt/README.md`](qt/README.md), [`qt/freenotes-qt.md`](qt/freenotes-qt.md) |
| Installation | `./install.sh` | `cd qt && ./install.sh` (Linux), `bash install_mac.sh` (macOS), `install_win.bat` (Windows) |
| Version | in `plasmoid/metadata.json` (Release-Tag `v<Version>`) | in `qt/app.py` (Release-Tag `qt-v<Version>`) |

Beide Versionen teilen sich den Quelltext der Notizfenster: Das QML der Qt-App wird mit `python3 tools/make_qt.py` aus dem Plasmoid erzeugt. Notizen der beiden Versionen liegen getrennt (`~/.local/share/freenotes` bzw. `~/.local/share/freenotes-qt`). Die Versionsnummer oben in dieser Datei gilt für das Plasmoid, die der Qt-App steht in `qt/README.md`.

## Installation

```bash
./install.sh               # installiert/aktualisiert und startet die Plasma-Shell neu
./install.sh --no-restart  # ohne Neustart der Plasma-Shell
./install.sh --remove   # deinstalliert
```

Oder manuell: `kpackagetool6 -t Plasma/Applet -i FreeStickyNotes-1.39.12.plasmoid`

**Im Systemabschnitt anzeigen:** Rechtsklick auf die Systemabschnitt-Pfeile/-Symbole → *Systemabschnitt-Einstellungen* →
*Einträge* → bei **Freie Haftnotizen** „Immer anzeigen“ wählen.
Alternativ: Rechtsklick auf Panel/Desktop → *Miniprogramme hinzufügen* → **Freie Haftnotizen**.
Manueller Neustart der Shell (terminalunabhängig): `systemctl --user restart plasma-plasmashell`.
Nicht `plasmashell --replace &` im Terminal starten: Schließt du das Terminal, wird die Shell mit beendet.

## Inhalte in Notizen (ab 1.8.0)

Jede Notiz ist ein **einziger Editor (WYSIWYG)**: Bilder, Formatierung, Kästchen und Links bleiben beim Tippen sichtbar.
Markdown wird **beim Eingeben sofort umgesetzt**; nachträglich ändern geht über das **Kontextmenü** (Formatzeile B, I, H, •, ☐, Bild).

* **Tippen:** `**fett**` / `*kursiv*` (beim schließenden `*`), `# ` + Leertaste = Überschrift, `- ` = Aufzählung `•`, `[] ` = Kästchen `☐`; Enter setzt Listen fort, eine leere Listenzeile beendet sie
* **Nachträglich:** Text markieren → Kontextmenü *B* / *I*; Cursor in die Zeile → *H*, *•*, *☐*; Strg+B / Strg+I
* **Checklisten:** Klick auf ☐/☑ schaltet um
* **Links:** Klick öffnet den Link (Handcursor)
* **Bilder:** Strg+V mit einem Bild in der Zwischenablage (benötigt `wl-clipboard` oder `xclip`: `sudo apt install wl-clipboard`)
  oder Datei per Drag & Drop. Bilder liegen in `~/.local/share/freenotes/images/`
* **Audio:** Audiodateien (mp3, ogg, flac, wav, m4a …) per Drag & Drop erscheinen als Minimalplayer: Play/Pause links, Titel, die ganze Fläche ist der Fortschrittsbalken (Gespieltes mit umgekehrten Farben), Klick/Ziehen springt, Mausrad ändert die Lautstärke. Benötigt `qml6-module-qtmultimedia` (`sudo apt install qml6-module-qtmultimedia`)
* **Farbwähler:** Markiert man einen Farbwert wie `#2980b9` (`#rgb`, `#rrggbb`, `#rrggbbaa`; Doppelklick auf die Ziffern genügt), erscheint ein Popup mit Farbfläche, Farbtonregler, Hex-Feld und Vorschau; „Übernehmen“ (Enter) ersetzt den Text, Esc/✕ schließt
* **Dateien:** Nicht-Bilder per Drag & Drop werden als Link eingefügt
* **Alte Notizen** (Klartext/Markdown) werden beim Öffnen automatisch in den Editor übernommen

## Einstellungen

Rechtsklick auf das Symbol → *Freie Haftnotizen konfigurieren …*:

* **Standardgröße** neuer Notizen (Breite × Höhe in px)
* **Schatten** um die Notizen an/aus
* **Papierecke** unten links an/aus
* **Pinnen** – neue Notizen standardmäßig auf den Desktop pinnen (Stecknadel in Komplementärfarbe, hinter Fenstern, nicht verschiebbar)
* **Textfarbe** – Farbe für Text, Titel, Menü und Audioplayer (Standard #070304)
* **Titelleiste** zeigt die erste Zeile der Notiz; bei Notizen mit aktivem Sync steht rechts eine kleine Umriss-Wolke (Klick öffnet die Einstellungen; grau = Sync aktiv, pulsierend = läuft gerade, rot mit „!“ = letzter Abgleich fehlgeschlagen)
* **Export** aller Notizen als `.txt`, `.md` oder `.json` (JSON enthält auch Farbe, Position und Größe)


## Bedienung

| Aktion | Wirkung |
|---|---|
| Linksklick aufs Symbol | alle Notizen ein-/ausblenden (ohne Notizen: neue anlegen) |
| Mittelklick aufs Symbol | neue Notiz |
| Mittelklick auf die Nadel | immer im Vordergrund ein/aus |
| Kopfzeile ziehen | Notiz verschieben |
| Ecke unten rechts ziehen | Größe ändern |
| `+` in der Kopfzeile | neue Notiz neben der aktuellen; im Listenfenster: neuer Datei-Tab |
| Rechtsklick (Text oder Kopfzeile) / `⋯` | Menü: Bearbeiten, Schriftgröße, Farbe, Alle ausblenden, Löschen |
| Rechtsklick aufs Symbol | Oben der Versionseintrag („Über – Version x.y.z“, bei neuer Version „Update verfügbar … – jetzt installieren“); darunter Neue Notiz / Alle ein- bzw. ausblenden / Positionen speichern / Positionen zurücksetzen. Der Versionseintrag öffnet die Einstellungen (die Seite „Updates“ zeigt den Update-Stand mit Installieren und „Automatisch nach Updates suchen“); bei neuer Version startet er stattdessen gleich die Installation |

## Sprachen

Englisch (Quelltext), Deutsch, Dänisch, Italienisch, Französisch, Spanisch, Portugiesisch (Brasilien), Niederländisch, Polnisch, Japanisch, Chinesisch (vereinfacht).
Quellen und Build-Skript: `translate/` (`.po`-Dateien pflegen, mit `python3 translate/po2mo.py` kompilieren).

## Hinweise

* Notizen liegen in der Plasma-Konfiguration der Widget-Instanz **und** zusätzlich in
  `~/.local/share/freenotes/notes.json` (mit `notes.json.prev`). Ist die Konfiguration leer (z. B. neue Instanz), werden sie von dort
  wiederhergestellt. Nutze nur **eine** Instanz, mehrere überschreiben sich gegenseitig.
* Notizen verloren? `python3 tools/rescue_notes.py` (zeigt Funde) bzw. `--write` (stellt den besten Fund her), dann Plasma neu starten.
* Positionen werden automatisch alle 30 s und nach dem Verlassen einer Notiz gespeichert (über ein kurzes KWin-Skript, nur Wayland nötig), oder per *Positionen speichern*.

Weitere Details: `freenotes.md`


## Dateisymbole (ab 1.20.0, Systemsymbole ab 1.21.0)

Dateien und Netzwerk-Links (smb://, sftp:// …), die in eine Notiz gezogen werden, erscheinen als Link mit einem Symbol je nach Dateityp. Unter Einstellungen → „Dateisymbole“ wählbar:

* **Systemsymbole** (Standard): die Symbole Deines Desktop-Themes (Video, PDF, Dokument, Tabelle, Präsentation, Archiv, E-Book, Skript, Programm, Abbild, Schrift, Grafik).
* **Textsymbole**: ▶ Video, ▤ PDF, ☰ Dokument/Text, ▦ Tabelle, ◧ Präsentation, ⊞ Archiv, ☷ E-Book, `>_` Code/Skript, ⚙ Programm, ◉ Abbild, Aa Schrift, △ Grafik/CAD, ▪ alles andere – brauchen kein Symbolthema.

Der Linktext ist der Dateiname; ist er für die Notizbreite zu lang, wird er in der Mitte gekürzt (`xxx…xxx.yy`, die Endung bleibt) und passt sich beim Ändern der Notizgröße an. Jeder Datei-Link steht in einer eigenen Zeile. Beim Umschalten der Einstellung werden auch die Symbole bereits vorhandener Datei-Links angepasst. Ein Klick öffnet die Datei im Standardprogramm. Bilder werden eingebettet, Audio erhält den Mini-Player, Videos haben bewusst keinen eingebauten Player.


## Elemente verschieben (ab 1.18.5)

Bilder, Links/Dateien und Audio-Player lassen sich per Drag & Drop an eine andere Stelle oder in eine andere Notiz ziehen: Bild oder Link anklicken und ziehen (ein einfacher Klick öffnet den Link bzw. das Bild weiterhin), beim Audio-Player Strg gedrückt halten und ziehen. Der blinkende Strich zeigt die Zielposition.

**Text markieren und woandershin kopieren:** Text mit der Maus markieren, dann die Markierung anfassen und ziehen. Der Text wird (ohne Verschieben, nur als Kopie) in eine andere Notiz oder in ein anderes Programm gezogen und dort als Text eingefügt (andere Programme bekommen auch die Formatierung mit). Ein einfacher Klick in die Markierung hebt sie wie gewohnt auf. Text, der von außen auf eine Notiz gezogen wird, wird an der Einfügemarke eingefügt.


## Farbintensität (ab 1.18.5)

In den Einstellungen unter „Aussehen“ regelt „Farbintensität“ die Sättigung aller Notizfarben (0 % = grau, 100 % = Originalfarben, bis 200 %).


## Nadel mit drei Zuständen (ab 1.16.0)

Klick auf die Nadel einer Notiz schaltet zwischen **lose** (normales Fenster) und **gepinnt** (auf dem Desktop hinter anderen Fenstern, nicht verschiebbar) um. **Modifikatortaste + Klick** (Einstellung „Immer im Vordergrund“, Standard Strg; wählbar: Strg, Alt, Umschalt, Meta) schaltet **immer im Vordergrund** ein oder aus – die Nadel steht dann aufrecht und ragt noch nicht ins Papier; die Notiz bleibt verschiebbar. Hinweis: Alt+Klick fängt KWin oft für das Verschieben von Fenstern ab.


## Sicherung der Einstellungen (ab 1.18.5)

Neben den Notizen (`notes.json`) werden auch die Einstellungen in `~/.local/share/freenotes/settings.json` gesichert und nach einem Update wiederhergestellt, falls Plasma das Widget neu angelegt hat.


## Synchronisation mit Nextcloud (ab 1.32.0, Qt-App ab 1.21.0)

Die Notizen lassen sich über WebDAV mit einem eigenen Ordner in Nextcloud abgleichen (Einstellungen → Seite bzw. Tab „Synchronisation“; Server-Adresse, Benutzername, **App-Passwort** aus Nextcloud → Einstellungen → Sicherheit, Ordner, Intervall).

* **Aufbau auf dem Server:** `<Ordner>/notes/<id>.json` (eine Datei pro Notiz) und `<Ordner>/images/` (eingefügte Bilder). Bestehende Nextcloud-Notizen werden nicht berührt.
* **Pro Notiz:** Abgeglichen werden nur Notizen, die im Notiz-Menü (Rechtsklick) mit „✓ Diese Notiz synchronisieren“ markiert sind (neue Notizen: aus; vom Server geladene: an; Notizen aus älteren Versionen: an, wenn der Abgleich schon aktiv war). Das Abwählen lässt die Notiz auf dem Server und auf anderen Rechnern unverändert stehen.
* **Was abgeglichen wird:** Text, Formatierung, Farbe, Schriftgröße und Bilder. Position, Größe, Pin und Transparenz bleiben pro Rechner.
* **Zusammenführung pro Notiz:** Wurde nur eine Seite geändert, wird sie übernommen. Wurden beide geändert, werden die Texte in derselben Notiz zusammengeführt: erst die Serverfassung, dann eine Trennlinie (`---`), dann die lokale Fassung; es entsteht keine zweite Notiz und nichts geht verloren. Unterscheiden sich nur Formatierung oder Farbe, gewinnt die Serverfassung. Löschungen werden an die anderen Rechner weitergegeben. Leere neue Notizen werden erst hochgeladen, wenn etwas drinsteht.
* **Wann:** 20 s nach dem Start, nach Änderungen (gesammelt nach 45 s), in einstellbaren Abständen (Standard 10 Minuten, 0 = nur nach Änderungen und von Hand) und mit einer **Schnellabfrage alle 20 s** (nur solange ein Intervall > 0 eingestellt ist): sie fragt nur den Ordner-ETag auf dem Server ab; hat sich dort etwas geändert, folgt sofort ein Abgleich. Echtes Push gibt es bei WebDAV ohne Zusatz-App auf dem Server nicht, so erscheinen Änderungen vom anderen Rechner nach etwa 20 Sekunden und per „Jetzt synchronisieren“ (Rechtsklick auf das Plasmoid, im Menü der Notiz, im Tray-Menü der Qt-App und in den Einstellungen).
* **Notes-App (optional, ab 1.36.0; in beide Richtungen ab 1.37.0):** Mit „Text mit der Notes-App abgleichen“ wird der Text der abgeglichenen Notizen als `.md`-Dateien nach `<Notes-Ordner>/FreeStickyNotes/` geschrieben (Standard-Notes-Ordner: `Notes`); die Nextcloud-Notes-App zeigt sie als Kategorie „FreeStickyNotes“. Der Stand (Notiz → Datei) liegt als `mirror.json` im Sync-Ordner, so teilen sich mehrere Rechner dieselben Dateien. Angefasst werden nur selbst angelegte Dateien: vorhandene Notes-App-Notizen und fremde Dateien bleiben unberührt, in der Notes-App geänderte Dateien werden nie überschrieben, sondern ihr Text wird zurück in die Haftnotiz übernommen (beide Seiten geändert: zusammengeführt; Umbenennen wird erkannt; neue Notizen aus der Notes-App werden nicht importiert). Farbe und Größe werden nicht übertragen, Bilder nur als relativer Link auf das Bild im Sync-Ordner (kopiert werden sie nicht).
* **Technik:** `plasmoid/contents/scripts/nc_sync.py` (nur Python-Standardbibliothek, `python3` nötig); die Qt-App ruft denselben Code direkt auf (auch unter Windows/macOS ohne Shell). Stand des Abgleichs: `~/.local/share/freenotes[-qt]/sync-state.json`. Das App-Passwort liegt in der Plasma-Konfiguration bzw. in `config.json` (nur für den Benutzer lesbar); das Sync-Skript liest es von dort selbst über eine Instanz-Kennung (`syncInstanceTag`), es erscheint nicht mehr in Shell-Kommandos oder der Prozessliste. In `settings.json` ergänzt das Skript es selbst (ebenfalls nur für den Benutzer lesbar). Einen App-Passwort-Eintrag in Nextcloud kann man jederzeit widerrufen.
* **Listen-Ordner (ab 1.43.0, Tabs ab 1.44.0, eigene Einstellungsseite ab 1.45.12):** Optional kann ein zweiter, bereits vorhandener Nextcloud-Ordner (Standard `ShoppingLists`, Einstellungen → Seite „Listen“, Abschnitt „Nextcloud“) bidirektional eingebunden werden. Ab 1.44.0 erscheint **ein Haftnotizfenster pro Ordner**; jede `.txt`-, `.md`- oder `.lst`-Datei direkt in diesem Ordner wird ein **Tab** darin. Die Bearbeitung funktioniert in beide Richtungen; remote angelegte, umbenannte und gelöschte Dateien aktualisieren die Tabs. Über `+` in der Titelleiste (mit eigenem Neu-Tab-Icon) oder das Tab-Kontextmenü lassen sich Dateien ausdrücklich anlegen und umbenennen. Die Tabs sind alfabetisch sortiert; bei vielen Tabs erscheinen Pfeile an den Enden der Leiste, und das Mausrad scrollt horizontal. **Tab schließen** löscht die zugehörige Nextcloud-Datei erst nach einer zweiten Bestätigung. Ist ein Abgleich aktiv oder wird `notes.json` geladen, wird eine Neu-/Rename-Aktion mit Hinweis abgelehnt statt verzögert oder auf einem anderen Ordner auszuführen. Bestehende Listen aus 1.43.0 werden beim Laden automatisch in Tabs desselben Ordnerfensters überführt. Neue normale Haftnotizen werden nicht automatisch als Datei exportiert. Listen-Tabs sind bewusst reiner Text: keine Bilder, Rich-Text-Formatierung, Liedtexte oder Unterordner; andere Dateiformate werden ignoriert. Strict UTF-8, maximal 1 MiB pro Datei. Der Ordner muss in Nextcloud existieren und darf sich nicht mit dem normalen Sync- oder Notes-App-Ordner überschneiden.
* **Lokaler Listen-Ordner (ab 1.45.0):** Derselbe Mechanismus funktioniert mit einem Ordner auf dem Rechner – Einstellungen → Seite „Listen“, Abschnitt „Lokaler Ordner“, mit Ordnerauswahl („Wählen …“). Er läuft ohne Nextcloud und parallel dazu.
* **Trennung und Sicherheit der Listen:** Der separate `list_sync.py`-Kanal verwendet `list-sync-state.json` und greift niemals auf `notes/`, `images/`, `mirror.json` oder den Notes-App-Spiegel zu. Datei-IDs erkennen Umbenennungen; Schreib- und Löschzugriffe verwenden ETag-Vorbedingungen. Neues Anlegen verwendet ausschließlich `If-None-Match: *`, explizites Umbenennen speichert den aktuellen Text erst mit `If-Match` am Quellpfad und verwendet danach WebDAV `MOVE` mit `Overwrite: F`. Gleichzeitige Zeilenänderungen werden per 3-Wege-Merge verbunden, überlappende Änderungen mit `LOCAL`/`NEXTCLOUD`-Markern erhalten. Explizite Übernahmebestätigungen und Löschjournale bleiben bis zu ihrer verarbeiteten Bestätigung erhalten; Lösch-Tombsteine und explizit bestätigte Delete-Konflikte sowie Schutz vor fehlendem Ordner und unvollständig geladenen Notizen verhindern Datenverluste; schlägt das Laden von `notes.json` fehl, bleiben normaler Sync, Listen-Sync und alle Schreibzugriffe gesperrt, bis eine gültige Wiederherstellung vorliegt. HTTP 423 (`locked`) überspringt nur eindeutig zugeordnete Tabs und lässt deren Pending-Acks/Journale unangetastet; bei unklarer Identität nach einer Remote-Umbenennung bricht der Durchgang ohne Schreibzugriff ab. Beim Schließen eines Tabs warnt das Kontextmenü, dass auch die Nextcloud-Datei gelöscht wird.

## Qt-Version für Xfce, GNOME & Co.

Im Ordner `qt/` liegt eine eigenständige Version ohne Plasma (siehe `qt/README.md`). Sie wird aus demselben Code erzeugt (`python3 tools/make_qt.py`). Unter **Puppy Linux** installiert `qt/install.sh` nach `/usr/local/apps`, legt den Autostart in `~/Startup` ab und bringt ein Ersatz-Symbol für den fehlenden Systemabschnitt mit. **Unter GNOME** gibt es ab 1.47.0 kein Tray-Symbol; das Anwendungsmenü steht stattdessen im Rechtsklick-Menü jeder Notiz unter „Optionen“ (Details in `qt/README.md`).

## Lokale Installation aktualisieren

```bash
./update.sh --check    # installierte Versionen und Repository-Stand anzeigen
./update.sh            # git pull, dann Plasmoid und/oder Qt-App neu installieren (nur was installiert ist und sich geändert hat)
```

**Update aus der App:** In den Widget-Einstellungen auf der Seite „Updates“ (Plasmoid; die Seite „Über“ legt Plasma selbst an) bzw. im Einstellungsfenster auf der Seite „Über“ (Qt-App) steht bei „Updates:“, ob eine neuere Version auf GitHub vorliegt. Ein Klick auf „Version X verfügbar – jetzt installieren“ lädt das passende Release nach `/tmp`, führt `update.sh --download` aus und startet die App bzw. Plasma neu (Ausgabe: `/tmp/fsn-update.log`). **Automatisch:** Beide Versionen prüfen kurz nach dem Start (15 s); zusätzlich zeigt das Rechtsklick-Menü des Plasmoids bzw. das Tray-Menü der Qt-App den Update-Stand als obersten Eintrag und danach alle 12 Stunden, ob es eine neuere Version gibt, und melden das per Benachrichtigung (Plasmoid: Plasma-Meldung mit Schaltfläche „Jetzt installieren“, Qt-App: Meldung am Symbol im Systemabschnitt, Klick installiert). Jede neue Version wird einmal pro Start gemeldet (nach einem Neustart wieder, bis du aktualisiert hast). Ausschalten: Einstellungen → „Automatisch nach Updates suchen“. Das Gleiche geht im Terminal: `./update.sh --download [plasmoid|qt]`. Voraussetzung: veröffentlichte Releases (`release.sh`); unter Windows startet der Link `qt\update_win.ps1` (von Hand: `update_win.bat`).

Weitere Optionen: `plasmoid` / `qt` (nur eines), `--force` (auch bei gleicher Version), `--no-pull` (ohne Git, z. B. aus entpacktem ZIP), `--no-restart` (Plasma-Shell nicht neu starten). Unter Windows `qt\update_win.bat` ausführen.

## Lizenz

GPL-3.0-or-later, siehe [LICENSE](LICENSE).

## Entwicklung und Veröffentlichung auf GitHub

Das Repository enthält das Plasmoid (`plasmoid/`), die Qt-Version (`qt/`, QML wird aus dem Plasmoid erzeugt: `python3 tools/make_qt.py`), Übersetzungen (`translate/`) und Icons.

```bash
# einmalig: Repository anlegen und hochladen (GitHub CLI, vorher: gh auth login)
git init -b main && git add -A && git commit -m "Erste Version"
gh repo create FreeStickyNotes --public --source . --remote origin --push

# danach bei jeder neuen Version (Versionen vorher im Projekt hochzählen):
./release.sh --dry-run     # prüft und baut nur nach dist/
./release.sh               # Commit, Push, GitHub-Releases (Plasmoid: Tag v<Version>, Qt-App: Tag qt-v<Version>)
```

`release.sh` liest die Versionen aus `plasmoid/metadata.json` und `qt/app.py`, ändert selbst keine Dateien, prüft die `**Version:**`-Zeilen der Docs sowie ob `qt/qml` aktuell ist und hängt die Pakete (`.plasmoid`, ZIPs) an den Release.
