#!/usr/bin/env python3
"""Erzeugt .po-Quelldateien und kompilierte .mo-Dateien (ohne gettext-Tools).

Aufruf:  python3 build_translations.py
Ergebnis: translate/<lang>.po  und  plasmoid/contents/locale/<lang>/LC_MESSAGES/plasma_applet_org.chesi.freenotes.mo
Version 1.39.12
"""
import os
import struct

DOMAIN = "plasma_applet_org.chesi.freenotes"
HERE = os.path.dirname(os.path.abspath(__file__))
LOCALE_DIR = os.path.join(HERE, "..", "plasmoid", "contents", "locale")

PLURAL = {
    "de": "nplurals=2; plural=(n != 1);",
    "da": "nplurals=2; plural=(n != 1);",
    "it": "nplurals=2; plural=(n != 1);",
    "fr": "nplurals=2; plural=(n > 1);",
}

# msgid -> {lang: Übersetzung}; Plural-Einträge: Tuple (singular, plural)
SINGULAR = {
    "Free Sticky Notes": {"de": "Freie Haftnotizen", "da": "Frie klistermærker", "it": "Note adesive libere", "fr": "Notes libres"},
    "New note": {"de": "Neue Notiz", "da": "Ny note", "it": "Nuova nota", "fr": "Nouvelle note"},
    "Hide all notes": {"de": "Alle Notizen ausblenden", "da": "Skjul alle noter", "it": "Nascondi tutte le note", "fr": "Masquer toutes les notes"},
    "Show all notes": {"de": "Alle Notizen anzeigen", "da": "Vis alle noter", "it": "Mostra tutte le note", "fr": "Afficher toutes les notes"},
    "Write something…": {"de": "Etwas notieren …", "da": "Skriv noget …", "it": "Scrivi qualcosa …", "fr": "Écrire quelque chose …"},
    "Undo": {"de": "Rückgängig", "da": "Fortryd", "it": "Annulla", "fr": "Annuler"},
    "Cut": {"de": "Ausschneiden", "da": "Klip", "it": "Taglia", "fr": "Couper"},
    "Copy": {"de": "Kopieren", "da": "Kopiér", "it": "Copia", "fr": "Copier"},
    "Paste": {"de": "Einfügen", "da": "Sæt ind", "it": "Incolla", "fr": "Coller"},
    "Select all": {"de": "Alles auswählen", "da": "Markér alt", "it": "Seleziona tutto", "fr": "Tout sélectionner"},
    "Transparency:": {"de": "Transparenz:", "da": "Gennemsigtighed:", "it": "Trasparenza:", "fr": "Transparence :"},
    'Bold': {"de": 'Fett', "da": 'Fed', "it": 'Grassetto', "fr": 'Gras'},
    'Italic': {"de": 'Kursiv', "da": 'Kursiv', "it": 'Corsivo', "fr": 'Italique'},
    'Heading': {"de": 'Überschrift', "da": 'Overskrift', "it": 'Titolo', "fr": 'Titre'},
    'Bulleted list': {"de": 'Aufzählung', "da": 'Punktliste', "it": 'Elenco puntato', "fr": 'Liste à puces'},
    'Checkbox': {"de": 'Checkbox', "da": 'Afkrydsningsfelt', "it": 'Casella di controllo', "fr": 'Case à cocher'},
    'Strikethrough': {"de": 'Durchgestrichen', "da": 'Gennemstreget', "it": 'Barrato', "fr": 'Barré'},
    'Smaller font': {"de": 'Schrift kleiner', "da": 'Mindre skrift', "it": 'Carattere più piccolo', "fr": 'Police plus petite'},
    'Larger font': {"de": 'Schrift größer', "da": 'Større skrift', "it": 'Carattere più grande', "fr": 'Police plus grande'},
    'Numbered list': {"de": 'Nummerierte Liste', "da": 'Nummereret liste', "it": 'Elenco numerato', "fr": 'Liste numérotée'},
    'Edit tables as text': {"de": 'Tabellen als Text bearbeiten', "da": 'Rediger tabeller som tekst', "it": 'Modifica tabelle come testo', "fr": 'Modifier les tableaux en texte'},
    "Sync with Notes app": {"de": "Mit Notes-App abgleichen", "da": "Synkroniser med Notes-appen", "it": "Sincronizza con l'app Notes", "fr": "Synchroniser avec l'application Notes"},
    "Notes synced with the Notes app cannot contain images. Turn off the Notes app sync for this note first.": {"de": "Mit der Notes-App abgeglichene Notizen können keine Bilder enthalten. Schalte zuerst den Notes-App-Abgleich dieser Notiz aus.", "da": "Noter, der synkroniseres med Notes-appen, kan ikke indeholde billeder. Slå først Notes-app-synkroniseringen fra for denne note.", "it": "Le note sincronizzate con l'app Notes non possono contenere immagini. Disattiva prima la sincronizzazione con Notes per questa nota.", "fr": "Les notes synchronisées avec l'application Notes ne peuvent pas contenir d'images. Désactivez d'abord la synchronisation avec Notes pour cette note."},
    "This note is synced: deleting it removes it on ALL devices and in the Notes app.": {"de": "Diese Notiz wird synchronisiert: Beim Löschen verschwindet sie auf ALLEN Geräten und in der Notes-App.", "da": "Denne note synkroniseres: Når du sletter den, forsvinder den på ALLE enheder og i Notes-appen.", "it": "Questa nota è sincronizzata: eliminandola scompare da TUTTI i dispositivi e dall'app Notes.", "fr": "Cette note est synchronisée : la supprimer la retire de TOUS les appareils et de l'application Notes."},
    "Font": {"de": "Schrift", "da": "Skrift", "it": "Carattere", "fr": "Écriture"},
    "Sync with Nextcloud": {"de": "Mit Nextcloud synchronisieren", "da": "Synkroniser med Nextcloud", "it": "Sincronizza con Nextcloud", "fr": "Synchroniser avec Nextcloud"},
    "Sync notes with Nextcloud (WebDAV)": {"de": "Notizen mit Nextcloud abgleichen (WebDAV)", "da": "Synkroniser noter med Nextcloud (WebDAV)", "it": "Sincronizza le note con Nextcloud (WebDAV)", "fr": "Synchroniser les notes avec Nextcloud (WebDAV)"},
    "Server address:": {"de": "Serveradresse:", "da": "Serveradresse:", "it": "Indirizzo del server:", "fr": "Adresse du serveur :"},
    "User name:": {"de": "Benutzername:", "da": "Brugernavn:", "it": "Nome utente:", "fr": "Nom d’utilisateur :"},
    "App password:": {"de": "App-Passwort:", "da": "App-adgangskode:", "it": "Password per app:", "fr": "Mot de passe d’application :"},
    "Folder on server:": {"de": "Ordner auf dem Server:", "da": "Mappe på serveren:", "it": "Cartella sul server:", "fr": "Dossier sur le serveur :"},
    "Full sync every:": {"de": "Vollständiger Abgleich alle:", "da": "Fuld synkronisering hver:", "it": "Sincronizzazione completa ogni:", "fr": "Synchronisation complète toutes les :"},
    "Changes are noticed within about 20 seconds anyway (and sent about 45 seconds after you edit). This interval is only a safety net: a full sync that also catches anything missed. 0 turns off the periodic sync and the 20-second check.": {"de": "Änderungen werden ohnehin nach etwa 20 Sekunden bemerkt (und etwa 45 Sekunden nach dem Bearbeiten gesendet). Dieses Intervall ist nur ein Sicherheitsnetz: ein vollständiger Abgleich, der auch Verpasstes erfasst. 0 schaltet den regelmäßigen Abgleich und die 20-Sekunden-Prüfung aus.", "da": "Ændringer opdages alligevel inden for ca. 20 sekunder (og sendes ca. 45 sekunder efter redigering). Dette interval er kun et sikkerhedsnet: en fuld synkronisering, der også fanger det, der blev overset. 0 slår den regelmæssige synkronisering og 20-sekunderskontrollen fra.", "it": "Le modifiche vengono comunque rilevate entro circa 20 secondi (e inviate circa 45 secondi dopo la modifica). Questo intervallo è solo una rete di sicurezza: una sincronizzazione completa che recupera anche ciò che è sfuggito. 0 disattiva la sincronizzazione periodica e il controllo di 20 secondi.", "fr": "Les modifications sont de toute façon détectées en 20 secondes environ (et envoyées environ 45 secondes après la modification). Cet intervalle n'est qu'un filet de sécurité : une synchronisation complète qui rattrape aussi ce qui a été manqué. 0 désactive la synchronisation périodique et la vérification toutes les 20 secondes."},
    "Sync every:": {"de": "Abgleich alle:", "da": "Synkroniser hver:", "it": "Sincronizza ogni:", "fr": "Synchroniser toutes les :"},
    "(0 = only after changes and manually)": {"de": "(0 = nur nach Änderungen und von Hand)", "da": "(0 = kun efter ændringer og manuelt)", "it": "(0 = solo dopo le modifiche e manualmente)", "fr": "(0 = seulement après des modifications et manuellement)"},
    "minutes": {"de": "Minuten", "da": "minutter", "it": "minuti", "fr": "minutes"},
    "Sync now": {"de": "Jetzt synchronisieren", "da": "Synkroniser nu", "it": "Sincronizza ora", "fr": "Synchroniser maintenant"},
    "Sync failed – click to retry": {"de": "Synchronisierung fehlgeschlagen – Klick zum Wiederholen", "da": "Synkronisering mislykkedes – klik for at prøve igen", "it": "Sincronizzazione non riuscita – clic per riprovare", "fr": "Échec de la synchronisation – cliquez pour réessayer"},
    "Sync active – click to sync now": {"de": "Synchronisierung aktiv – Klick für „Jetzt synchronisieren“", "da": "Synkronisering aktiv – klik for at synkronisere nu", "it": "Sincronizzazione attiva – clic per sincronizzare ora", "fr": "Synchronisation active – cliquez pour synchroniser maintenant"},
    "Sync active": {"de": "Synchronisierung aktiv", "da": "Synkronisering aktiv", "it": "Sincronizzazione attiva", "fr": "Synchronisation active"},
    "Sync failed – see settings": {"de": "Synchronisierung fehlgeschlagen – siehe Einstellungen", "da": "Synkronisering mislykkedes – se indstillinger", "it": "Sincronizzazione non riuscita – vedi impostazioni", "fr": "Échec de la synchronisation – voir les paramètres"},
    "Syncing …": {"de": "Synchronisiere …", "da": "Synkroniserer …", "it": "Sincronizzazione …", "fr": "Synchronisation …"},
    "Last sync: %1 – %2 sent, %3 received, %4 removed, %5 conflicts": {"de": "Letzter Abgleich: %1 – %2 gesendet, %3 empfangen, %4 entfernt, %5 Konflikte", "da": "Seneste synkronisering: %1 – %2 sendt, %3 modtaget, %4 fjernet, %5 konflikter", "it": "Ultima sincronizzazione: %1 – %2 inviate, %3 ricevute, %4 rimosse, %5 conflitti", "fr": "Dernière synchronisation : %1 – %2 envoyées, %3 reçues, %4 supprimées, %5 conflits"},
    "Please enter server address and user name.": {"de": "Bitte Serveradresse und Benutzernamen eintragen.", "da": "Angiv serveradresse og brugernavn.", "it": "Inserisci l’indirizzo del server e il nome utente.", "fr": "Veuillez saisir l’adresse du serveur et le nom d’utilisateur."},
    "Sign-in failed – check user name and app password.": {"de": "Anmeldung fehlgeschlagen – Benutzername und App-Passwort prüfen.", "da": "Login mislykkedes – kontrollér brugernavn og app-adgangskode.", "it": "Accesso non riuscito: controlla nome utente e password per app.", "fr": "Échec de la connexion – vérifiez le nom d’utilisateur et le mot de passe d’application."},
    "Server not reachable: %1": {"de": "Server nicht erreichbar: %1", "da": "Serveren kan ikke nås: %1", "it": "Server non raggiungibile: %1", "fr": "Serveur injoignable : %1"},
    "Sync script did not answer (python3 installed?).": {"de": "Das Abgleich-Skript hat nicht geantwortet (python3 installiert?).", "da": "Synkroniseringsscriptet svarede ikke (er python3 installeret?).", "it": "Lo script di sincronizzazione non ha risposto (python3 installato?).", "fr": "Le script de synchronisation n’a pas répondu (python3 installé ?)."},
    "Sync took too long.": {"de": "Der Abgleich hat zu lange gedauert.", "da": "Synkroniseringen tog for lang tid.", "it": "La sincronizzazione ha richiesto troppo tempo.", "fr": "La synchronisation a pris trop de temps."},
    "Sync failed: %1": {"de": "Abgleich fehlgeschlagen: %1", "da": "Synkronisering mislykkedes: %1", "it": "Sincronizzazione non riuscita: %1", "fr": "Échec de la synchronisation : %1"},
    "Use an app password (Nextcloud: Settings → Security). Only the content of the notes is synced (text, formatting, colour, font size, images); position, size and pin stay per computer.": {"de": "Verwende ein App-Passwort (Nextcloud: Einstellungen → Sicherheit). Abgeglichen wird nur der Inhalt der Notizen (Text, Formatierung, Farbe, Schriftgröße, Bilder); Position, Größe und Pin bleiben pro Rechner.", "da": "Brug en app-adgangskode (Nextcloud: Indstillinger → Sikkerhed). Kun noternes indhold synkroniseres (tekst, formatering, farve, skriftstørrelse, billeder); position, størrelse og nål forbliver pr. computer.", "it": "Usa una password per app (Nextcloud: Impostazioni → Sicurezza). Viene sincronizzato solo il contenuto delle note (testo, formattazione, colore, dimensione del carattere, immagini); posizione, dimensioni e puntina restano per ogni computer.", "fr": "Utilisez un mot de passe d’application (Nextcloud : Paramètres → Sécurité). Seul le contenu des notes est synchronisé (texte, mise en forme, couleur, taille d’écriture, images) ; position, taille et épingle restent propres à chaque ordinateur."},
    "Click Apply to start.": {"de": "Auf „Übernehmen“ klicken, um zu starten.", "da": "Klik på Anvend for at starte.", "it": "Fai clic su Applica per avviare.", "fr": "Cliquez sur Appliquer pour démarrer."},
    "Sync note": {"de": "Notiz synchronisieren", "da": "Synkroniser note", "it": "Sincronizza nota", "fr": "Synchroniser la note"},
    "Notes app: not active": {"de": "Notes-App: nicht aktiv", "da": "Notes-app: ikke aktiv", "it": "App Notes: non attiva", "fr": "App Notes : inactive"},
    "Notes app: error %1": {"de": "Notes-App: Fehler %1", "da": "Notes-app: fejl %1", "it": "App Notes: errore %1", "fr": "App Notes : erreur %1"},
    "Notes app: %1 written, %2 kept": {"de": "Notes-App: %1 geschrieben, %2 unverändert gelassen", "da": "Notes-app: %1 skrevet, %2 ladt uændret", "it": "App Notes: %1 scritti, %2 lasciati invariati", "fr": "App Notes : %1 écrits, %2 laissés inchangés"},
    "Notes app:": {"de": "Notes-App:", "da": "Notes-app:", "it": "App Notes:", "fr": "App Notes :"},
    "Sync the text with the Notes app": {"de": "Text mit der Notes-App abgleichen", "da": "Synkronisér teksten med Notes-appen", "it": "Sincronizza il testo con l'app Notes", "fr": "Synchroniser le texte avec l'app Notes"},
    "Notes app folder:": {"de": "Ordner der Notes-App:", "da": "Notes-appens mappe:", "it": "Cartella dell'app Notes:", "fr": "Dossier de l'app Notes :"},
    "Writes the text of synced notes as .md files into the subfolder “FreeStickyNotes” of the Notes app folder, and takes text changes made to these files there back into the sticky notes. Existing Notes app notes are never touched, and new Notes app notes are not imported. Colour, size and images are not transferred.": {"de": "Schreibt den Text der abgeglichenen Notizen als .md-Dateien in den Unterordner „FreeStickyNotes“ des Notes-App-Ordners und übernimmt dort vorgenommene Textänderungen an diesen Dateien zurück in die Haftnotizen. Vorhandene Notizen der Notes-App werden nie angefasst, neue Notizen der Notes-App werden nicht importiert. Farbe, Größe und Bilder werden nicht übertragen.", "da": "Skriver teksten i de synkroniserede noter som .md-filer i undermappen “FreeStickyNotes” i Notes-appens mappe og overfører tekstændringer, der er foretaget i disse filer dér, tilbage til sedlerne. Eksisterende noter i Notes-appen røres aldrig, og nye noter i Notes-appen importeres ikke. Farve, størrelse og billeder overføres ikke.", "it": "Scrive il testo delle note sincronizzate come file .md nella sottocartella «FreeStickyNotes» della cartella dell'app Notes e riporta nelle note adesive le modifiche al testo fatte lì a questi file. Le note esistenti dell'app Notes non vengono mai toccate e le nuove note dell'app Notes non vengono importate. Colore, dimensione e immagini non vengono trasferiti.", "fr": "Écrit le texte des notes synchronisées sous forme de fichiers .md dans le sous-dossier « FreeStickyNotes » du dossier de l'app Notes et reporte dans les notes autocollantes les modifications de texte faites à cet endroit sur ces fichiers. Les notes existantes de l'app Notes ne sont jamais touchées, et les nouvelles notes de l'app Notes ne sont pas importées. La couleur, la taille et les images ne sont pas transférées."},
    "Sync": {"de": "Synchronisation", "da": "Synk", "it": "Sincronizzazione", "fr": "Synchronisation"},
    "Clear note": {"de": "Notiz leeren", "da": "Ryd note", "it": "Svuota nota", "fr": "Vider la note"},
    "Larger text": {"de": "Größere Schrift", "da": "Større tekst", "it": "Testo più grande", "fr": "Texte plus grand"},
    "Smaller text": {"de": "Kleinere Schrift", "da": "Mindre tekst", "it": "Testo più piccolo", "fr": "Texte plus petit"},
    "Reset note positions": {"de": "Notizpositionen zurücksetzen", "da": "Nulstil notepositioner", "it": "Reimposta posizioni delle note", "fr": "Réinitialiser les positions des notes"},
    "Save positions": {"de": "Positionen speichern", "da": "Gem positioner", "it": "Salva posizioni", "fr": "Enregistrer les positions"},
    "Reading positions failed": {"de": "Positionen lesen fehlgeschlagen", "da": "Læsning af positioner mislykkedes", "it": "Lettura delle posizioni non riuscita", "fr": "Échec de la lecture des positions"},
    "Delete note": {"de": "Notiz löschen", "da": "Slet note", "it": "Elimina nota", "fr": "Supprimer la note"},
    "Click again to delete": {"de": "Zum Löschen erneut klicken", "da": "Klik igen for at slette", "it": "Clicca di nuovo per eliminare", "fr": "Cliquer à nouveau pour supprimer"},
    'General': {'de': 'Allgemein', 'da': 'Generelt', 'it': 'Generale', 'fr': 'Général'},
    'Note': {'de': 'Notiz', 'da': 'Note', 'it': 'Nota', 'fr': 'Note'},
    'There are no notes to export.': {'de': 'Es sind keine Notizen zum Exportieren vorhanden.', 'da': 'Der er ingen noter at eksportere.', 'it': 'Non ci sono note da esportare.', 'fr': "Il n'y a aucune note à exporter."},
    'Export failed.': {'de': 'Export fehlgeschlagen.', 'da': 'Eksport mislykkedes.', 'it': 'Esportazione non riuscita.', 'fr': "Échec de l'exportation."},
    'Export notes': {'de': 'Notizen exportieren', 'da': 'Eksportér noter', 'it': 'Esporta note', 'fr': 'Exporter les notes'},
    'Text file (*.txt)': {'de': 'Textdatei (*.txt)', 'da': 'Tekstfil (*.txt)', 'it': 'File di testo (*.txt)', 'fr': 'Fichier texte (*.txt)'},
    'ZIP with all three formats (*.zip)': {'de': 'ZIP mit allen drei Formaten (*.zip)', 'da': 'ZIP med alle tre formater (*.zip)', 'it': 'ZIP con tutti e tre i formati (*.zip)', 'fr': 'ZIP avec les trois formats (*.zip)'},
    'Markdown (*.md)': {'de': 'Markdown (*.md)', 'da': 'Markdown (*.md)', 'it': 'Markdown (*.md)', 'fr': 'Markdown (*.md)'},
    'JSON, can be re-imported (*.json)': {'de': 'JSON, wieder importierbar (*.json)', 'da': 'JSON, kan importeres igen (*.json)', 'it': 'JSON, reimportabile (*.json)', 'fr': 'JSON, réimportable (*.json)'},
    'New notes': {'de': 'Neue Notizen', 'da': 'Nye noter', 'it': 'Nuove note', 'fr': 'Nouvelles notes'},
    'Default size:': {'de': 'Standardgröße:', 'da': 'Standardstørrelse:', 'it': 'Dimensione predefinita:', 'fr': 'Taille par défaut :'},
    'Appearance': {'de': 'Aussehen', 'da': 'Udseende', 'it': 'Aspetto', 'fr': 'Apparence'},
    'Autostart:': {'de': 'Autostart:', 'da': 'Autostart:', 'it': 'Avvio automatico:', 'fr': 'Démarrage automatique :'},
    'Start at login': {'de': 'Beim Anmelden starten', 'da': 'Start ved login', 'it': "Avvia all'accesso", 'fr': "Démarrer à l'ouverture de session"},
    'Paper corner:': {'de': 'Papierecke:', 'da': 'Papirhjørne:', 'it': 'Angolo di carta:', 'fr': 'Coin de papier :'},
    'Show curled corner at the bottom left': {'de': 'Umgeblätterte Ecke unten links anzeigen', 'da': 'Vis ombukket hjørne nederst til venstre', 'it': "Mostra l'angolo piegato in basso a sinistra", 'fr': 'Afficher le coin corné en bas à gauche'},
    'Startup': {'de': 'Start', 'da': 'Start', 'it': 'Avvio', 'fr': 'Démarrage'},
    'Export': {'de': 'Export', 'da': 'Eksport', 'it': 'Esporta', 'fr': 'Exportation'},
    'Notes:': {'de': 'Notizen:', 'da': 'Noter:', 'it': 'Note:', 'fr': 'Notes :'},
    'Export all notes …': {'de': 'Alle Notizen exportieren …', 'da': 'Eksportér alle noter …', 'it': 'Esporta tutte le note …', 'fr': 'Exporter toutes les notes …'},
    'Autostart:': {'de': 'Autostart:', 'da': 'Autostart:', 'it': 'Avvio automatico:', 'fr': 'Démarrage automatique :'},
    'Show notes automatically when Plasma starts': {'de': 'Notizen beim Start von Plasma automatisch anzeigen', 'da': 'Vis noter automatisk, når Plasma starter', 'it': "Mostra le note automaticamente all'avvio di Plasma", 'fr': 'Afficher les notes automatiquement au démarrage de Plasma'},
    'The widget itself always starts with Plasma. Without this option the notes stay hidden until you click the tray icon.': {'de': 'Das Widget selbst startet immer mit Plasma. Ohne diese Option bleiben die Notizen verborgen, bis du auf das Symbol im Systemabschnitt klickst.', 'da': 'Widgetten selv starter altid med Plasma. Uden denne indstilling forbliver noterne skjult, indtil du klikker på ikonet i systembakken.', 'it': "Il widget stesso si avvia sempre con Plasma. Senza questa opzione le note restano nascoste finché non clicchi sull'icona nell'area di notifica.", 'fr': "Le widget démarre toujours avec Plasma. Sans cette option, les notes restent masquées jusqu'à ce que vous cliquiez sur l'icône de la zone de notification."},
    'Pin to desktop': {'de': 'Auf Desktop pinnen', 'da': 'Fastgør til skrivebordet', 'it': 'Fissa sul desktop', 'fr': 'Épingler au bureau'},
    'Settings': {'de': 'Einstellungen', 'da': 'Indstillinger', 'it': 'Impostazioni', 'fr': 'Paramètres'},
    'Options': {'de': 'Optionen', 'da': 'Valgmuligheder', 'it': 'Opzioni', 'fr': 'Options'},
    'Close': {'de': 'Schließen', 'da': 'Luk', 'it': 'Chiudi', 'fr': 'Fermer'},
    'Tray icon colour': {'de': 'Symbolfarbe im Infobereich', 'da': 'Ikonfarve i systembakken', 'it': 'Colore icona nella barra di sistema', 'fr': "Couleur de l'icône de la zone de notification"},
    'Automatic': {'de': 'Automatisch', 'da': 'Automatisk', 'it': 'Automatico', 'fr': 'Automatique'},
    'White': {'de': 'Weiß', 'da': 'Hvid', 'it': 'Bianco', 'fr': 'Blanc'},
    'Black': {'de': 'Schwarz', 'da': 'Sort', 'it': 'Nero', 'fr': 'Noir'},
    'Quit': {'de': 'Beenden', 'da': 'Afslut', 'it': 'Esci', 'fr': 'Quitter'},
    'Show or hide notes': {'de': 'Notizen ein-/ausblenden', 'da': 'Vis eller skjul noter', 'it': 'Mostra o nascondi le note', 'fr': 'Afficher ou masquer les notes'},
    'About': {'de': 'Über', 'da': 'Om', 'it': 'Informazioni', 'fr': 'À propos'},
    'Freely movable sticky notes for the desktop': {'de': 'Frei verschiebbare Haftnotizen für den Desktop', 'da': 'Frit flytbare klistermærker til skrivebordet', 'it': 'Note adesive liberamente spostabili per il desktop', 'fr': 'Notes autocollantes librement déplaçables pour le bureau'},
    'Updates': {'de': 'Updates', 'da': 'Opdateringer', 'it': 'Aggiornamenti', 'fr': 'Mises à jour'},
    'Updates:': {'de': 'Updates:', 'da': 'Opdateringer:', 'it': 'Aggiornamenti:', 'fr': 'Mises à jour :'},
    'Check for updates automatically': {'de': 'Automatisch nach Updates suchen', 'da': 'Søg automatisk efter opdateringer', 'it': 'Cerca automaticamente gli aggiornamenti', 'fr': 'Rechercher automatiquement les mises à jour'},
    'Version %1 is available.': {'de': 'Version %1 ist verfügbar.', 'da': 'Version %1 er tilgængelig.', 'it': 'La versione %1 è disponibile.', 'fr': 'La version %1 est disponible.'},
    'Click to install.': {'de': 'Zum Installieren klicken.', 'da': 'Klik for at installere.', 'it': 'Fai clic per installare.', 'fr': 'Cliquez pour installer.'},
    'Update available: version %1 – install now': {'de': 'Update verfügbar: Version %1 – jetzt installieren', 'da': 'Opdatering tilgængelig: version %1 – installér nu', 'it': 'Aggiornamento disponibile: versione %1 – installa ora', 'fr': 'Mise à jour disponible : version %1 – installer maintenant'},
    'About – version %1': {'de': 'Über – Version %1', 'da': 'Om – version %1', 'it': 'Informazioni – versione %1', 'fr': 'À propos – version %1'},
    'Version %1': {'de': 'Version %1', 'da': 'Version %1', 'it': 'Versione %1', 'fr': 'Version %1'},
    'Up to date – version %1': {'de': 'Aktuell – Version %1', 'da': 'Opdateret – version %1', 'it': 'Aggiornato – versione %1', 'fr': 'À jour – version %1'},
    'Check for updates …': {'de': 'Nach Updates suchen …', 'da': 'Søg efter opdateringer …', 'it': 'Cerca aggiornamenti …', 'fr': 'Rechercher des mises à jour …'},
    'Update failed – try again': {'de': 'Update fehlgeschlagen – erneut versuchen', 'da': 'Opdatering mislykkedes – prøv igen', 'it': 'Aggiornamento non riuscito – riprova', 'fr': 'Échec de la mise à jour – réessayer'},
    'Update failed': {'de': 'Update fehlgeschlagen', 'da': 'Opdatering mislykkedes', 'it': 'Aggiornamento non riuscito', 'fr': 'Échec de la mise à jour'},
    'Details: %1': {'de': 'Details: %1', 'da': 'Detaljer: %1', 'it': 'Dettagli: %1', 'fr': 'Détails : %1'},
    'Update failed (details: /tmp/fsn-update.log) – try again': {'de': 'Update fehlgeschlagen (Details: /tmp/fsn-update.log) – erneut versuchen', 'da': 'Opdatering mislykkedes (detaljer: /tmp/fsn-update.log) – prøv igen', 'it': 'Aggiornamento non riuscito (dettagli: /tmp/fsn-update.log) – riprova', 'fr': 'Échec de la mise à jour (détails : /tmp/fsn-update.log) – réessayer'},
    'Apply': {'de': 'Übernehmen', 'da': 'Anvend', 'it': 'Applica', 'fr': 'Appliquer'},
    'Install now': {'de': 'Jetzt installieren', 'da': 'Installér nu', 'it': 'Installa ora', 'fr': 'Installer maintenant'},
    'Settings → About → Update': {'de': 'Einstellungen → Über → Update', 'da': 'Indstillinger → Om → Opdatering', 'it': 'Impostazioni → Informazioni → Aggiornamento', 'fr': 'Paramètres → À propos → Mise à jour'},
    'Checking for updates …': {'de': 'Suche nach Updates …', 'da': 'Søger efter opdateringer …', 'it': 'Ricerca aggiornamenti …', 'fr': 'Recherche de mises à jour …'},
    'Version %1 available – install now': {'de': 'Version %1 verfügbar – jetzt installieren', 'da': 'Version %1 tilgængelig – installér nu', 'it': 'Versione %1 disponibile – installa ora', 'fr': 'Version %1 disponible – installer maintenant'},
    'Latest version already installed': {'de': 'Neueste Version bereits installiert', 'da': 'Nyeste version er allerede installeret', 'it': 'Ultima versione già installata', 'fr': 'Dernière version déjà installée'},
    'Update check failed – open releases page': {'de': 'Prüfung fehlgeschlagen – Release-Seite öffnen', 'da': 'Kontrol mislykkedes – åbn udgivelsessiden', 'it': 'Controllo non riuscito – apri la pagina delle release', 'fr': 'Échec de la vérification – ouvrir la page des versions'},
    'Downloading and installing … Plasma restarts afterwards.': {'de': 'Wird heruntergeladen und installiert … Plasma startet danach neu.', 'da': 'Henter og installerer … Plasma genstarter bagefter.', 'it': 'Download e installazione in corso … Plasma si riavvia dopo.', 'fr': 'Téléchargement et installation … Plasma redémarre ensuite.'},
    'Downloading and installing … the app restarts afterwards.': {'de': 'Wird heruntergeladen und installiert … die App startet danach neu.', 'da': 'Henter og installerer … appen genstarter bagefter.', 'it': 'Download e installazione in corso … l’app si riavvia dopo.', 'fr': 'Téléchargement et installation … l’application redémarre ensuite.'},
    'Website:': {'de': 'Webseite:', 'da': 'Websted:', 'it': 'Sito web:', 'fr': 'Site web :'},
    'License:': {'de': 'Lizenz:', 'da': 'Licens:', 'it': 'Licenza:', 'fr': 'Licence :'},
    'Author:': {'de': 'Autor:', 'da': 'Forfatter:', 'it': 'Autore:', 'fr': 'Auteur :'},
    'Behavior': {'de': 'Verhalten', 'da': 'Adfærd', 'it': 'Comportamento', 'fr': 'Comportement'},
    'Click, middle click or %1 + click: back to normal window': {'de': 'Klick, Mittelklick oder %1 + Klick: zurück zum normalen Fenster', 'da': 'Klik, midterklik eller %1 + klik: tilbage til normalt vindue', 'it': 'Clic, clic centrale o %1 + clic: torna a finestra normale', 'fr': 'Clic, clic milieu ou %1 + clic : revenir à une fenêtre normale'},
    'Click: unpin from desktop': {'de': 'Klick: vom Desktop lösen', 'da': 'Klik: frigør fra skrivebordet', 'it': 'Clic: stacca dal desktop', 'fr': 'Clic : détacher du bureau'},
    'Click: pin to desktop': {'de': 'Klick: auf den Desktop pinnen', 'da': 'Klik: fastgør til skrivebordet', 'it': 'Clic: fissa al desktop', 'fr': 'Clic : épingler au bureau'},
    'Middle click or %1 + click: always on top': {'de': 'Mittelklick oder %1 + Klick: immer im Vordergrund', 'da': 'Midterklik eller %1 + klik: altid øverst', 'it': 'Clic centrale o %1 + clic: sempre in primo piano', 'fr': 'Clic milieu ou %1 + clic : toujours au premier plan'},
    'Always on top:': {'de': 'Immer im Vordergrund:', 'da': 'Altid øverst:', 'it': 'Sempre in primo piano:', 'fr': 'Toujours au premier plan :'},
    'Ctrl': {'de': 'Strg', 'da': 'Ctrl', 'it': 'Ctrl', 'fr': 'Ctrl'},
    'Alt': {'de': 'Alt', 'da': 'Alt', 'it': 'Alt', 'fr': 'Alt'},
    'Shift': {'de': 'Umschalt', 'da': 'Shift', 'it': 'Maiusc', 'fr': 'Maj'},
    'Meta': {'de': 'Meta', 'da': 'Meta', 'it': 'Meta', 'fr': 'Meta'},
    '+ click on the pin': {'de': '+ Klick auf die Nadel', 'da': '+ klik på nålen', 'it': '+ clic sulla puntina', 'fr': '+ clic sur la punaise'},
    'Always on top': {'de': 'Immer im Vordergrund', 'da': 'Altid øverst', 'it': 'Sempre in primo piano', 'fr': 'Toujours au premier plan'},
    'Back to normal window': {'de': 'Zurück zum normalen Fenster', 'da': 'Tilbage til normalt vindue', 'it': 'Torna a finestra normale', 'fr': 'Revenir à une fenêtre normale'},
    'Unpin from desktop': {'de': 'Vom Desktop lösen', 'da': 'Frigør fra skrivebordet', 'it': 'Stacca dal desktop', 'fr': 'Détacher du bureau'},
    'Pinning:': {'de': 'Pinnen:', 'da': 'Fastgørelse:', 'it': 'Fissaggio:', 'fr': 'Épinglage :'},
    'Pin new notes to the desktop': {'de': 'Neue Notizen auf den Desktop pinnen', 'da': 'Fastgør nye noter til skrivebordet', 'it': 'Fissa le nuove note sul desktop', 'fr': 'Épingler les nouvelles notes au bureau'},
    'Pinned notes (pin) stay on the desktop below other windows and cannot be moved. Click the pin in a note to pin or unpin it.': {'de': 'Gepinnte Notizen (Stecknadel) bleiben auf dem Desktop hinter anderen Fenstern und lassen sich nicht verschieben. Zum Pinnen oder Lösen auf die Nadel in der Notiz klicken.', 'da': 'Fastgjorte noter (knappenål) bliver på skrivebordet bag andre vinduer og kan ikke flyttes. Klik på nålen i en note for at fastgøre eller frigøre den.', 'it': 'Le note fissate (puntina) restano sul desktop dietro le altre finestre e non possono essere spostate. Clicca sulla puntina nella nota per fissarla o staccarla.', 'fr': "Les notes épinglées (punaise) restent sur le bureau derrière les autres fenêtres et ne peuvent pas être déplacées. Cliquez sur la punaise dans la note pour l'épingler ou la détacher."},
    'Install wl-clipboard (or xclip) to paste images.': {'de': 'Zum Einfügen von Bildern wl-clipboard (oder xclip) installieren.', 'da': 'Installér wl-clipboard (eller xclip) for at indsætte billeder.', 'it': 'Installa wl-clipboard (o xclip) per incollare le immagini.', 'fr': 'Installez wl-clipboard (ou xclip) pour coller des images.'},
    'No image in the clipboard.': {'de': 'Kein Bild in der Zwischenablage.', 'da': 'Intet billede i udklipsholderen.', 'it': 'Nessuna immagine negli appunti.', 'fr': 'Aucune image dans le presse-papiers.'},
    'Could not copy the image.': {'de': 'Das Bild konnte nicht kopiert werden.', 'da': 'Billedet kunne ikke kopieres.', 'it': "Impossibile copiare l'immagine.", 'fr': "Impossible de copier l'image."},
    'Audio needs the Qt Multimedia QML module (qml6-module-qtmultimedia).': {'de': 'Audio benötigt das Qt-Multimedia-QML-Modul (qml6-module-qtmultimedia).', 'da': 'Lyd kræver Qt Multimedia QML-modulet (qml6-module-qtmultimedia).', 'it': 'L\'audio richiede il modulo QML Qt Multimedia (qml6-module-qtmultimedia).', 'fr': 'L\'audio nécessite le module QML Qt Multimedia (qml6-module-qtmultimedia).'},
    'Text color:': {'de': 'Textfarbe:', 'da': 'Tekstfarve:', 'it': 'Colore del testo:', 'fr': 'Couleur du texte :'},
    'Text color': {'de': 'Textfarbe', 'da': 'Tekstfarve', 'it': 'Colore del testo', 'fr': 'Couleur du texte'},
    'Choose…': {'de': 'Wählen …', 'da': 'Vælg …', 'it': 'Scegli …', 'fr': 'Choisir …'},
    'Reset': {'de': 'Zurücksetzen', 'da': 'Nulstil', 'it': 'Ripristina', 'fr': 'Réinitialiser'},
    'Volume %1 %': {'de': 'Lautstärke %1 %', 'da': 'Lydstyrke %1 %', 'it': 'Volume %1 %', 'fr': 'Volume %1 %'},
    'Color intensity:': {'de': 'Farbintensität:', 'da': 'Farveintensitet:', 'it': 'Intensità del colore:', 'fr': 'Intensité des couleurs :'},
    'File icons:': {'de': 'Dateisymbole:', 'da': 'Filikoner:', 'it': 'Icone dei file:', 'fr': 'Icônes de fichiers :'},
    'System icons': {'de': 'Systemsymbole', 'da': 'Systemikoner', 'it': 'Icone di sistema', 'fr': 'Icônes système'},
    'Text symbols': {'de': 'Textsymbole', 'da': 'Tekstsymboler', 'it': 'Simboli di testo', 'fr': 'Symboles texte'},
    'Display:': {'de': 'Anzeige:', 'da': 'Visning:', 'it': 'Visualizzazione:', 'fr': 'Affichage :'},
    'Shadow': {'de': 'Schatten', 'da': 'Skygge', 'it': 'Ombra', 'fr': 'Ombre'},
    'Paper corner': {'de': 'Papierecke', 'da': 'Papirhjørne', 'it': 'Angolo di carta', 'fr': 'Coin de papier'},
    'Shadow:': {'de': 'Schatten:', 'da': 'Skygge:', 'it': 'Ombra:', 'fr': 'Ombre :'},
    'Show a drop shadow around notes': {'de': 'Schatten um die Notizen anzeigen', 'da': 'Vis skygge omkring noter', 'it': 'Mostra un\'ombra attorno alle note', 'fr': 'Afficher une ombre autour des notes'},
    'Select some text first.': {'de': 'Bitte zuerst Text markieren.', 'da': 'Markér først noget tekst.', 'it': 'Seleziona prima del testo.', 'fr': "Sélectionnez d'abord du texte."},
    'Select text only (no images).': {'de': 'Nur Text markieren (keine Bilder).', 'da': 'Markér kun tekst (ingen billeder).', 'it': 'Seleziona solo testo (senza immagini).', 'fr': 'Sélectionnez uniquement du texte (sans images).'},
}
PLURALS = {
    ("%1 note", "%1 notes"): {
        "de": ("%1 Notiz", "%1 Notizen"),
        "da": ("%1 note", "%1 noter"),
        "it": ("%1 nota", "%1 note"),
        "fr": ("%1 note", "%1 notes"),
    },
    ("%1 note exported to %2", "%1 notes exported to %2"): {
        "de": ("%1 Notiz exportiert nach %2", "%1 Notizen exportiert nach %2"),
        "da": ("%1 note eksporteret til %2", "%1 noter eksporteret til %2"),
        "it": ("%1 nota esportata in %2", "%1 note esportate in %2"),
        "fr": ("%1 note exportée vers %2", "%1 notes exportées vers %2"),
    },
}


