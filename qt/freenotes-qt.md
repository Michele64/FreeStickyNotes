# freenotes-qt – Technische Doku

**Version:** 1.37.24

**Typ:** eigenständige Qt-6-Anwendung (Python/PySide6 + QML), Schwesterprojekt des Plasma-Widgets `org.chesi.freenotes`.

## Versionierung

Schema `major.minor.patch` (x.0.0 / 0.x.0 / 0.0.x), **immer identisch mit der Version des Plasmoids** (ab 1.34.0; `release.sh` prüft das): `APP_VERSION` in `app.py`, Dateiname des Pakets
(`FreeStickyNotes-Qt-<version>.zip`), Kopfzeilen von `install.sh`, `README.md`, dieser Datei.

## Aufbau

```
qt/
  app.py            Start: Einstellungen (QQmlPropertyMap "cfg"), Backend (Shell-Befehle), Übersetzungen (.po), Tray, Einzelinstanz (QLockFile)
  install.sh        Installation nach ~/.local/share/freenotes-qt-app (+ Launcher ~/.local/bin/freenotes-qt, .desktop, Autostart)
  qml/
    main.qml        GENERIERT: Datenmodell, Speichern/Laden, Instantiator der Notizfenster
    NoteDialog.qml  GENERIERT: ein Notizfenster (QtQuick Window, frameless, Qt.Tool)
    AudioPlayer.qml GENERIERT
    md.js           kopiert
    config.xml      kopiert aus plasmoid/contents/config/main.xml (Vorgabewerte der Einstellungen)
    Settings.qml, ExecSource.qml, Init.qml, tr.js   handgeschrieben
  scripts/paste_image.sh   kopiert
tools/make_qt.py    erzeugt qml/* aus plasmoid/contents/ui/*
```

## Unterschiede zum Plasmoid

* `PlasmaCore.Dialog` → `Window`; Flags: `FramelessWindowHint | Tool`, gepinnt `WindowStaysOnBottomHint`, Vordergrund `WindowStaysOnTopHint`.
* `P5Support.DataSource` (executable) → `ExecSource.qml` über Python `Backend.run()` (QProcess, `sh -c`).
* `Plasmoid.configuration` → `cfg` (QQmlPropertyMap, gespeichert in `config.json`, ohne `notesData`).
* `i18n()` → `T.i18n()` (`tr.js`, Katalog aus den .po-Dateien von `translate/`).
* Positionen: direkt aus `Window.x/y` (`readPositions` in main.qml), kein KWin-Skript.
* Datenordner `~/.local/share/freenotes-qt/` statt `freenotes/` (per Ersetzung im Generator).

