# freenotes – Technische Doku

**Version:** 1.41.0

**Plugin-ID:** `org.chesi.freenotes`  
**Typ:** Plasma-6-Plasmoid (`Plasma/Applet`), reines QML, kein Compile-Schritt  
**Mindestens:** Plasma 6.0

## Versionierung

Schema `major.minor.patch` (x.0.0 / 0.x.0 / 0.0.x). Die Version steht an drei Stellen und muss bei
Änderungen gemeinsam angepasst werden. Die Qt-App (`qt/`) trägt ab 1.34.0 immer dieselbe Versionsnummer; `release.sh` bricht ab, wenn sie abweichen:

1. `plasmoid/metadata.json` → `KPlugin.Version`
2. `plasmoid/contents/ui/main.qml` → `appVersion`
3. Dateiname des Pakets (`FreeStickyNotes-<version>.zip` / `.plasmoid`)

## Aufbau

```
plasmoid/
  metadata.json
  contents/
    config/main.xml      notesData (JSON), notesVisible, initialized
    ui/main.qml          Symbol, Datenmodell, Speichern/Laden, Instantiator
    ui/NoteDialog.qml    ein Notizfenster (PlasmaCore.Dialog)
    scripts/             read_positions.sh + kwin_positions.js (Fensterpositionen unter Wayland)
    icons/               freenotes-symbolic.svg (nur Vorlage, das Symbol wird in main.qml gezeichnet)
    locale/<lang>/LC_MESSAGES/plasma_applet_org.chesi.freenotes.mo
translate/               template.pot, *.po, build_translations.py
install.sh
```

## Funktionsweise

* Jede Notiz ist ein `PlasmaCore.Dialog` ohne Hintergrund (`NoBackground`), den ein `Instantiator`
  pro Zeile des `ListModel` erzeugt. Plasmashell darf Fenster auch unter Wayland selbst
  positionieren, daher werden `x`/`y` direkt gesetzt und gespeichert.
* Verschieben: `DragHandler` in der Kopfzeile ruft `dlg.startSystemMove()` auf, KWin verschiebt das Fenster. Größe ändern: Griff unten rechts
  ändert `noteW/noteH` (das Fenster folgt der Größe des `mainItem`).
* Speichern: 600 ms nach der letzten Änderung (`saveTimer`) als JSON in `Plasmoid.configuration.notesData`.
* Das Kontextmenü ist ein eigenes Overlay im Notizfenster (kein Popup-Fenster), damit es unter Wayland
  nicht positioniert werden muss. Ist die Notiz zu niedrig, wird sie solange das Menü offen ist vergrößert.

## Speicherorte

1. Plasma-Konfiguration der Widget-Instanz (`notesData`)
2. `~/.local/share/freenotes/notes.json` (+ `.prev`), geschrieben über die „executable“-Engine
   (`mkdir`, `base64 -d`), gelesen beim Start, wenn (1) leer ist
3. `tools/rescue_notes.py` sucht zusätzlich in `~/.config/*appletsrc*`

## Datenformat (`notesData`)

```json
[{"id":"…","text":"…","color":"#FFF59D","x":200,"y":200,"w":280,"h":260,"fs":15}]
```

## Bekannte Grenzen

* Notizen gehören zur Widget-Instanz (siehe README).
* **Wayland:** Nach dem Verschieben durch KWin kennt die App die neue Position nicht von selbst. Sie wird deshalb per
  KWin-Skript (`contents/scripts/`, benötigt `busctl` und `journalctl`) ausgelesen. Schlägt das fehl, steht „Positionen lesen
  fehlgeschlagen“ im Tooltip des Symbols.
* Positionen sind absolute Bildschirmkoordinaten; bei geänderter Monitoranordnung kann eine Notiz außerhalb liegen
  (Abhilfe:
  `x`/`y` in `notesData` der Konfigurationsdatei anpassen).
* Ob eine Notiz im Vordergrund bleibt, entscheidet KWin (Fensterregeln können „Immer im Vordergrund“ erzwingen).

## Entwickeln / testen

```bash
kpackagetool6 -t Plasma/Applet -u plasmoid          # Update
plasmoidviewer -a plasmoid                          # Test ohne Plasma-Neustart (Paket plasma-sdk)
journalctl --user -f | grep -i freenotes            # QML-Fehler
```

## Änderungsprotokoll