# weitere Sprachen (es, pt_BR, nl, pl, ja, zh_CN) aus extra_langs.py zusammenführen
import extra_langs as _x
PLURAL.update(_x.PLURAL)
for _mid in SINGULAR:
    assert _mid in _x.SINGULAR, "Übersetzung fehlt in extra_langs.py: " + _mid
    SINGULAR[_mid].update(dict(zip(_x.LANGS, _x.SINGULAR[_mid])))
for _k in _x.SINGULAR:
    assert _k in SINGULAR, "unbekannter Text in extra_langs.py: " + _k
for _k, _v in PLURALS.items():
    for _l in _x.LANGS:
        _v[_l] = _x.PLURALS[_k][_l]


def esc(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def write_po(lang):
    lines = [
        f"# Free Sticky Notes {lang} translation, version 1.39.12",
        'msgid ""', 'msgstr ""',
        '"Project-Id-Version: org.chesi.freenotes 1.39.12\\n"',
        f'"Language: {lang}\\n"',
        '"MIME-Version: 1.0\\n"',
        '"Content-Type: text/plain; charset=UTF-8\\n"',
        '"Content-Transfer-Encoding: 8bit\\n"',
        f'"Plural-Forms: {PLURAL[lang]}\\n"', "",
    ]
    for mid, tr in SINGULAR.items():
        lines += [f'msgid "{esc(mid)}"', f'msgstr "{esc(tr[lang])}"', ""]
    for (s, p), tr in PLURALS.items():
        lines += [f'msgid "{esc(s)}"', f'msgid_plural "{esc(p)}"',
                  *[f'msgstr[{i}] "{esc(t)}"' for i, t in enumerate(tr[lang])], ""]
    with open(os.path.join(HERE, f"{lang}.po"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


def write_mo(lang):
    entries = {"": f"Content-Type: text/plain; charset=UTF-8\nLanguage: {lang}\nPlural-Forms: {PLURAL[lang]}\n"}
    for mid, tr in SINGULAR.items():
        entries[mid] = tr[lang]
    for (s, p), tr in PLURALS.items():
        entries[s + "\0" + p] = "\0".join(tr[lang])
    keys = sorted(entries)
    ids = b""
    strs = b""
    offsets = []
    for k in keys:
        kb = k.encode("utf-8")
        vb = entries[k].encode("utf-8")
        offsets.append((len(ids), len(kb), len(strs), len(vb)))
        ids += kb + b"\0"
        strs += vb + b"\0"
    n = len(keys)
    keystart = 7 * 4 + 16 * n
    valuestart = keystart + len(ids)
    koffsets, voffsets = [], []
    for o1, l1, o2, l2 in offsets:
        koffsets += [l1, o1 + keystart]
        voffsets += [l2, o2 + valuestart]
    out = struct.pack("Iiiiiii", 0x950412DE, 0, n, 7 * 4, 7 * 4 + n * 8, 0, 0)
    out += struct.pack("%di" % len(koffsets), *koffsets)
    out += struct.pack("%di" % len(voffsets), *voffsets)
    out += ids + strs
    d = os.path.join(LOCALE_DIR, lang, "LC_MESSAGES")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, DOMAIN + ".mo"), "wb") as f:
        f.write(out)


def write_pot():
    lines = ['msgid ""', 'msgstr ""', '"Project-Id-Version: org.chesi.freenotes 1.39.12\\n"',
             '"Content-Type: text/plain; charset=UTF-8\\n"', ""]
    for mid in SINGULAR:
        lines += [f'msgid "{esc(mid)}"', 'msgstr ""', ""]
    for (s, p) in PLURALS:
        lines += [f'msgid "{esc(s)}"', f'msgid_plural "{esc(p)}"', 'msgstr[0] ""', 'msgstr[1] ""', ""]
    with open(os.path.join(HERE, "template.pot"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


if __name__ == "__main__":
    write_pot()
    for code in PLURAL:
        write_po(code)
        write_mo(code)
        print("OK", code)