## Änderungsprotokoll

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
- **1.35.7** – Linux/X11: Einstellungsfenster blieb hinter ungepinnten Notizen und kam beim Anklicken nicht nach vorn. Es ist jetzt wie die Notizen ein Tool-Fenster (gleiche Fensterebene) und wird beim Öffnen aktiviert.
- **1.35.6** – Qt-App: die in 1.35.4 eingeschaltete Mehrfach-Abtastung wieder entfernt (nicht nötig, seit die Wolke ein SVG ist; spart Grafikspeicher und Rechenzeit).
- **1.35.5** – Sync-Wolke als SVG (Data-URL, Farbe passend zum Text) statt als gezeichneter Pfad: wird von Qt selbst geglättet und ist unabhängig vom Grafiktreiber scharf.
- **1.35.4** – Qt-App: Mehrfach-Abtastung (4×) für alle Fenster eingeschaltet, damit gezeichnete Formen wie die Sync-Wolke unter X11 nicht mehr verpixelt aussehen.
- **1.35.3** – Sync-Wolke glatter gezeichnet (vorher verpixelt).
- **1.35.2** – Sync-Wolke in der Titelleiste jetzt als Umriss im Stil der anderen Symbole, Klick öffnet die Einstellungen. (Passwort-Fix betrifft nur das Plasmoid.)
- **1.35.1** – Schatten-Rand schmaler (14 statt 26 px, 12 Schichten): weniger Fläche um die Notiz, die Klicks abfängt.
- **1.35.0** – Neu: Sync-Anzeige in der Titelleiste. Notizen, die abgeglichen werden, zeigen rechts im Titel eine kleine Wolke: grau = Sync aktiv, pulsierend = läuft gerade, rot mit „!“ = letzter Abgleich fehlgeschlagen (Tooltip nennt den Zustand). Notizen ohne Sync-Haken oder bei ausgeschaltetem Sync zeigen nichts. Neue Texte „Sync active“ und „Sync failed – see settings“ in allen 10 Sprachen.
- **1.34.5** – Fix: Das Tray-Menü war nach dem Start zu klein (mit Scroll-Pfeilen). Der Eintrag „Jetzt synchronisieren“ wurde erst beim Öffnen des Menüs eingeblendet, Qt hatte die Größe aber schon vorher ohne ihn gemessen. Die Sichtbarkeit wird jetzt beim Start und bei Änderung der Sync-Einstellungen gesetzt (`update_sync_entry` in `app.py`).
- **1.34.4** – Nur Versionsnummer angeglichen (Änderung betrifft die Einstellungen des Plasmoids).
- **1.34.3** – Die Einstellung „Automatisch nach Updates suchen“ steht jetzt im Tab „Über“ (unter dem Update-Stand) statt im Tab „Allgemein“ (`Settings.qml`).
- **1.34.2** – Nur Versionsnummer angeglichen (Änderung betrifft die Einstellungen des Plasmoids).
- **1.34.1** – Nur Versionsnummer angeglichen (Änderung betrifft das Plasmoid).
- **1.34.0** – Die Versionsnummer der Qt-App ist ab jetzt immer dieselbe wie die des Plasmoids (vorher 1.23.0; die Nummer springt deshalb). Neu: Schnellabfrage für Änderungen vom anderen Rechner. Alle 20 s (wenn ein Intervall > 0 eingestellt ist) wird nur der ETag des Server-Ordners `notes/` abgefragt (PROPFIND Depth 0); hat er sich geändert, folgt sofort ein Abgleich. Änderungen erscheinen so nach etwa 20 s statt erst im Intervall. `nc_sync.py`: Modus `probe`, `Dav.folder_etag()`, ETag im Zustand (`tree`); eigene Uploads lösen keinen zusätzlichen Abgleich aus. Getestet gegen den simulierten WebDAV-Server und End-to-End in der Qt-App.
- **1.22.7** – Position bleibt beim Aus-/Einblenden und nach dem Ändern der Größe erhalten (gemeinsamer Code mit dem Plasmoid). Die Info-Seite verlinkt die GitHub-Projektseite statt chesi.net.
- **1.22.6** – Beim Ausblenden aller Notizen werden die Fensterpositionen vorher gesichert (gemeinsamer Code mit dem Plasmoid; die Qt-App liest sie sofort).
- **1.22.5** – Abgleich: Bei einem Konflikt (Notiz auf zwei Rechnern gleichzeitig geändert) entsteht keine zweite Notiz mehr; die Texte werden in derselben Notiz zusammengeführt (Serverfassung, Trennlinie, lokale Fassung). Unterscheiden sich nur Formatierung oder Farbe, gewinnt die Serverfassung. `nc_sync.py`: neue Funktion `merge_content`.
- **1.22.4** – Abgleich: Eine Änderung, die während eines laufenden Abgleichs kam (oder wenn dieser hing), ging bis zum nächsten Intervall verloren; sie wird jetzt nach dem laufenden Durchgang automatisch nachgeholt.
- **1.22.3** – Klick auf ein eingefügtes Bild öffnet es im Standardprogramm (Bildbetrachter); Ziehen verschiebt das Bild weiterhin.
- **1.22.2** – Interne Angleichung an Plasmoid 1.33.2 (Position des `Connections`-Objekts in `NoteDialog.qml`).
- **1.22.1** – Die Nextcloud-Einstellungen liegen in einem eigenen Tab „Sync“ (zwischen „Allgemein“ und „Über“).
- **1.22.0** – Abgleich mit Nextcloud pro Notiz: Eintrag „✓ Diese Notiz synchronisieren“ im Notiz-Menü (wie Plasmoid 1.33.0).
- **1.21.0** – Neu: Abgleich der Notizen mit Nextcloud (WebDAV), wie im Plasmoid 1.32.0. Einstellungen → „Mit Nextcloud synchronisieren“; „Jetzt synchronisieren“ im Tray-Menü und im Notiz-Menü. Der Abgleich läuft direkt in Python (`scripts/nc_sync.py`, ohne Shell), daher auch unter Windows/macOS. `config.json` ist jetzt nur für den Benutzer lesbar (enthält das App-Passwort).
- **1.20.2** – Schatten nur noch außerhalb des Blatts: bei Transparenz scheint er nicht mehr durchs Blatt.
- **1.20.1** – Schriftgröße im Notiz-Menü: eine Zeile „−  Schrift 15  +“ statt „Größerer/Kleinerer Text“.
- **1.20.0** – Zusätzliche Notizfarbe Weiß im Farbmenü der Notiz.
- **1.19.3** – Transparenz: Der Schatten um die Notiz wird im gleichen Maß durchscheinend wie das Blatt.
- **1.19.2** – Transparenz: Die umgeblätterte Ecke bleibt wieder deckend; nur Blatt und Kopfzeile werden durchscheinend.
- **1.19.1** – Transparenz: Die umgeblätterte Ecke wird ebenfalls durchscheinend.
- **1.19.0** – Neue Einstellung „Transparenz“ (0–90 %) unter „Farbintensität“: macht das Notizpapier durchscheinend, der Text bleibt deckend.
- **1.18.7** – Neuer Eintrag „Notiz leeren“ im Rechtsklick-Menü der Notiz (mit „Rückgängig“ wiederherstellbar).
- **1.18.6** – Der Update-Eintrag im Tray-Menü wird beim Öffnen des Menüs erneuert, wenn die letzte Prüfung länger als 5 Minuten zurückliegt (bisher stand dort bis zu 12 Stunden lang „Aktuell“, obwohl inzwischen ein neues Release erschienen war).
- **1.18.5** – Farbwähler: behält immer die volle Breite (244 px); ist die Notiz schmaler, wird sie – wie beim Kontextmenü – nur solange der Picker offen ist verbreitert (und bei Bedarf erhöht) und danach auf die ursprüngliche Größe zurückgesetzt. Die kompakte Darstellung aus der Vorversion entfällt. Gespeichert wird währenddessen die eigentliche Größe der Notiz.
- **1.18.4** – Fehler behoben: Der Farbwähler wurde in schmalen Notizen rechts abgeschnitten (feste Breite 244 px). Das Popup passt seine Breite jetzt der Notiz an (mindestens 170 px); in schmaler Form entfällt die Alt/Neu-Vorschau, damit „Übernehmen“ und ✕ sichtbar bleiben.
- **1.18.3** – Fehler behoben: Wurde ein Bild (per Drag & Drop oder Einfügen) hinter Text in derselben Zeile abgelegt, ließ sich die Zeile darüber nicht mehr ganz markieren (der letzte Buchstabe blieb aus, weil Qt beim Umbruch vor dem Bild die Position vor dem Zeichen liefert). Bilder bekommen jetzt einen Zeilenumbruch davor und ein Absatzende dahinter (der bisherige `"\n"`-Einschub danach war wirkungslos, weil `insert()` im Rich-Text-Modus HTML erwartet); beim Verschieben eines Bildes wird dieser Umbruch mit entfernt. Bereits vorhandene Bilder in Notizen bleiben unverändert – Bild einmal herausziehen und wieder ablegen (oder Enter vor dem Bild drücken), dann ist die Zeile davor wieder vollständig markierbar.
- **1.18.2** – Bild aus der Zwischenablage (🖼 im Kontextmenü, Strg+V) wird jetzt zuerst direkt über Qt gelesen und braucht damit weder `wl-clipboard` noch `xclip`; nur wenn Qt kein Bild findet, versucht die App wie bisher die Hilfsprogramme. Behebt die Meldung „Zum Einfügen von Bildern wl-clipboard (oder xclip) installieren“ trotz Bild in der Zwischenablage.
- **1.18.1** – Sechs weitere Sprachen (es, pt_BR, nl, pl, ja, zh_CN), auch für die Programmstarter-Einträge (`Name[xx]`/`Comment[xx]` in der .desktop-Datei, jetzt auch da/it/fr). Sprachwahl: erst die volle Kennung (pt_BR, zh_CN), dann die Basissprache (pt → pt_BR, zh → zh_CN; Traditionelles Chinesisch bleibt Englisch); `tr.js` kennt die Pluralregeln von Polnisch (3 Formen) sowie Japanisch/Chinesisch (1 Form).
- **1.18.0** – Farbwähler: Markiert man in einer Notiz einen Farbwert (`#rgb`, `#rrggbb`, `#rrggbbaa`; ein Doppelklick auf die Ziffern genügt, das `#` wird automatisch mitgenommen), erscheint nach kurzer Pause ein Popup mit Farbfläche (Sättigung/Helligkeit), Farbtonregler, bei `#rrggbbaa` Deckkraftregler, Hex-Feld und Vorher/Nachher-Vorschau. „Übernehmen“ (oder Enter) ersetzt den markierten Text, ✕/Esc schließt; Rechtsklick auf das Hex-Feld: Kopieren/Einfügen. Schreibweise (Groß-/Kleinbuchstaben) und Format bleiben erhalten (`#abc` wird zu `#aabbcc`). Reines QtQuick-Overlay (`ColorPicker.qml`), funktioniert daher auch unter Wayland; ist die Notiz zu niedrig, wird sie nur solange der Picker offen ist vergrößert. Übersetzung de/da/it/fr.
- **1.17.1** – Tray-Eintrag „Nach Updates suchen …“ sucht nur noch und zeigt das Ergebnis im Eintrag selbst („Suche …“ → „Update verfügbar …“ bzw. „Aktuell – Version X“); erst ein Klick auf „Aktuell – Version X“ öffnet die Seite „Über“.
- **1.17.0** – Tray-Menü: oberster Eintrag zeigt den Update-Stand – „Update verfügbar: Version X – jetzt installieren“ (Klick startet das Update), „Aktuell – Version X“ (Klick öffnet die Seite „Über“) bzw. „Nach Updates suchen …“. Scheitert das Update-Skript, erscheint eine Meldung mit den Details (Log: /tmp/fsn-update.log), der Tray-Eintrag wechselt zu „Update fehlgeschlagen – erneut versuchen“ und die Seite „Über“ zeigt den Fehler samt Link zum erneuten Versuch (bisher blieb nach einem Fehler einfach nichts passiert). Die automatische Prüfung startet 15 s statt 45 s nach dem Start, meldet ihr Ergebnis auch an Tray und „Über“ und versucht es bei fehlendem Netz (Autostart) bis zu dreimal im Minutenabstand erneut. `update.sh`: ungültiges ZIP wird erkannt und gemeldet. Übersetzungen de/da/it/fr.
- **1.16.2** – Update-Benachrichtigung unter Linux direkt über den Benachrichtigungsdienst (`org.freedesktop.Notifications` per `gdbus`), unabhängig davon, ob der Systemabschnitt Meldungen anzeigen kann (Xfce, Plank); mit Schaltfläche „Jetzt installieren“, ein Klick darauf startet das Update. Rückfall: Meldung am Symbol im Systemabschnitt bzw. `notify-send`. Neue Testhilfe: `freenotes-qt --notify-test` zeigt sofort eine Test-Benachrichtigung (Ausgabe im Terminal).
- **1.16.1** – Update-Meldung: jede neue Version wird einmal pro Programmstart gemeldet (nach einem Neustart der App wieder), statt nur ein einziges Mal. Rückfall auf `notify-send`, wenn der Systemabschnitt keine Meldungen anzeigt; Meldung im Terminal sichtbar (`Update-Meldung: …`).
- **1.16.0** – Windows: `update_win.bat` / `update_win.ps1` (Update per Doppelklick; `-Check`, `-Force`, `-Silent`): sucht das neueste Release (Tag `qt-vX.Y.Z`), lädt das ZIP in den Temp-Ordner, entpackt es und führt dessen `install_win.ps1` aus; arbeitet mit einer Kopie im Temp-Ordner, weil der Installer das Skript im App-Ordner ersetzt. Die App startet es bei „Version X verfügbar – jetzt installieren“ und bei Klick auf die Update-Meldung lautlos (`-Silent`, Protokoll `%TEMP%\fsn-update.log`, Fehler als Meldungsfenster). `install_win.ps1` installiert `update_win.ps1` in den App-Ordner. Ungetestet unter echtem Windows.
- **1.15.0** – Automatische Update-Prüfung mit Benachrichtigung: 45 s nach dem Start und danach alle 12 Stunden, Meldung über das Symbol im Systemabschnitt („Version X ist verfügbar. Zum Installieren klicken.“), Klick darauf startet das Update; jede Version nur einmal. Abschaltbar in den Einstellungen (Allgemein → Updates). Übersetzungen de/da/it/fr.
- **1.14.0** – Update direkt aus der Seite „Über“: zeigt „Version X verfügbar – jetzt installieren“ bzw. „Neueste Version bereits installiert“ (GitHub-Releases, Tag `qt-vX.Y.Z`); Klick lädt das ZIP nach /tmp und führt `update.sh --download qt` aus, die App wird dabei beendet und neu gestartet (Log: /tmp/fsn-update.log). Unter Windows öffnet der Link die Release-Seite. Installer legen `update.sh` neben die App.
- **1.13.0** – Seite „Über“: Zeile „Updates:“ mit Link „Nach neuer Version suchen“ (GitHub-Releases). Übersetzungen de/da/it/fr.
- **1.12.1** – AppImage-Variante wieder entfernt (`build_appimage.sh`, AppImage-Autostart), damit die Installation auf allen Systemen gleich bleibt: `install.sh` (Linux), `install_mac.sh` (macOS), `install_win.bat` (Windows).
- **1.12.0** – AppImage: `build_appimage.sh` baut eine einzelne Datei (Python-Laufzeit python-build-standalone 3.12 + PySide6-Essentials, Multimedia aus Addons, ungenutzte Module entfernt, ca. 90 MB). Autostart trägt unter AppImage den Pfad der AppImage-Datei (`$APPIMAGE`) ein.
- **1.11.0** – Text per Drag & Drop kopieren (wie Plasmoid 1.24.0).
- **1.10.0** – Autostart als Checkbox im Einstellungsfenster ("Beim Anmelden starten"; Linux: `~/.config/autostart`, Windows: Registry `Run`, macOS: LaunchAgent). X11: Notizfenster erscheinen nicht mehr im Dock (Plank) bzw. in der Taskleiste (`_NET_WM_STATE_SKIP_TASKBAR`/`SKIP_PAGER` per Xlib, ohne zusätzliche Abhängigkeit). Neue Texte in de/da/it/fr.
- **1.9.5** – Textfarbe: Farbfeld und neue Schaltfläche "Wählen …" öffnen den Farbwähler (QtQuick.Dialogs.ColorDialog), Hex-Feld und Vorgabefarben wie bisher.
- **1.9.4** – Einstellungsfenster im Dark Mode: Schrift inaktiver Tabs (`palette.brightText`) war schwarz, jetzt hell.
- **1.9.3** – Windows: Qt-Quick-Stil "Basic" statt des nativen Windows-Stils. Der native Stil zeichnete Schaltflächen und Auswahlfelder immer hell und ignorierte die abgeleitete Dark-Mode-Palette (weiße Schrift auf weißem Button).
- **1.9.2** – Einstellungsfenster im Dark Mode: Palette wird aus dem Fensterhintergrund abgeleitet (Schaltflächen, Felder, Schrift); die Systempalette lieferte unter Windows weiße Schaltflächen mit weißer Schrift.
- **1.9.1** – Einstellungsfenster im Dark Mode lesbar (u. a. Windows): Das Fenster ist jetzt ein `ApplicationWindow` und gibt die Systempalette (`SystemPalette`) an alle Steuerelemente weiter; vorher war nur der Hintergrund dunkel und die Schrift schwarz.
- **1.9.0** – Windows-Unterstützung (ungetestet auf echter Hardware): `install_win.bat`/`install_win.ps1` (venv mit PySide6 in `%LOCALAPPDATA%\freenotes-qt-app`, Startmenü-Eintrag, optional Autostart, Fortschrittsanzeige). Plattform-Anpassungen: das Backend führt die Befehle der Oberfläche unter Windows selbst in Python aus (`win_command`: Notizen sichern/lesen, Bild aus der Zwischenablage über `QClipboard`, Bild kopieren) statt über `/bin/sh`; `file:///C:/…`-Pfade (`urlToPath`); Dateisymbole vom Explorer (QFileIconProvider); Sprache aus dem System statt aus Umgebungsvariablen; keine Icon-Theme-Abfrage. Zum Testen auf anderen Systemen: `FSN_FAKE_WIN=1`. Linux/macOS unverändert.
- **1.7.5** – Klappenschatten läuft zu den Spitzen hin aus (wie Plasmoid 1.23.5).
- **1.8.0** – macOS-Unterstützung (ungetestet): `install_mac.sh` legt `~/Applications/Freie Haftnotizen.app` an (venv mit PySide6, Menüleistensymbol, optional LaunchAgent). Plattform-Anpassungen: Finder-Dateisymbole (QFileIconProvider), `base64`-Ersatz (`macos/bin/base64`), Bild-Einfügen per AppleScript/xxd in `paste_image.sh`, Notizfenster unter macOS `Qt.Window` statt `Qt.Tool`, keine Icon-Theme-Abfrage. Linux unverändert.
- **1.7.4** – Gepinnt: kein Schatten an der Oberkante (wie Plasmoid 1.23.4).
- **1.7.3** – Schattenenden am Schrägschnitt gerundet (wie Plasmoid 1.23.3).
- **1.7.2** – Schatten gleichmäßig (wie Plasmoid 1.23.2).
- **1.7.1** – Scrollbalken blendet sich aus (wie Plasmoid 1.23.1).
- **1.7.0** – Mittelklick auf die Nadel schaltet "immer im Vordergrund" ein/aus (wie Plasmoid 1.23.0).
- **1.6.5** – Text wird an der schrägen Papierecke abgeschnitten (wie Plasmoid 1.22.11).
- **1.6.4** – Text reicht bis zum unteren Rand (Ursache: bottomPadding des Editors; wie Plasmoid 1.22.10).
- **1.6.3** – Notizinhalt reicht bis zum unteren Rand (Flickable statt ScrollView, wie im Plasmoid 1.22.9).
* **1.6.2** – ScrollView-Innenabstände auf 0 (Stand Plasmoid 1.22.8).
* **1.6.1** – Textbereich bis zum unteren Rand, Text läuft unter der Papierecke durch; Dateinamen etwas weniger stark gekürzt (Stand Plasmoid 1.22.7).
* **1.6.0** – Update über `install.sh`: Eine laufende App wird zuerst sauber beendet (SIGTERM; die App behandelt SIGTERM/SIGINT wie "Beenden" und speichert) und nach der Installation automatisch neu gestartet (nur wenn sie vorher lief und eine grafische Sitzung vorhanden ist). Hängt sie, wird sie nach 5 s hart beendet.
* **1.5.2** – Gekürzte Dateinamen nutzen die Notizbreite besser (Stand Plasmoid 1.22.6).
* **1.5.1** – Fix: Notiztitel bei Notizen, die mit einem Datei-Link beginnen (Stand Plasmoid 1.22.5).
* **1.5.0** – Datei-Links: Dateiname je nach Notizbreite gekürzt, jeder Link in eigener Zeile (Stand Plasmoid 1.22.0). Das ZIP enthält jetzt den Ordner `FreeStickyNotes-Qt/`.
* **1.4.2** – Umschalten der Dateisymbole stellt bestehende Datei-Links um (Stand Plasmoid 1.21.2).
* **1.4.1** – Nachführung des Plasmoids 1.21.1 (Erkennung von Symbol-Bildern); Verhalten unverändert.
* **1.4.0** – Dateisymbole als Systemsymbole: eigener Bildlieferant `image://icon/` in `app.py` (`IconProvider`, nutzt `QIcon.fromTheme`, Ersatznamen, gezeichnetes Blatt ohne Thema; Symbolthema wird über gsettings/xfconf/kreadconfig erkannt, Umgebungsvariable `FSN_ICON_THEME` überschreibt). Einstellung „Dateisymbole“ im Einstellungsfenster (Stand Plasmoid 1.21.0).
* **1.3.5** – Fix: Dateisymbol auch bei Netzwerk-Links (smb://, sftp:// …; Stand Plasmoid 1.20.5).
* **1.3.4** – Fix: Dateisymbole als einfache Textsymbole statt Emoji (erscheinen auch unter X11 ohne Emoji-Schrift; Stand Plasmoid 1.20.4).
* **1.3.3** – Code mit Terminal-Symbol `>_` (Stand Plasmoid 1.20.3).
* **1.3.2** – Code wieder 💻 (Stand Plasmoid 1.20.2).
* **1.3.1** – Dateisymbole angepasst (Code ⌨️, Präsentation 📈; Stand Plasmoid 1.20.1).
* **1.3.0** – Datei-Links mit Symbol je nach Dateityp (Stand Plasmoid 1.20.0).
* **1.2.0** – Videodateien werden als Link mit Film-Symbol eingefügt und im Standard-Player geöffnet (Stand Plasmoid 1.19.0).
* **1.1.1** – Installer: eine vorhandene eigene Python-Umgebung (`venv`) wird bei erneutem Aufruf wiederverwendet statt jedes Mal neu angelegt.
* **1.1.0** – Einstellungsfenster mit Reiter "Über" (Symbol, Version, Beschreibung, Webseite, Lizenz, Autor); Reiter "Allgemein" für die Einstellungen.
* **1.0.0** – Erste Version: Notizfenster aus dem Plasmoid-Code (Stand 1.18.5), Tray-Symbol, Einstellungsfenster, Installer.