- **1.41.0** – Qt-App: Liedtext-Funktion jetzt in normalen Notizen statt im separaten Fenster (aus 1.40.0, das entfällt): Notensymbol in der Titelleiste startet die Anzeige – nur bei leerer Notiz, immer nur eine Notiz gleichzeitig, aktive Notiz wird nicht synchronisiert und ist während der Anzeige schreibgeschützt; Stoppen oder Wechsel zu einer anderen Notiz leert die vorherige wieder. Aktuelle Zeile fett in Komplementärfarbe der Notiz markiert, Notiz scrollt mit (Teleprompter). Optionen „Online-Suche“ und „Einbetten“ bleiben in den Einstellungen. Das Notensymbol ist durchgestrichen, solange die Funktion in der Notiz inaktiv ist, und normal, sobald die Liedtext-Anzeige läuft (Hintergrund nur bei Hover). Haben die Lyrics Zeitstempel, steht hinter der Quelle „timed“ (z. B. „eingebettet · timed“); sind die lokalen Lyrics ungetimt, die Online-Treffer aber getimt, ersetzen letztere die lokalen in der Anzeige. Ist „Einbetten“ aktiv, wird dabei auch der Datei-Tag ersetzt – jedoch nur nach Inhaltsabgleich: Bei übereinstimmendem Text (Zeitstempel ignoriert) wird der ungetimte Tag durch den getimten ersetzt, bei abweichendem Inhalt bleibt die Datei unverändert. Auch der notiz-interne Player wird erkannt (direkte Meldung an den Controller, da er kein MPRIS spricht; beim Abspielen alle 500 ms Positions-Schübe für die Zeilenmarkierung) – spielend hat er Vorrang vor externen Playern. Der gewählte Zustand (welche Notiz die Liedtexte zeigt) bleibt über einen Neustart der App erhalten – die Notiz wird leer gespeichert und nach dem Start wieder mit Liedtext gefüllt, die ursprüngliche Sync-Einstellung der Notiz bleibt erhalten. Plasmoid: nur Versionsangleich.
- **1.40.0** – Qt-App: Neues Liedtext-Fenster (Tray-Menü „Liedtexte anzeigen“ und Einstellungen): Liedtexte des laufenden Players (MPRIS) aus eingebetteten Tags, einer .lrc/.txt-Datei daneben oder optional online (lrclib.net, abschaltbar); optional werden gefundene Texte in die Audiodatei geschrieben (vorhandene nie überschrieben). Synchronisierte Texte: aktuelle Zeile markiert, Anzeige folgt als Teleprompter. Plasmoid: nur Versionsangleich.
- **1.39.12** – Review-Fixes: Ungenutzte Einstellungsseite configAbout.qml entfernt (war seit 1.34.4 durch die Seite „Updates“ ersetzt); Sync akzeptiert nur noch HTTPS-Serveradressen und lehnt Adressen mit eingebetteten Zugangsdaten ab (das App-Passwort würde bei HTTP im Klartext übertragen); doppelter Kommentar im Schatten-Code bereinigt. Qt-App: gleiche Änderungen.
- **1.39.11** – Sync: Das Nextcloud-Passwort steht nicht mehr in Shell-Kommandos und damit nicht mehr in der Prozessliste (dort für alle lokalen Benutzer lesbar). Das Plasmoid übergibt es nicht mehr im Sync-Payload; nc_sync.py liest es über die Instanz-Kennung syncInstanceTag selbst aus der Plasma-Konfiguration (appletsrc) und ergänzt es lokal in settings.json (0600). Qt-App: gleiche Änderung.
- **1.39.10** – Datei- und Audio-Links im Home-Ordner (`file:///home/<Benutzer>/…`) sind benutzerunabhängig: Im Sync und in den Notes-App-Kopien stehen sie als `file://~/…`, jeder Rechner setzt seinen eigenen Home-Ordner ein. Pfade außerhalb des Home-Ordners und fremde Home-Pfade bleiben unverändert. Qt-App: gleiche Änderung.
- **1.39.9** – Musik-Player: Pfad-Tooltip kommt jetzt von der Notizfläche (die über dem Player liegt und die Maus abfängt), dadurch immer sichtbar, auch vor dem ersten Abspielen und nach einem Sync. Qt-App: gleiche Änderung.
- **1.39.8** – Musik-Player: Pfad-Tooltip über das Hover der Player-Fläche (MouseArea) statt HoverHandler; war nicht sichtbar. Qt-App: gleiche Änderung.
- **1.39.7** – Lösch-Warnung: Tooltip nutzt wieder die Standardschrift (war in Plasma zu klein). Qt-App: gleiche Änderung.
- **1.39.6** – Lösch-Warnung: nur das Wort „ALLEN“ in Großbuchstaben, Textfarbe wieder die des Themes (im Dunkelmodus lesbar). Qt-App: gleiche Änderung.
- **1.39.5** – Warn-Tooltip bei „Notiz löschen“ in Großbuchstaben, fett und rot. Qt-App: gleiche Änderung.
- **1.39.4** – „Notiz löschen“ bei synchronisierten Notizen mit Warn-Tooltip: Die Notiz verschwindet dann auf allen Geräten und in der Notes-App. Qt-App: gleiche Änderung.
- **1.39.3** – Musik-Player: Tooltip mit dem vollen Dateipfad (bei einem Abspielfehler zusätzlich mit der Fehlermeldung), damit man sieht, warum eine synchronisierte Notiz auf einem anderen Rechner nicht spielt. Qt-App: gleiche Änderung.
- **1.39.2** – Menüeintrag „Tabellen als Text bearbeiten“ entfernt (Tabellen lassen sich direkt in der Textfassung in der Notes-App bearbeiten). Qt-App: gleiche Änderung.
- **1.39.1** – Die Kopien für die Notes-App werden immer als `.txt` gespeichert (die Notes-App sperrt `.txt`-Dateien nicht). Bestehende `.md`-Kopien werden beim nächsten Abgleich automatisch in `.txt` umbenannt, sofern sie in der Notes-App nicht gerade geändert wurden; Import weiterhin für `.md` und `.txt`. Qt-App: gleiche Änderung.
- **1.39.0** – Notes-App-Abgleich pro Notiz: Im Notizmenü gibt es bei synchronisierten Notizen (und aktivem Notes-App-Abgleich in den Einstellungen) den Haken „Mit Notes-App abgleichen“ (Standard: an, auch für bestehende Notizen). Ohne Haken wird die Notiz nicht als `.md` gespiegelt (vorhandene Datei wird entfernt), bleibt aber normal mit Nextcloud synchronisiert. Das Bildverbot gilt nur noch für Notizen mit gesetztem Haken. Die Einstellung gilt pro Gerät. Qt-App: gleiche Änderung.
- **1.38.5** – Fehler behoben: Beim Ziehen eines Bildes aus einer Notiz in eine synchronisierte Notiz (bei aktivem Notes-App-Abgleich) wurde die Bilddatei gelöscht, das Bild fehlte dann auch in der Quellnotiz. Jetzt bleibt das Bild in der Quellnotiz, die Zielnotiz zeigt nur den Hinweis. Qt-App: gleiche Änderung.
- **1.38.4** – Qt-Einstellungen: die Schnellauswahl-Farbpunkte unter der Textfarbe entfernt (dafür gibt es den Farbwähler). Plasmoid: nur Versionsnummer angeglichen.
- **1.38.3** – Notizmenü aufgeräumt: Rückgängig/Ausschneiden/Kopieren/Einfügen/Alles auswählen als Symbolleiste in einer Zeile (mit Tooltips); „Positionen speichern“ und „Alle Notizen ausblenden“ nur noch im Hauptmenü; „Notiz leeren“ steht direkt vor „Notiz löschen“. Qt-App: gleiche Änderung.
- **1.38.2** – Bei aktivem Notes-App-Abgleich nehmen synchronisierte Notizen keine neuen Bilder mehr an (Einfügen, Ziehen, Zwischenablage); stattdessen erscheint ein Hinweis. Ohne Notes-App-Abgleich und bei Notizen ohne Sync bleiben Bilder möglich. Qt-App: gleiche Änderung.
- **1.38.1** – Bild doppelt nach dem Entsperren: Der Alt-Text von Bildern (`![name](…)` gegenüber `![](…)`) zählt beim Abgleich nicht mehr als Unterschied, daher kein Konflikt-Block mit doppeltem Bild. Qt-App: gleiche Änderung.
- **1.38.0** – Neue Notizen aus der Notes-App: Neue `.md`- oder `.txt`-Dateien im Ordner `FreeStickyNotes` (Kategorie in der Notes-App) erscheinen als neue Haftnotizen (mit Abgleich). Bilder, die die Notes-App selbst einfügt (`.attachments.<ID>/Name`), werden mitgeholt. `.txt`-Notizen behalten ihre Endung. Qt-App: gleiche Änderung.
- **1.37.42** – Konflikte: nur die abweichenden Stellen werden untereinander geschrieben – erst die lokale Fassung, dann eine Zeile `------ Notes App -------` (bzw. `------ Anderes Gerät -------`), dann die Fassung der anderen Seite; gleiche Zeilen und reine Formatunterschiede (fett, leere Tabellenzellen) bleiben einfach. Qt-App: gleiche Änderung.
- **1.37.41** – Konflikte (beide Seiten gleichzeitig geändert): ähnliche Fassungen werden jetzt zeilenweise vereinigt (gemeinsame Zeilen einmal; bei abweichenden Zeilen gewinnt die Serverfassung, nur lokal vorhandene Zeilen bleiben erhalten) statt die ganze Notiz unter einer Trennlinie `---` zu verdoppeln. Nur stark abweichende Fassungen werden weiterhin untereinander gestellt. Qt-App: gleiche Änderung.
- **1.37.40** – Tabellen bearbeiten: Kontextmenü „Tabellen als Text bearbeiten“ zeigt Tabellen als `|a|b|`-Zeilen (Zeilen/Spalten ergänzen oder löschen); beim Verlassen der Notiz oder nach einer Leerzeile werden sie wieder zur Tabelle. Qt-App: gleiche Änderung.
- **1.37.39** – Tabellen in lokalen Notizen: Zeilen der Form `|a|b|` (zwei oder mehr hintereinander, eine `|---|`-Trennzeile ist optional) werden beim Verlassen der Notiz oder nach einer Leerzeile darunter in eine Tabelle umgewandelt (erste Zeile = Kopf). Qt-App: gleiche Änderung.
- **1.37.38** – Tabellen: von LibreOffice geschriebene Trennzeilen (`| - | - |`) werden erkannt und nicht mehr als Zeile angezeigt. Bilder: Der Link in der `.md` ist jetzt der kürzeste relative Weg zum Bilderordner (liegt der Sync-Ordner im Notes-Ordner, einfach `images/NAME`), damit auch die Notes-App (Android/Web) das Bild findet. Qt-App: gleiche Änderung.
- **1.37.37** – Tabellen: Zeilen der Form `|1|2|3|` brauchen keine Trennzeile mehr; die App ergänzt sie beim Schreiben der `.md` (damit LibreOffice/Notes-App eine Tabelle zeigen) und entfernt sie beim Einlesen wieder. Aus der Datei eingelesene Tabellen erscheinen in der Haftnotiz als Tabelle. Qt-App: gleiche Änderung.
- **1.37.36** – Markdown-Tabellen (`| a | b |` mit `|---|---|`) aus der Notes-App/LibreOffice werden in der Haftnotiz als Tabelle dargestellt (erste Zeile = Kopf) und beim Speichern wieder als Markdown-Tabelle geschrieben; Tabellenzeilen bleiben in der Datei zusammen. Qt-App: gleiche Änderung.
- **1.37.35** – Gesperrte Datei im Notes-App-Spiegel wird nach ca. 20 s automatisch erneut versucht (statt erst beim nächsten Vollabgleich). Qt-App: gleiche Änderung.
- **1.37.34** – Notes-App-Spiegel: Von Nextcloud gesperrte Dateien (HTTP 423, z. B. in LibreOffice geöffnet oder hängende Sperre) werden übersprungen und beim nächsten Abgleich erneut versucht; der Notizabgleich selbst bleibt davon unberührt. Qt-App: gleiche Änderung.
- **1.37.33** – Fehlersuche: HTTP-Fehler nennen jetzt Methode und Pfad; Fehler des Notes-App-Abgleichs werden zusätzlich in `mirror-error.log` im Datenordner protokolliert. Qt-App: gleiche Änderung.
- **1.37.32** – Menü: Schaltfläche „Nummerierte Liste“ (1. 2. 3.; Enter setzt die Nummerierung fort, leere Zeile beendet sie). Qt-App: gleiche Änderung.
- **1.37.31** – Menü: Tooltips für die Formatierungs-Schaltflächen (Fett, Kursiv, Überschrift, Aufzählung, Checkbox, Durchgestrichen) und die Schriftgrößen-Schaltflächen; die Bild-Schaltfläche (Einfügen weiter über „Einfügen“ bzw. Strg+V) ist durch „Durchgestrichen“ (`~~`) ersetzt. Qt-App: gleiche Änderung.
- **1.37.30** – Markdown-Formatierungen vollständig abgeglichen (Notes-App/LibreOffice ↔ Haftnotiz): `**fett**`, `*kursiv*`, `~~durchgestrichen~~`, `` `Code` ``, `__fett__`/`_kursiv_`, Überschriften `#`/`##`/`###` (jetzt auch in der Gegenrichtung: in der Haftnotiz erzeugte Überschriften stehen in der Datei als `#`), Listen und Checkboxen mit Einrückung, Links, Bilder. Zitate (`>`), Trennlinien, Tabellen und Codeblöcke bleiben als Text unverändert erhalten. Qt-App: gleiche Änderung.
- **1.37.29** – Notes-App-Spiegel: Checkboxen (`- [ ]`/`- [x]` ↔ ☐/☑), Listen (`- ` ↔ •) und Überschriften (`#`/`##`/`###` aus Notes-App/LibreOffice werden in der Haftnotiz als Überschrift dargestellt) werden beim Einlesen umgesetzt; Dateien mit Listen/Überschriften werden nicht mehr nur wegen ihrer Formatierung neu geschrieben. Hinweis: in der Haftnotiz erzeugte Überschriften landen als `**fett**` in der Datei. Qt-App: gleiche Änderung.
- **1.37.29** – Französisch: „Schrift“ jetzt „Écriture“ statt „Police“. Qt-App: nur Versionsnummer angeglichen.
- **1.37.28** – Sync-Wolke pulsiert deutlicher (stärkeres Ausblenden und leichtes Mitwachsen); Klick löst „Jetzt synchronisieren“ aus (statt Einstellungen zu öffnen); Tooltip „Neue Notiz“ am „+“. Qt-App: gleiche Änderungen.
- **1.37.27** – Notes-App-Spiegel: Dateien, die in der Notes-App oder in LibreOffice anders formatiert gespeichert wurden (einfache Umbrüche, zwei Leerzeichen am Zeilenende), werden nach dem Einlesen im Standardformat (eine Zeile = ein Absatz) neu geschrieben; vorher blieb das alte Format dauerhaft bestehen. Qt-App: nur Versionsnummer angeglichen.
- **1.37.26** – Notes-App-Spiegel: von LibreOffice maskierte Sonderzeichen (`\#`, `\*`, `\_` …) werden beim Einlesen wieder entmaskiert. Qt-App: nur Versionsnummer angeglichen.
- **1.37.25** – Notes-App-Spiegel: Jede Zeile der Notiz wird in der `.md`-Datei ein eigener Absatz (Leerzeile dazwischen), weil LibreOffice einfache Zeilenumbrüche sonst zu einem Absatz zusammenzieht. Beim Einlesen wird zurückgewandelt; ältere Dateien mit einfachen Umbrüchen bleiben lesbar. Qt-App: nur Versionsnummer angeglichen.
- **1.37.24** – Notes-App: Wird die erste Zeile (also der Dateiname) in der Notes-App umbenannt und ist für die Datei noch keine Datei-ID gemerkt (Dateien aus der Zeit vor 1.37), wird die umbenannte Datei jetzt am ähnlichen Text erkannt und übernommen; die alte Datei bleibt nicht mehr zurück und es entsteht keine zweite Fassung. Plasmoid und Qt-App nutzen dasselbe Sync-Skript.
- **1.37.23** – Qt-App (X11): Tray-Symbolfarbe „Automatisch“ springt nicht mehr bei mehreren Bildschirmen und wechselndem Hintergrundbild: Die Leiste wird einmal über alle Bildschirme gesucht (nur sehr gleichmäßige Ränder zählen), ihr Rand wird gemerkt und danach nur noch dort gemessen; die Farbe wechselt erst nach zwei gleichen Messungen hintereinander. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.22** – Abgleich-Einstellung: „Abgleich alle … Minuten“ heißt jetzt „Vollständiger Abgleich alle … Minuten“ mit Tooltip (Sicherheitsnetz; Änderungen werden ohnehin nach ca. 20 s bemerkt und ca. 45 s nach dem Bearbeiten gesendet); Standard 30 statt 10 Minuten (nur für neue Installationen ohne gespeicherten Wert; Schema-Änderung: Plasma-Neustart `plasmashell --replace`). Übersetzungen in allen 10 Sprachen.
- **1.37.21** – Qt-App und `update.sh`: Der Atom-Feed von GitHub führt die `qt-v…`-Releases nicht auf. Die Update-Prüfung nimmt dann die `v…`-Versionen aus dem Feed und prüft per HEAD-Anfrage auf `github.com`, ob es dazu die Datei `FreeStickyNotes-Qt-<Version>.zip` gibt. Keine API-Anfragen mehr im Normalfall. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.20** – Plasmoid: Auch die Update-Prüfung des Plasmoids fragt zuerst den Atom-Feed der Release-Seite ab (zählt nicht zum Anfragelimit der GitHub-API), die API ist nur noch Rückfall. Qt-App: nur Versionsnummer angeglichen.
- **1.37.19** – Qt-App und `update.sh`: Die Update-Prüfung fragt zuerst den Atom-Feed der Release-Seite (`releases.atom`) ab, der nicht zum Anfragelimit der GitHub-API (60 pro Stunde ohne Anmeldung) zählt; die API ist nur noch Rückfall. Behebt „Prüfung fehlgeschlagen“ bei erreichtem Limit. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.18** – Qt-App: Bei „Prüfung fehlgeschlagen“ zeigt ein Tooltip (Maus über den Link) die technische Fehlermeldung, z. B. ein GitHub-Limit. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.17** – Qt-App: Tray-Symbol-Dateien (`tray-icon-<farbe>.svg`) werden nicht mehr gelöscht, sondern nur bei Bedarf geschrieben; der Farbwechsel im Tray-Menü sollte damit nicht mehr verzögert beim Tray ankommen. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.16** – Qt-App: Auf der Seite „Über“ gibt es einen Knopf „Nach Updates suchen …“ für eine sofortige Prüfung. Plasmoid: nur Versionsnummer angeglichen (dort gibt es den Knopf schon).
- **1.37.15** – Qt-App (X11): Symbolfarbe „Automatisch“ funktioniert auch, wenn die Leiste keinen Platz reserviert: Es werden oberer und unterer Bildschirmrand gemessen, der gleichmäßigere (die Leiste) entscheidet; reines Schwarz (nicht lesbare Bereiche) wird ignoriert. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.14** – Qt-App (X11): Symbolfarbe „Automatisch“ erkennt die Leiste auch dann, wenn das Tray (Statusnotifier) keine Symbolposition liefert: Dann wird am Bildschirmrand gemessen, an dem die Leiste Platz reserviert. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.13** – Qt-App: Das Tray-Symbol ist jetzt eine echte SVG-Datei (`tray-icon-<farbe>.svg` im Datenordner) statt vorgerechneter Pixelbilder; der Tray rendert sie in seiner eigenen Größe. Linienstärke wieder 9. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.12** – Qt-App: Linien des Tray-Symbols dicker (11 statt 8,5 von 100), damit die Kantenglättung bei 16–24 px das Weiß/Schwarz nicht grau wirken lässt. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.11** – Qt-App: Tray-Symbol ohne Transparenz gezeichnet, „Weiß“/„Schwarz“ sind jetzt wirklich `#ffffff`/`#000000` (vorher leicht abgedunkelt). Plasmoid: nur Versionsnummer angeglichen.
- **1.37.10** – Qt-App (X11): Symbolfarbe „Automatisch“ liest jetzt die Helligkeit der Leiste hinter dem Tray-Symbol vom Bildschirm (weiß auf dunkler, schwarz auf heller Leiste; Neuprüfung jede Minute). Ist das nicht möglich (z. B. Wayland), bleibt es bei der Textfarbe des Themes. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.9** – Qt-App: Die Farbe des einfarbigen Tray-Symbols ist im Tray-Menü wählbar (Symbolfarbe im Infobereich: Automatisch = Textfarbe des Themes, Weiß für dunkle Leisten, Schwarz für helle); die Wahl steht in `tray-color.txt` im Datenordner. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.8** – Qt-App: Das Symbol im Systemabschnitt ist jetzt wie beim Plasmoid das einfarbige Umriss-Symbol (Textfarbe des Themes; `FSN_TRAY_COLOR=#rrggbb` überschreibt die Farbe). Das bunte Anwendungssymbol (Fenster, Starter) bleibt unverändert. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.7** – Qt-App: Das Symbol im Systemabschnitt (X11/Xfce) verwendet jetzt wie das Plasmoid das Theme-Symbol `org.chesi.freenotes` (Datei nur als Rückfall). Plasmoid: nur Versionsnummer angeglichen.
- **1.37.6** – Update-Prüfung der Qt-App und `update.sh`: Die GitHub-Release-Liste enthielt die `qt-v…`-Releases teils nicht (Meldung „Prüfung fehlgeschlagen“, obwohl das Release existiert). Wird dort keines gefunden, werden jetzt die Tags direkt abgefragt und das passende Release einzeln geladen. Plasmoid: nur Versionsnummer angeglichen.
- **1.37.5** – Bilder: Notizen, deren Bild-Pfad nur noch `images/NAME` lautete (Rest aus früheren Fassungen der Notes-App-Übernahme), zeigen das Bild wieder; der Pfad wird beim nächsten Abgleich auf den lokalen Bilderordner umgebogen. Plasmoid und Qt-App nutzen dasselbe Sync-Skript.
- **1.37.4** – Abgleich: Konflikt-Zusammenführung (beide Seiten geändert) vergleicht den Text jetzt ohne Leerraum und führt nie zusammen, wenn eine Fassung die andere schon enthält. Ursache der endlosen Verdopplung mit Trennlinien bei mehreren Rechnern: Notes-App-Übernahme auf einem Rechner und von der App neu erzeugtes HTML auf dem anderen galten als Konflikt. Plasmoid und Qt-App nutzen dasselbe Sync-Skript.
- **1.37.3** – Notes-App: Schutz gegen Endlos-Zusammenführung. Vergleiche ignorieren jetzt jeden Leerraum (die App erzeugt den Text aus dem HTML mit anderen Leerzeilen, das galt fälschlich als „beide Seiten geändert“ und hängte bei jedem Abgleich eine weitere Kopie mit Trennlinie an). Enthält eine Fassung die andere schon, wird nie zusammengeführt/verdoppelt. Plasmoid: gleiche Änderung im Sync-Skript.
- **1.37.2** – Notes-App: Bild-Links, die ein externer Editor (z. B. LibreOffice) auf `images/NAME` gekürzt hat, werden beim Zurückholen wieder als Bild erkannt (vorher stand der Link als Text in der Haftnotiz); die Datei wird danach mit dem korrekten relativen Link neu geschrieben. Plasmoid: gleiche Änderung im Sync-Skript.
- **1.37.1** – Einstellungen (Synchronisation): Hinweistexte zu App-Passwort und Notes-App-Ordner stehen jetzt als Tooltips an den Feldern; Beschriftung der Notes-App-Checkbox verkürzt, Felder weiten das Fenster nicht mehr auf (Qt/X11: Inhalt war rechts abgeschnitten). Plasmoid: nur Versionsnummer und Tooltips angeglichen.
- **1.37.0** – Notes-App jetzt in beide Richtungen: Ändert man den Text einer gespiegelten `.md`-Datei in der Notes-App, wird er in die Haftnotiz übernommen (auch auf den anderen Rechnern). Umbenennen in der Notes-App wird über die Datei-ID erkannt, reine Leerzeichen-/Zeilenende-Änderungen werden ignoriert, Bilder-Links werden zurückgewandelt. Wurden Haftnotiz und Datei beide geändert, werden sie zusammengeführt (nichts geht verloren). Die Schnellabfrage (alle 20 s) erkennt Änderungen im Notes-Ordner. Formatierung wie fett/kursiv/Links bleibt über die Markdown-Schreibweise erhalten, Farbe und Größe bleiben unverändert; neue Notizen aus der Notes-App werden nicht importiert.
- **1.36.6** – Notes-App-Kopie: Bilder stehen in der `.md`-Datei als eigener Absatz (Leerzeile davor und danach), damit sie z. B. in LibreOffice/Markdown-Anzeigen in einer neuen Zeile erscheinen statt mitten im Text; ein Bild in der ersten Zeile zählt nicht mehr als Dateititel.
- **1.36.5** – Notes-App-Kopie, zwei Rechner gleichzeitig: Reagieren beide PCs im selben Moment auf eine Änderung (z. B. Titel umbenannt), legte der zweite eine Doppel-Datei mit ID-Kürzel an, weil die Datei des ersten noch nicht im gemeinsamen Stand stand. Jetzt wird eine gleichnamige Datei mit identischem Inhalt übernommen statt dupliziert, und ein veralteter `mirror.json`-Stand wird beim Speichern mit dem des anderen Rechners zusammengeführt. Bereits vorhandene überzählige `.md`-Dateien werden nicht automatisch gelöscht (siehe Hinweis in der Anleitung: in der Notes-App von Hand entfernen, die in `mirror.json` genannte Datei behalten).
- **1.36.4** – Notes-App-Kopie: Eine `.md`-Datei gilt auch dann als unverändert (und wird bei Titeländerung umbenannt bzw. aktualisiert), wenn sich nur ihr ETag geändert hat, der Inhalt aber noch dem entspricht, was wir geschrieben haben (z. B. nach dem Öffnen/Speichern in der Notes-App). Nur echte Inhaltsänderungen in der Notes-App werden weiterhin nicht überschrieben.
- **1.36.3** – Notes-App-Kopie mit mehreren Rechnern: Der Stand (welche `.md`-Datei zu welcher Notiz gehört) liegt jetzt zusätzlich als `mirror.json` im Sync-Ordner auf dem Server. Vorher legte jeder Rechner seine eigenen Dateien an (dieselbe Notiz erschien doppelt, z. B. „test“ und „test (abc123)“, und beim Umbenennen wurden beide umbenannt). Jetzt teilen sich alle Rechner dieselben Dateien; eigene frühere Doppel werden beim ersten Abgleich nach dem Update entfernt, sofern in der Notes-App nicht verändert. Dateien werden nur noch gelöscht, wenn die Notiz überall verschwunden ist (nicht, wenn sie auf einem Rechner nur vom Abgleich ausgenommen ist). Dateinamen bleiben stabil, auch wenn ein anderer Rechner nur einen Teil der Notizen kennt.
- **1.36.2** – Notes-App-Kopie: Bilder in Notizen erscheinen als relativer Markdown-Link auf das Bild im Sync-Ordner (`../../<Sync-Ordner>/images/…`) statt als `img:`-Platzhalter. Die Bilder selbst werden nicht kopiert. Ob die Notes-App den Link anzeigt, hängt von ihrer Version ab.
- **1.36.1** – Sync-Status zeigt jetzt eine zweite Zeile „Notes-App: nicht aktiv / N geschrieben, M unverändert gelassen / Fehler …“, damit man sieht, ob und warum die Spiegelung in die Notes-App läuft (neue Texte in allen 10 Sprachen).
- **1.36.0** – Neu: Einstellung „Text zusätzlich in die Notes-App kopieren (einseitig)“ (Sync-Seite, Standard aus). Der Text der abgeglichenen Notizen wird als `.md`-Dateien in `<Notes-Ordner>/FreeStickyNotes/` geschrieben (Nextcloud-Notes-App zeigt sie als Kategorie). Es werden nur eigene Dateien angelegt, umbenannt oder gelöscht (Stand in `sync-state.json`); vorhandene Notes-App-Notizen und fremde gleichnamige Dateien bleiben unberührt, in der Notes-App geänderte Dateien werden nicht überschrieben. Farbe, Größe und Bilder werden nicht übertragen. Neue Texte in allen 10 Sprachen. Qt-App: gleiche Funktion und Einstellung; außerdem Layout-Fix auf dem Tab „Sync“ (Hinweistext stand schmal in der linken Spalte, solange noch kein Abgleich gelaufen war).
- **1.35.9** – Menüeintrag „Sync note“ in allen Sprachen ohne „diese“ (kürzer).
- **1.35.8** – Menüeintrag deutsch „Notiz synchronisieren“ (ohne „Diese“).
- **1.35.7** – Nur Versionsnummer angeglichen (Änderung betrifft die Qt-App).
- **1.35.6** – Nur Versionsnummer angeglichen (Änderung betrifft die Qt-App).
- **1.35.5** – Sync-Wolke als SVG (Data-URL, Farbe passend zum Text) statt als gezeichneter Pfad: wird von Qt selbst geglättet und ist unabhängig vom Grafiktreiber scharf.
- **1.35.4** – Nur Versionsnummer angeglichen (Änderung betrifft die Qt-App).
- **1.35.3** – Sync-Wolke glatter gezeichnet (Kurven-Renderer bzw. Mehrfach-Abtastung statt skaliertem Pfad, vorher verpixelt).
- **1.35.2** – Sync-Wolke in der Titelleiste jetzt als Umriss im Stil der anderen Symbole, Klick öffnet die Einstellungen. Behoben: Das Nextcloud-App-Passwort ging bei Updates verloren (wurde nicht in der Einstellungs-Sicherung `settings.json` abgelegt; Datei jetzt nur für den Benutzer lesbar). Nach dem ersten Update auf diese Version das Passwort einmal neu eingeben.
- **1.35.1** – Schatten-Rand schmaler (14 statt 26 px, 12 Schichten): deutlich weniger Fläche um die Notiz, die Klicks abfängt. Qt-App: nur Versionsnummer angeglichen.
- **1.35.0** – Neu: Sync-Anzeige in der Titelleiste. Notizen, die abgeglichen werden, zeigen rechts im Titel eine kleine Wolke: grau = Sync aktiv, pulsierend = läuft gerade, rot mit „!“ = letzter Abgleich fehlgeschlagen (Tooltip nennt den Zustand). Notizen ohne Sync-Haken oder bei ausgeschaltetem Sync zeigen nichts. Neue Texte „Sync active“ und „Sync failed – see settings“ in allen 10 Sprachen.
- **1.34.5** – Nur Versionsnummer angeglichen (Änderung betrifft das Tray-Menü der Qt-App).
- **1.34.4** – Die Einstellungsseite „Über“ aus 1.34.2 heißt jetzt „Updates“ (`configUpdates.qml`, Icon `system-software-update`), weil Plasma selbst eine Seite „Über“ (Version, Webseite, Lizenz, Autoren) anlegt und es sonst zwei davon gab. Die doppelte Versionsanzeige ist entfernt; neuer Text „Updates“ in allen 10 Sprachen (statt „Version:“).
- **1.34.3** – Nur Versionsnummer angeglichen (Änderung betrifft die Einstellungen der Qt-App).
- **1.34.2** – Der Abschnitt „Über“ (Version, Update-Stand, automatische Prüfung) ist nicht mehr unten in „Allgemein“, sondern eine eigene Einstellungsseite „Über“ (neue Datei `configAbout.qml`, dritte Kategorie in `config.qml`). Neuer Text „Version:“ in allen 10 Sprachen.
- **1.34.1** – Der Versionseintrag im Plasmoid-Menü öffnet wieder direkt die Einstellungen (wie vor 1.33.7); das extra Fenster „Über“ aus 1.33.7 ist entfernt (`UpdateNotifier.qml`). Bei neuer Version startet der Eintrag weiterhin gleich die Installation.
- **1.34.0** – Plasmoid und Qt-App haben ab jetzt immer dieselbe Versionsnummer (die Qt-App sprang von 1.23.0 auf 1.34.0). Neu: Schnellabfrage für Änderungen vom anderen Rechner. Alle 20 s (wenn ein Intervall > 0 eingestellt ist) wird nur der ETag des Server-Ordners `notes/` abgefragt (PROPFIND Depth 0); hat er sich geändert, folgt sofort ein Abgleich. Änderungen erscheinen so nach etwa 20 s statt erst im Intervall. `nc_sync.py`: Modus `probe`, `Dav.folder_etag()`, ETag im Zustand (`tree`); eigene Uploads lösen keinen zusätzlichen Abgleich aus. Getestet gegen den simulierten WebDAV-Server und End-to-End in der Qt-App.
- **1.33.7** – Fix: Notizen erschienen nach Aus-/Einblenden und nach dem Ändern der Größe an der alten Position. Ursache: `dlg.x/y` wurde beim Start fest gesetzt (Bindung an das Modell weg) und blieb auf dem Startwert, weil KWin das Fenster verschiebt; `commitGeometry()` schrieb diesen veralteten Wert zurück ins Modell. Jetzt speichert `commitGeometry()` nur noch die Größe, und beim Ausblenden wird `dlg.x/y` aus dem Modell nachgezogen. Außerdem zeigen „Website“ (Plasma-Info) und die Qt-Info auf die GitHub-Projektseite statt auf chesi.net.
- **1.33.7** – Der Versionseintrag im Plasmoid-Menü („Über – Version x.y.z“) öffnet jetzt ein Fenster „Über“ (in `UpdateNotifier.qml`) mit Version, Update-Stand (Installieren, erneut prüfen) und der Einstellung für die automatische Prüfung, statt die Einstellungen zu öffnen. Bei verfügbarer neuer Version installiert der Menüeintrag weiterhin direkt. Neue Texte: „About – version %1“, „Version %1“ (alle 10 Sprachen).
- **1.33.6** – Fix: Beim Ausblenden aller Notizen werden zuerst die Fensterpositionen gelesen (unter Wayland melden die Fenster sie nicht von selbst); vorher gingen Verschiebungen seit dem letzten Lesen (alle 30 s) verloren und die Notizen erschienen an alter Stelle wieder. Ausgeblendet wird, sobald die Positionen gelesen sind (spätestens nach 3 s). Neu: `hidePending`/`finishHide()` in `main.qml`.
- **1.33.5** – Abgleich: Bei einem Konflikt (Notiz auf zwei Rechnern gleichzeitig geändert) entsteht keine zweite Notiz mehr; die Texte werden in derselben Notiz zusammengeführt (Serverfassung, Trennlinie, lokale Fassung). Unterscheiden sich nur Formatierung oder Farbe, gewinnt die Serverfassung. `nc_sync.py`: neue Funktion `merge_content`.
- **1.33.4** – Abgleich: Eine Änderung, die während eines laufenden Abgleichs kam (oder wenn dieser hing), ging bis zum nächsten Intervall verloren; sie wird jetzt nach dem laufenden Durchgang automatisch nachgeholt.
- **1.33.3** – Klick auf ein eingefügtes Bild öffnet es im Standardprogramm (Bildbetrachter); Ziehen verschiebt das Bild weiterhin.
- **1.33.2** – Fix: Plasmoid lud nicht („Cannot assign object of type Connections to property of type QQuickItem“): Das `Connections`-Objekt für den Nextcloud-Abgleich saß direkt im `PlasmaCore.Dialog` und liegt jetzt im Inhalt der Notiz.
- **1.33.1** – Die Nextcloud-Einstellungen liegen auf einer eigenen Seite „Synchronisation“ (neue Datei `configSync.qml`, Kategorie in `config.qml`) statt unten in „Allgemein“.
- **1.33.0** – Abgleich mit Nextcloud pro Notiz: Eintrag „✓ Diese Notiz synchronisieren“ im Notiz-Menü (neue Notizen standardmäßig aus, vom Server geladene an, ältere Notizen an, wenn der Abgleich schon aktiv war). Nicht markierte Notizen werden weder hoch- noch heruntergeladen noch auf dem Server gelöscht (neues Feld `sy` in den Notizdaten, `skip`-Liste an `nc_sync.py`).
- **1.32.0** – Neu: Abgleich der Notizen mit Nextcloud (WebDAV). Einstellungen → „Mit Nextcloud synchronisieren“ (Adresse, Benutzer, App-Passwort, Ordner, Intervall), „Jetzt synchronisieren“ im Plasmoid-Menü und im Notiz-Menü. Eine Datei pro Notiz in `<Ordner>/notes/`, Bilder in `<Ordner>/images/`; abgeglichen werden Text, Formatierung, Farbe, Schriftgröße und Bilder (Position, Größe, Pin bleiben pro Rechner). Zusammenführung pro Notiz mit Konfliktkopie statt Überschreiben, Löschungen werden weitergegeben. Neues Skript `contents/scripts/nc_sync.py` (Standardbibliothek). Neue Einstellungsschlüssel: `syncEnabled`, `syncUrl`, `syncUser`, `syncPassword`, `syncFolder`, `syncInterval`, `syncRequest`, `syncStatus`. Mit Test gegen einen simulierten WebDAV-Server (Ersteinrichtung, Änderung, Konflikt, Löschen, Bilder, falsches Passwort, Server weg).
- **1.31.2** – Schatten nur noch außerhalb des Blatts (Loch in Blattform): bei eingestellter Transparenz scheint nicht mehr der Schatten durchs Blatt und färbt die Notiz grau.
- **1.31.1** – Schriftgröße im Notiz-Menü: statt „Größerer/Kleinerer Text“ eine Zeile „−  Schrift 15  +“ (Menü bleibt offen, aktuelle Größe wird angezeigt).
- **1.31.0** – Zusätzliche Notizfarbe Weiß im Farbmenü der Notiz (Farbfelder dafür etwas kleiner). Neue Notizen durchlaufen weiterhin nur die ersten sieben Farben.
- **1.30.3** – Transparenz: Der Schatten um die Notiz wird im gleichen Maß durchscheinend wie das Blatt.
- **1.30.2** – Transparenz: Die umgeblätterte Ecke (Klappe samt Schatten) bleibt wieder deckend; nur Blatt und Kopfzeile werden durchscheinend.
- **1.30.1** – Transparenz: Die umgeblätterte Ecke (samt Schatten) wird jetzt ebenfalls durchscheinend und wirkt nicht mehr deckend.
- **1.30.0** – Neue Einstellung „Transparenz“ (0–90 %) unter „Farbintensität“: macht das Notizpapier (Blatt, Kopfzeile) durchscheinend, der Text bleibt deckend.
- **1.29.1** – Neuer Eintrag „Notiz leeren“ im Rechtsklick-Menü der Notiz (entfernt den gesamten Inhalt; mit „Rückgängig“ wiederherstellbar).
- **1.29.0** – Update-Eintrag im Kontextmenü des Plasmoids (Rechtsklick), wie im Tray-Menü der Qt-App: „Update verfügbar: Version X – jetzt installieren“ (Klick startet das Update), „Aktuell – Version X“ (Klick öffnet die Einstellungen) bzw. „Nach Updates suchen …“ (Klick sucht nur und zeigt das Ergebnis im Eintrag). Der Stand wird beim Öffnen des Menüs erneuert, wenn die letzte Prüfung länger als 5 Minuten her ist. Die automatische Prüfung startet 15 s statt 45 s nach dem Start und meldet ihr Ergebnis auch an den Menüeintrag.
- **1.28.4** – Farbwähler: behält immer die volle Breite (244 px); ist die Notiz schmaler, wird sie – wie beim Kontextmenü – nur solange der Picker offen ist verbreitert (und bei Bedarf erhöht) und danach auf die ursprüngliche Größe zurückgesetzt. Die kompakte Darstellung aus der Vorversion entfällt. Gespeichert wird währenddessen die eigentliche Größe der Notiz.
- **1.28.3** – Fehler behoben: Der Farbwähler wurde in schmalen Notizen rechts abgeschnitten (feste Breite 244 px). Das Popup passt seine Breite jetzt der Notiz an (mindestens 170 px); in schmaler Form entfällt die Alt/Neu-Vorschau, damit „Übernehmen“ und ✕ sichtbar bleiben.
- **1.28.2** – Fehler behoben: Wurde ein Bild (per Drag & Drop oder Einfügen) hinter Text in derselben Zeile abgelegt, ließ sich die Zeile darüber nicht mehr ganz markieren (der letzte Buchstabe blieb aus, weil Qt beim Umbruch vor dem Bild die Position vor dem Zeichen liefert). Bilder bekommen jetzt einen Zeilenumbruch davor und ein Absatzende dahinter (der bisherige `"\n"`-Einschub danach war wirkungslos, weil `insert()` im Rich-Text-Modus HTML erwartet); beim Verschieben eines Bildes wird dieser Umbruch mit entfernt. Bereits vorhandene Bilder in Notizen bleiben unverändert – Bild einmal herausziehen und wieder ablegen (oder Enter vor dem Bild drücken), dann ist die Zeile davor wieder vollständig markierbar.
- **1.28.1** – Sechs weitere Sprachen: Spanisch (es), Portugiesisch/Brasilien (pt_BR), Niederländisch (nl), Polnisch (pl), Japanisch (ja), Chinesisch/vereinfacht (zh_CN) – alle Oberflächentexte, Plasmoid-Name und -Beschreibung. Quelle der neuen Übersetzungen: `translate/extra_langs.py` (wird von `build_translations.py` eingelesen; Pluralformen je Sprache, Polnisch mit drei, Japanisch/Chinesisch mit einer Form).
- **1.28.0** – Farbwähler: Markiert man in einer Notiz einen Farbwert (`#rgb`, `#rrggbb`, `#rrggbbaa`; ein Doppelklick auf die Ziffern genügt), erscheint nach kurzer Pause ein Popup mit Farbfläche, Farbtonregler, ggf. Deckkraftregler, Hex-Feld und Vorher/Nachher-Vorschau; „Übernehmen“ (Enter) ersetzt den markierten Text, ✕/Esc schließt, Rechtsklick auf das Hex-Feld: Kopieren/Einfügen. Neue Datei `plasmoid/contents/ui/ColorPicker.qml` (reines QtQuick, eigenes Overlay statt Popup-Fenster). Übersetzung de/da/it/fr.
- **1.27.1** – Update-Meldung: jede neue Version wird einmal pro Sitzung gemeldet (nach einem Neustart von Plasma wieder), statt nur ein einziges Mal; Einstellung `lastUpdateNotified` entfällt.
- **1.27.0** – Automatische Update-Prüfung mit Benachrichtigung: 45 s nach dem Start und danach alle 12 Stunden (`UpdateNotifier.qml`, `update.js`); neue Version wird als Plasma-Benachrichtigung mit Schaltfläche „Jetzt installieren“ gemeldet (Rückfall: `notify-send`), jede Version nur einmal. Abschaltbar: Einstellungen → „Automatisch nach Updates suchen“ (`autoUpdateCheck`, `lastUpdateNotified`). Die Prüfung der Einstellungen nutzt dieselbe `update.js`. Übersetzungen de/da/it/fr.
- **1.26.0** – Update direkt aus den Einstellungen: der Abschnitt „Über“ zeigt „Version X verfügbar – jetzt installieren“ bzw. „Neueste Version bereits installiert“ (Abfrage der GitHub-Releases, Tag `vX.Y.Z`). Klick lädt das passende ZIP nach /tmp und führt `update.sh --download plasmoid` aus (losgelöst von Plasma, Log: /tmp/fsn-update.log). `install.sh` legt dafür `update.sh` ins Widget-Paket. `update.sh` neu: `--download`, `--latest`. Übersetzungen de/da/it/fr.
- **1.25.0** – Update-Link: in den Widget-Einstellungen neuer Abschnitt „Über“ mit Link „Nach neuer Version suchen“ (GitHub-Releases). Übersetzungen de/da/it/fr.
- **1.24.0** (Repository) – `update.sh`: lokale Installation aktualisieren (git pull, Versionsvergleich installiert/Repository, installiert nur Geändertes neu; `--check`, `--force`, `--no-pull`, `--no-restart`).
- **1.24.0** (Repository) – GitHub-Vorbereitung: `LICENSE` (GPL-3.0), `.gitignore`, `release.sh` (Commit, Push, Releases; liest Versionen nur aus), README-Abschnitt „Entwicklung und Veröffentlichung“.
- **1.24.0** – Markierten Text per Drag & Drop kopieren: die Markierung anfassen und in eine andere Notiz oder ein anderes Programm ziehen (nur Kopie; Text und HTML, ohne Datei-Symbole). Von außen auf eine Notiz gezogener Text wird an der Einfügemarke eingefügt. Ein einfacher Klick in die Markierung hebt sie weiterhin auf.
- **1.23.5** – Schatten der Klappe läuft jetzt bis zu den beiden Spitzen der Kurve und dort sanft gegen 0 aus (vorher endete er abrupt vor der Kurve). Jede Schattenlage folgt der Klappenkurve, der Versatz sinkt zu den Enden hin auf 0.
- **1.23.4** – Gepinnte Notizen: kein Schatten mehr an der Oberkante (der Schattenbeginn war nach dem Entfernen des 5-px-Versatzes in 1.23.2 nach oben gerutscht).
- **1.23.3** – Schatten: die beiden Enden am Schrägschnitt der Papierecke sind jetzt weich gerundet (Radius wächst mit dem Abstand) statt spitz.
- **1.23.2** – Schatten gleichmäßig: der Schatten ist nicht mehr 5 px nach unten versetzt (das erzeugte unter dem Blatt einen gleichfarbigen Streifen, bevor er ausblendete). Unten, seitlich und oben verläuft er jetzt gleich.
- **1.23.1** – Scrollbalken blendet sich auch unter Plasma aus (nur beim Scrollen bzw. mit der Maus darüber sichtbar); der Plasma-Stil zeigte ihn seit dem Wechsel auf Flickable (1.22.9) immer.
- **1.23.0** – Nadel: Mittelklick schaltet "immer im Vordergrund" ein/aus (zusätzlich zu Modifikator + Klick). Tooltip und Übersetzungen angepasst.
- **1.22.11** – Text, der durch die schräg abgeschnittene Papierecke läuft, wird an der Blattkante abgeschnitten (Maske in Blattform, `QtQuick.Effects`). Nur mit GPU-/RHI-Rendering aktiv; im Software-Renderer bleibt es beim bisherigen Verhalten.
- **1.22.10** – Ursache des abgeschnittenen Streifens unten gefunden: Qt blendet Text im `bottomPadding` des Editors aus (Zeilen unterhalb "Höhe minus 34 px" wurden gar nicht gezeichnet). Jetzt `bottomPadding: 0` und der Platz am Textende kommt über `Flickable.bottomMargin`. Der Text reicht damit bis zum unteren Rand und läuft unter der Ecke durch.
- **1.22.9** – Notizinhalt reicht jetzt bis zum unteren Rand: die ScrollView wurde durch ein schlichtes Flickable ersetzt (der Plasma-Stil reservierte unten ca. 28 px Platz). Am Ende bleibt weiter etwas Leerraum, damit die letzte Zeile nicht unter der Ecke liegt.
* **1.22.8** – Textbereich: ScrollView-Innenabstände ausdrücklich auf 0 (der Plasma-Stil kann sonst unten Platz reservieren, sodass der Text nicht bis zum Rand reichte).
* **1.22.7** – Der Textbereich reicht bis zum unteren Rand (kein 28-px-Streifen mehr); der Text läuft unter der Papierecke durch (Klappe liegt über dem Text, `z: 5`), und `bottomPadding: 34` im Editor lässt das Ende des Textes über Ecke und Anfasser hinaus scrollen. Gekürzte Dateinamen: Sicherheitsabstand von 28 auf 20 px verringert.
* **1.22.6** – Gekürzte Dateinamen nutzen die Notizbreite besser (verfügbare Breite aus dem Editor statt der pauschal verkleinerten Bildbreite; rechts blieb zu viel Leerraum).
* **1.22.5** – Fix: Der Titel einer Notiz, die mit einem Datei-Link beginnt, zeigte `[](file:///…`. Qt legt das Symbol in einen eigenen leeren Link-Block; `htmlToPlain()` entfernt solche Blöcke, `titleLine()` ignoriert leere `[](…)`-Links. Titel und Klartext-Spiegel werden einmal pro Fenster neu gebildet.
* **1.22.4** – Fix Export: Umlaute und Sonderzeichen (☐, ♪ …) landeten doppelt kodiert ("Ã¼", "â") in den Exportdateien, weil `Qt.btoa()` Zeichenketten selbst als UTF-8 kodiert. `utf8Base64()` in configGeneral.qml kodiert jetzt von Hand; das Lesen der Sicherungsdatei fällt auf normal kodiertes JSON zurück. Hinweis: `main.qml` schreibt `notes.json`/`settings.json` weiterhin mit `Qt.btoa(bin)` (doppelt kodiert, beim Lesen symmetrisch rückgängig gemacht).
* **1.22.3** – Export: neuer Dateityp "ZIP mit allen drei Formaten (*.zip)" – enthält `freenotes.json`, `freenotes.txt` und `freenotes.md` (erstellt mit `zip`, Rückfall Python `zipfile`). Bilder sind wie bei den Einzelformaten nicht enthalten.
* **1.22.2** – Export: JSON (wieder importierbar) ist jetzt das voreingestellte Format (erster Eintrag der Dateityp-Liste, Standardendung `.json`).
* **1.22.1** – Einstellungsdialog kompakter (ohne Scrollen sichtbar): Schatten und Papierecke in einer Zeile ("Anzeige:"), Export ohne eigenen Abschnittskopf.
* **1.22.0** – Datei-Links: Linktext ist der Dateiname, abhängig von der Notizbreite in der Mitte gekürzt (`nameFit()`, Messung per TextMetrics, Endung bleibt; passt sich beim Ändern der Größe an, das Ziel behält den vollen Namen) und jeder Datei-Link steht allein in einem Absatz. Beides erledigt `remarkLinks()` (idempotent; läuft nach dem Einfügen, beim Laden, bei Größenänderung und beim Umschalten der Dateisymbole).
* **1.21.2** – Umschalten der Einstellung "Dateisymbole" stellt auch bestehende Datei-Links um (`remarkLinks()` in NoteDialog.qml: erkennt Symbol am Linkanfang – Bild oder Textsymbol –, ersetzt es passend zur Dateiendung; berücksichtigt, dass Qt ein Bild im Link in einen eigenen `<a>`-Block legt). Reste von `image://icon/` aus 1.21.0 werden in Plasma automatisch durch echte Symbole ersetzt, sobald die Symboldateien gefunden sind.
* **1.21.1** – Fix Plasma: `image://icon/` lieferte in plasmashell nur weiße Platzhalter. Jetzt sucht `scripts/resolve_icons.sh` beim Start die Symboldateien des aktuellen Themes (kreadconfig6/gsettings, Breeze/Adwaita/hicolor als Rückfall) und die Notizen binden sie als `file://`-Bild ein (`iconPaths`, `isIconSrc()`). Findet das Skript nichts, erscheinen Textsymbole. Die Qt-Version nutzt weiter den eigenen `image://icon/`-Lieferanten (`hasIconProvider`).
* **1.21.0** – Dateisymbole als Systemsymbole (`<img src="image://icon/NAME">` im Rich-Text, Namen aus `fileKinds` in NoteDialog.qml, freedesktop-Symbolnamen). Neue Einstellung `fileIcons` (1 = Systemsymbole, Standard; 0 = Textsymbole), auch in der Einstellungs-Sicherung. Symbole sind nur Anzeige: nicht im Klartext-Spiegel, keine Größenanpassung, beim Verschieben des Links bleibt das Symbol erhalten, ein Klick auf das Symbol öffnet den Link.
* **1.20.5** – Fix: Netzwerk-Links (smb://, sftp://, ftp:// …) erhielten kein Dateisymbol, nur lokale file://-Pfade. Jetzt bekommen sie das Symbol nach Dateiendung (http/https nur bei bekannter Endung).
* **1.20.4** – Fix: Dateisymbole erschienen unter X11 nicht (keine Farb-Emoji-Schrift installiert). Jetzt einfache Textsymbole (▶ ▤ ☰ ▦ ◧ ⊞ ☷ `>_` ⚙ ◉ Aa △ ▪), die in jeder üblichen Schrift vorhanden sind. E-Books (epub, mobi, fb2 …) ☷.
* **1.20.3** – Code/Skripte erhalten das Terminal-Symbol `>_` (Text statt Emoji).
* **1.20.2** – Code/Skripte wieder 💻.
* **1.20.1** – Dateisymbole: Code/Skripte ⌨️ (Terminal/Tastatur), Präsentationen 📈.
* **1.20.0** – Datei-Links erhalten ein Symbol je nach Dateityp (`fileMarker()` in NoteDialog.qml, Zuordnung nach Endung; Standard 📎). Gilt auch für Videos (🎬).
* **1.19.0** – Videodateien (mp4, mkv, webm, avi, mov u. a.) werden per Drag & Drop als Link mit Film-Symbol eingefügt; ein Klick öffnet sie im Standard-Player. Bewusst kein eingebauter Video-Player (Speicher/CPU, Absturzrisiko in plasmashell).
* **1.18.5** – Tooltip der Nadel erklärt alle drei Zustände inkl. Modifikator + Klick für "immer im Vordergrund" (Name der Taste aus der Einstellung).
* **1.18.5** – Einstellungen werden zusätzlich in `~/.local/share/freenotes/settings.json` gesichert (wie die Notizen). Legt Plasma das Widget beim Update/Neustart neu an (Konfiguration leer, `initialized` fehlt), werden die Einstellungen von dort wiederhergestellt.
* **1.18.5** – Notizfenster erscheinen nicht mehr in der Taskleiste und im Fensterwechsler (KWin-Skript setzt `skipTaskbar`/`skipSwitcher`; ein eigenes Fenstersymbol ist aus QML nicht möglich, die Fenster tragen das plasmashell-Symbol).
* **1.18.5** – Fix: Einstellung "Immer im Vordergrund" (Modifikatortaste) sprang beim Öffnen/Speichern des Einstellungsdialogs auf Strg zurück. Die ComboBox ist jetzt per `currentIndex`/`onActivated` an `cfg_topModifier` gebunden statt als Alias.
* **1.18.5** – Symbol im Systemabschnitt/auf dem Desktop (einfarbig, in QML gezeichnet) mit abgeschnittener, umgeklappter Ecke unten links.
* **1.18.5** – Programmsymbol: gelbe Haftnotiz mit roter Nadel (`icons/org.chesi.freenotes.svg`, von `install.sh` nach `~/.local/share/icons/hicolor/scalable/apps/` kopiert; `Icon` in metadata.json und `Plasmoid.icon`). Das Symbol im Systemabschnitt bleibt das gezeichnete einfarbige.
* **1.18.5** – Einstellung "Immer im Vordergrund" steht in einem neuen Abschnitt "Verhalten".
* **1.18.5** – Gepinnt: Schatten beginnt erst unterhalb der runden oberen Ecken (kein Schatten mehr in den Ecken).
* **1.18.5** – Nadel: Winkel-Symbol im Zustand "immer im Vordergrund" entfernt; lose Nadel nicht mehr transparent.
* **1.18.5** – Gepinnte Notizen: Schatten ohne Oberkante, an den Seiten keilförmig von oben (0) nach unten (voll), unten wie bisher.
* **1.18.5** – "Immer im Vordergrund" wird per Modifikatortaste + Klick auf die Nadel umgeschaltet (Einstellung `topModifier`: Strg [Standard], Alt, Umschalt, Meta); normaler Klick schaltet nur lose ↔ gepinnt. Hinweis: Alt+Klick wird von KWin oft für Fensterverschieben abgefangen.
* **1.18.5** – Dritter Zustand der Nadel: "immer im Vordergrund". Klick auf die Nadel wechselt lose → gepinnt (Desktop, hinter Fenstern) → immer im Vordergrund → lose. Neues Notizfeld `top` (gespeichert als `top`), Fenstertitel-Suffix `:T`, KWin-Skript setzt `keepAbove`; Symbol: aufrecht mit kleinem Winkel (^) über dem Kopf. Notizen im Vordergrund bleiben verschiebbar.
* **1.18.5** – Fix: `ListModel audioModel` lag direkt im Dialog (nur ein Item erlaubt → "NoteDialog unavailable"); jetzt innerhalb von `mainItem`. Gilt allgemein: nicht-visuelle Objekte gehören in `mainItem`.
* **1.18.5** – Einstellungen: Hinweistext unter "Pinnen" und der Abschnitt "Start" (Autostart-Option) entfernt. `showOnStart` bleibt in main.xml (Standard an), ist aber nicht mehr in der Oberfläche einstellbar.
* **1.18.5** – Stecknadel in der Komplementärfarbe der Notizfarbe (`pinHue` in NoteDialog.qml; bei grauen Notizen weiterhin rot).
* **1.18.5** – Beim Hinzufügen weiterer Elemente werden bestehende Player nicht mehr neu erzeugt (stabiles `audioModel` statt Array-Modell): laufende Wiedergabe bleibt erhalten, große Dateien werden nicht erneut geladen/gestoppt – behebt Einfrieren mit 100 % CPU.
* **1.18.5** – Große Audiodateien (z. B. 80 MB m4a) lassen die Notiz nicht mehr einfrieren: der Player lädt die Datei erst beim ersten Abspielen (`armed` in AudioPlayer.qml); bis dahin zeigt er den Dateinamen als Titel.
* **1.18.5** – Neue Einstellung "Farbintensität" (Regler 0–200 %, Standard 100 %, `colorIntensity`): skaliert die Sättigung aller Notizfarben (`paperColor` in NoteDialog.qml).
* **1.18.5** – Elemente verschieben per Drag & Drop (auch in andere Notizen): Bilder und Links/Dateien einfach ziehen, Audio-Player mit Strg+Ziehen. Intern MIME-Typ `application/x-fsn` (JSON mit Quell-Notiz, Art, URL, Textbereich); `elementUnder()`, `startDrag()`, `dropElement()`, `removeElement()` in NoteDialog.qml. Zwischen Notizen = Verschieben (Quelle entfernt das Element nach erfolgreichem Drop), innerhalb einer Notiz = Umsetzen.
* **1.18.5** – Kontextmenü schließt sich, wenn das Notizfenster den Fokus verliert (Klick außerhalb der Notiz); die Notiz springt dann auf ihre alte Größe zurück.
* **1.13.4** – Titelleisten-Symbole "+" und "⋯" gezeichnet statt als Schriftzeichen, exakt auf einer Linie.
* **1.13.3** – Schatten größer (26 px Rand, 21 Schichten, Versatz 5 px).
* **1.13.2** – Schatten läuft quadratisch bis 0 aus (14 Schichten, äußerste praktisch unsichtbar).
* **1.13.1** – Schatten weicher: 16 abgerundete Schichten statt 9 eckiger, geringere Deckkraft pro Schicht.
* **1.13.0** – Schatten um die Notizen (Einstellung `showShadow`, Standard an): Fenster = Notiz + 18 px Rand, gestapelte Umrisse des Blattes inkl. abgeschnittener Ecke. Notizen sitzen dadurch einmalig 18 px weiter innen im Fenster.
* **1.12.0** – Drag & Drop: blinkender Einfügestrich folgt der Maus (DropArea `followCaret`, `dragCaret`); Handcursor über Play/Pause des Players (Pfeil über dem Rest des Players); es spielt immer nur ein Player (`currentPlayer` in main.qml).
* **1.11.1** – Audio-Player steht immer in einer eigenen Zeile: beim Drop (und beim Laden alter Notizen) wird vor/nach dem ♪ ein Absatz ergänzt.
* **1.11.0** – Mausrad über dem Audioplayer ändert die Lautstärke (5 %-Schritte, kurze Anzeige "Lautstärke n %").
* **1.10.4** – Klick/Hover auf Links exakt auf dem Linktext (`linkUnder`): `TextEdit.linkAt()` lieferte auch für leere Zeilen neben einem Link dessen Adresse, daher Handcursor in der leeren Zeile darüber.
* **1.10.3** – Player übernimmt Notizfarbe und Schriftgröße live (Bindings statt einmaliger Zuweisung); Diagnosemodus Strg+Alt+D (rot = Cursorzeile, grün = Zeile unter der Maus laut Qt) zur Suche nach dem Versatz von Cursor/Hover.
* **1.10.2** – Verstümmelte Sonderzeichen (UTF-8 als Latin-1/cp1252 gelesen, auch mehrfach, z. B. Titel "Ã¢Â™Âª" statt ♪) werden beim Laden repariert (`MD.demojibake`); Sicherung/Export werden als Base64 gelesen (unabhängig von der Locale von plasmashell).
* **1.10.1** – Player-Überzug exakt so hoch wie seine Zeile (ragte in die nächste Zeile; Hand-Cursor/Klick am oberen Rand des darunterliegenden Links).
* **1.10.0** – Neue Einstellung "Textfarbe" (Standard #070304, Farbwähler + Zurücksetzen); gilt für Notiztext, Titel, Menü und Player (`textColor` in main.xml).
* **1.9.4** – Minimalplayer: Play/Pause als gezeichnetes Symbol exakt mittig; Schrift- und Playerfarbe #070304.
* **1.9.3** – Links/Kästchen werden beim Loslassen ausgeführt (nach dem Öffnen eines anderen Programms kam das Loslassen nie an, die Maus "hing" und weitere Klicks gingen verloren); Rechtsklick-Menü und Klick-Überzug zu einer MouseArea zusammengelegt (Handcursor).
* **1.9.2** – Gespeichertes HTML ist kodierungssicher (Nicht-ASCII als &#…;, ohne `<meta>`); verstümmelte Zeichen (â\u0080\u008b statt unsichtbarem Trenner) aus älteren Ständen werden beim Laden repariert.
* **1.9.1** – Bilder flackerten (wechselnde Größe), weil die Scrollleiste die verfügbare Breite änderte; Bildbreite hängt jetzt nur noch von der Notizbreite ab.
* **1.9.0** – Audio-Dateien (Drag & Drop) erscheinen als Minimalplayer (`AudioPlayer.qml`, QtMultimedia): eine Zeile mit Play/Pause links, Titel (ID3 oder Dateiname), die ganze Fläche ist der Fortschrittsbalken (Gespieltes mit umgekehrten Farben), Klick/Ziehen springt. Gespeichert als ♪-Link `audio:file://…`; Overlay über der ♪-Zeile. Benötigt `qml6-module-qtmultimedia`.
* **1.8.3** – Links und Kästchen reagieren auf einfachen Klick (MouseArea über dem Editor statt TapHandler), Handcursor über Links; Menüeintrag "Auf Desktop pinnen" entfernt (Stecknadel bleibt).
* **1.8.2** – Web-Links (aus dem Browser gezogen) werden als Link eingefügt; Strg+Klick auf Links/Dateien robuster; Links im Klartext-Spiegel/Export als [Text](URL).
* **1.8.1** – Bilder passen sich beim Ändern der Notizgröße (und beim Laden) automatisch an die Breite an.
* **1.8.0** – Ein einziger WYSIWYG-Rich-Text-Editor: Bilder bleiben beim Bearbeiten sichtbar, Markdown wird beim Tippen umgesetzt (`**`, `*`, `# `, `- `, `[] `), Nachformatieren über das Kontextmenü. Speicherung als HTML (`html`-Rolle) plus Klartext-Spiegel (`text`, für Titel/Export); alte Markdown-Notizen werden beim Laden konvertiert. Vorschau-/Bearbeiten-Modus entfällt.
* **1.7.1** – Bearbeiten/Vorschau jetzt über das Kontextmenü ("Notiz bearbeiten" / "Bearbeiten beenden") statt per Klick/Fokus; leere Notizen starten im Bearbeiten-Modus.
* **1.7.0** – Inhalte: Markdown-Notizen mit Vorschau (`ui/md.js`: Überschriften, fett/kursiv, Listen, Checkboxen mit Klick, Links, Bilder), Bearbeiten im Quelltext bei Fokus. Bilder per Strg+V (`scripts/paste_image.sh`, wl-paste/xclip) und Drag & Drop nach `~/.local/share/freenotes/images/` (`![](img:Name)`), Dateien als Links. Formatzeile im Kontextmenü, Strg+B/I, Titel ohne Markdown-Zeichen, Export (.md löst Bildverweise zu file://-Pfaden auf).
* **1.6.5** – Nadel (beide Zustände) 2 px nach links.
* **1.6.4** – Ungepinnte Nadel senkrechter (Neigung -20° statt -38°). Pin-Sperre bestätigt funktionsfähig.
* **1.6.3** – Nadel länger: ungepinnt 11 px, gepinnt 6 px (bleibt sichtbar).
* **1.6.2** – Zurücksetzen gepinnter Notizen repariert (KWin erwartet: Geometrie kopieren, ändern, zurückschreiben; vorher stillschweigend wirkungslos). Titelleiste bei gepinnten Notizen zusätzlich mit Maus-Absorber und Guard im Drag-Handler abgesichert.
* **1.6.1** – Pin überarbeitet: nur runder Kopf, ungepinnt in die andere Richtung geneigt (-38°), beim Eindrücken wird die Nadel kürzer. Gepinnte Notizen werden zusätzlich vom KWin-Skript an ihre Sollposition zurückgesetzt (z. B. bei Alt+Ziehen; Positionen kommen als Argument an `read_positions.sh`), Kontrolle alle 5 s solange etwas gepinnt ist. Pinnen liest zuerst die aktuelle Position.
* **1.6.0** – Auf Desktop pinnen: rote Stecknadel links in der Titelleiste (Klick = pinnen/lösen, auch im Kontextmenü). Gepinnte Notizen sind nicht verschiebbar und bleiben über das KWin-Skript "immer im Hintergrund" (Fenstertitel `FSN:<id>:P`). Einstellung "Neue Notizen auf den Desktop pinnen" (`pinNew`); Notiz-JSON-Feld `pin`.
* **1.5.1** – Titelleiste zeigt die erste nicht leere Zeile der Notiz (fett, gekürzt mit …); bei leerer Notiz weiter die Punkte. Der in 1.6.0 versuchte KDE-Autostart-Eintrag wurde verworfen (Basis bleibt 1.5.0).
* **1.5.0** – Einstellungsdialog (Rechtsklick auf das Symbol → Einstellungen): Standardgröße neuer Notizen, Papierecke an/aus, Autostart (Notizen beim Start von Plasma anzeigen), Export aller Notizen als .txt/.md/.json. Neue Dateien `contents/config/config.qml`, `contents/ui/configGeneral.qml`; neue Config-Einträge defaultWidth, defaultHeight, showCorner, showOnStart. Hinweis: Der Zustand "alle ausgeblendet" wird nicht mehr über Sitzungen gemerkt, sondern durch showOnStart bestimmt.
* **1.4.8** – Ecke nach Bildvorlage ecke2.jpg: Klappe ohne Kontur, flache Oberkante, abgerundete Spitze, geschwungene Rechtskante; olivfarben an der Schnittkante, cremig-hell zur Spitze; weicher, schwacher Schatten.
* **1.4.7** – Papierecke auf halbe Größe verkleinert (Schnitt 27 px), Form unverändert.
* **1.4.6** – Papierecke deutlich größer/übertrieben nach Zeichnung des Nutzers: Schnitt 54 px, Klappe mit flacher Oberkante, Spitze bei 34|37 und geschwungener Rechtskante, die rechts vom Schnitt auf die Unterkante trifft; kräftigerer, weicher Schatten.
* **1.4.5** – Ecke unten links neu nach Bildvorlage: kleine Klappe (Dreieck mit gerundeter Spitze) auf schräger Schnittkante, golden-dunkel an der Kante, cremig-hell zur Spitze, dezenter Schatten.
* **1.4.4** – Ecke neu gebaut wie eine echte umgeblätterte Papierecke: Klappe als abgerundetes, fast rechtwinkliges Dreieck
  (Spitze bei 0,8 × `bg.corner`), nahezu gerade Knickkante, Verlauf von hell (Weißanteil, `Qt.tint`) an der Knickkante zu
  goldenem Rand, Schatten aus zehn dünnen Lagen. `bg.corner` = 48 px.
* **1.4.3** – Umgeblätterte Ecke nach Bildvorlage: geschwungene Knickkante (Ecke wird weggeschnitten), runde Klappe
  (`PathCubic`) mit hellem Verlauf zur Knickkante und goldenem Rand, dreilagiger Schlagschatten (`bg.corner` = 40 px).
* **1.4.2** – Deutlich umgeschlagene Ecke wie in der Vorlage: Blatt unten links schräg abgeknickt, hell glänzende Klappe mit
  leicht eingerollter Spitze, zweilagiger Schatten (`bg.corner` = 34 px).
* **1.4.1** – Ecke unten links wie bei einem Post-it: weich gerundete Außenkante, heller eingerollter Wulst (Verlauf),
  Schatten an der Knickkante, dezenter Farbverlauf über das Blatt (`PathQuad`, Größe `bg.corner`).
* **1.4.0** – Papier-Optik: untere linke Ecke steht wie umgeschlagenes Papier hoch (`Shape` mit Blatt, Schatten und
  Rückseite der Ecke; Größe über `bg.corner`).
* **1.3.0** – Notizen werden zusätzlich in `~/.local/share/freenotes/notes.json` gesichert (plus `notes.json.prev`) und
  daraus wiederhergestellt, wenn die Widget-Konfiguration leer ist. `install.sh` entfernt das Paket nicht mehr vor der
  Installation (Plasma löscht sonst die Widget-Instanz samt Notizen) und legt eine Kopie der appletsrc an.
  Neu: `tools/rescue_notes.py` rettet Notizen aus alten Plasma-Konfigurationen.
* **1.2.3** – Kontextmenü wird immer vollständig angezeigt (ohne Scrollen): ist die Notiz zu niedrig, wird sie nur
  während das Menü offen ist vergrößert und danach wieder auf die alte Größe gesetzt.
* **1.2.2** – `install.sh` startet die Plasma-Shell selbst neu (`systemctl --user restart plasma-plasmashell`, sonst
  `setsid nohup plasmashell`), damit sie nicht mit dem Terminal beendet wird. Option `--no-restart`.
* **1.2.1** – Fix: Symbol im Systemabschnitt blieb leer. Das monochrome Symbol wird jetzt direkt in QML gezeichnet
  (Textfarbe des Themes, feste Größe) statt als SVG geladen; außerdem gibt es eine (unsichtbare) `fullRepresentation`,
  die der Systemabschnitt erwartet.
* **1.2.0** – „Positionen speichern“ (Widget-Menü und Notizmenü): ein kurzes KWin-Skript liest die echten Fensterpositionen
  (Fenstertitel `FSN:<id>`), Ausgabe über das Journal, danach werden sie gespeichert. Läuft automatisch alle 30 s und kurz
  nach dem Verlassen einer Notiz. `install.sh` installiert jetzt sauber neu und erzeugt den Plugin-Index neu
  (Voraussetzung dafür, dass das Widget im Systemabschnitt auftaucht).
* **1.1.1** – Verschieben per `startSystemMove()` (KWin übernimmt, kein Springen mehr). Monochromes Symbol
  (`contents/icons/freenotes-symbolic.svg`, wird in Textfarbe eingefärbt) statt gelbem Zettel.
* **1.1.0** – Widget kann im Systemabschnitt der Kontrollleiste (System Tray) angezeigt werden
  (`X-Plasma-NotificationArea`, Status „aktiv“).
* **1.0.4** – Weicheres Verschieben (Regler mit Verstärkung 0,35 statt Schritt-Pause). Schwarzes Rechteck beim Hinzufügen
  behoben: Widget ohne Plasma-Hintergrund, eigenes Zettel-Symbol statt Theme-Icon.
* **1.0.3** – Fix: Bildschirmbegrenzung las `geometry` von `Qt.application.screens` (dort nicht vorhanden); nutzt jetzt `virtualX/virtualY/width/height`.
* **1.0.2** – Fix: Widget lud nicht („Connections“ stand direkt im Dialog statt im mainItem).
* **1.0.1** – Fix: Notiz „lief davon“ und verschwand beim Verschieben unter Wayland. Verschieben wird jetzt
  pro Schritt entschleunigt (40 ms) und begrenzt, Positionen werden auf den sichtbaren Bildschirmbereich
  geklemmt (auch beim Laden). Neu: Widget-Menü „Notizpositionen zurücksetzen“.
* **1.0.0** – Erste Version.
