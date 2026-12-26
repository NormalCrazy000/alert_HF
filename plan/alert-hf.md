# alert-hf: Avvisi su vulnerabilità e attacchi

App Android in Flutter che controlla fonti pubbliche di sicurezza e avvisa quando una notizia riguarda un nome che segui (Nexi, Unieuro, Ubuntu…).
Ogni notizia viene notificata una volta sola, e di nuovo soltanto se cambia. Cinque punti, da costruire in ordine.

## 1. filtri: Base dell'app e filtri

App Android installabile con la sezione Filtri: crea, modifica, attiva, elimina, esporta e importa.
È la base su cui poggiano fonti, storico e notifiche.

### Decisions
- Solo Android 8 o successivo, interfaccia in italiano, installazione via APK. Nessun server: i dati restano sul telefono.
- Flutter 3.50.1, già installato in `/opt/flutter`; database SQLite.
- Librerie: solo versioni uscite da almeno 30 giorni e senza vulnerabilità note, anche per quelle indirette. Uniche eccezioni: versioni imposte da Flutter e correzioni di sicurezza, annotate nel README.
- Versioni esatte: `sqflite` 2.4.4, `file_picker` 13.1.0. `pubspec.lock` nel repository, con hash, e installazione con `flutter pub get --enforce-lockfile`.
- Un filtro ha: nome unico, attivo sì/no, una o più parole da cercare, parole da escludere, gravità minima facoltativa (bassa, media, alta, critica).
- Le parole si cercano intere, ignorando maiuscole e accenti: "nexi" non scatta su "connexion".
- Se la fonte non indica la gravità, la notizia passa comunque.
- L'esportazione è un file JSON con numero di versione. L'importazione chiede se unire (a parità di nome vince il file) o sostituire tutto.
- Il file importato viene controllato per intero prima di scrivere: se non è valido o supera 1 MB, non cambia nulla e l'app spiega perché.

### Changes
- Progetto Flutter alla radice del repository, con `.gitignore` che esclude chiavi di firma e file di build; backup automatico Android disattivato.
- `lib/data/`: database con migrazioni e tabella dei filtri.
- `lib/filters/`: modello, confronto delle parole, import/export, schermate elenco e modifica.
- `.github/dependabot.yml`: ogni settimana propone gli aggiornamenti usciti da almeno 30 giorni; quelli di sicurezza arrivano subito.
- Test su confronto delle parole, import/export e file non validi. README con compilazione e installazione.

## 2. lingue: Interfaccia in italiano e inglese, documentazione in inglese

L'app segue la lingua del telefono: italiano se è in italiano, inglese in tutti gli altri casi.
Viene prima delle fonti, così le schermate successive nascono già in due lingue.

### Decisions
- App Flutter solo Android, senza server; dati in SQLite.
- Traduzioni con lo strumento ufficiale di Flutter (`gen-l10n`) e un file ARB per lingua. Servono `flutter_localizations`, che fa parte di Flutter, e `intl` nella versione imposta da Flutter.
- Nessun selettore dentro l'app. Da Android 13 la lingua si può scegliere per la singola app nelle impostazioni del telefono.
- Vanno tradotti tutti i testi visibili, compresi gli errori dei campi, i motivi di rifiuto di un file importato e il nome proposto per l'esportazione.
- Il formato del file esportato non cambia: un file creato in una lingua si importa anche nell'altra.
- I dati dell'utente (nomi e parole dei filtri) e le notizie restano nella lingua originale.
- Se un testo manca in una delle due lingue, i test falliscono.
- README e altra documentazione in inglese, come i commenti nel codice. Questo piano resta in italiano.

### Changes
- `lib/l10n/`: file ARB in italiano e in inglese; `l10n.yaml` con la configurazione.
- `lib/filters/`: il modello e il controllo dei file indicano quale errore c'è, e le schermate lo traducono. Oggi i messaggi in italiano sono scritti nel modello.
- `lib/main.dart`: lingue supportate, con l'inglese per ogni altra lingua. `android/`: elenco delle lingue per le impostazioni di Android.
- `README.md` tradotto in inglese.
- Test delle schermate in entrambe le lingue, con un telefono in una terza lingua e sulla completezza delle traduzioni.

## 3. fonti: Fonti dati

Sezione Fonti con un elenco predefinito già pronto e la possibilità di aggiungere feed propri.
Ogni fonte si può attivare, disattivare e provare subito, per vedere cosa restituisce.

### Decisions
- App Flutter solo Android, in italiano e inglese, senza server; dati in SQLite.
- Librerie: solo versioni uscite da almeno 30 giorni, senza vulnerabilità note, seguite da Dependabot e bloccate in `pubspec.lock`. Qui: `http` 1.6.0 e `xml` 7.0.1.
- Predefinite attive, tutte provate il 25/12/2026, in formato RSS dove non indicato:
  - CSIRT Italia: `https://www.acn.gov.it/portale/feedrss/-/journal/rss/20119/723192`
  - CERT-AGID: `https://cert-agid.gov.it/feed/`
  - Ubuntu Security Notices: `https://ubuntu.com/security/notices/rss.xml`
  - CISA KEV, vulnerabilità già sfruttate (JSON): `https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json`
  - NVD, tutte le CVE (JSON): `https://services.nvd.nist.gov/rest/json/cves/2.0`
  - Have I Been Pwned, furti di dati (JSON): `https://haveibeenpwned.com/api/v3/breaches`
  - Ransomware.live, aziende colpite: `https://www.ransomware.live/rss.xml`
  - BleepingComputer: `https://www.bleepingcomputer.com/feed/`
  - The Hacker News: `https://feeds.feedburner.com/TheHackersNews`
  - Google News Italia: `https://news.google.com/rss/search`, una ricerca per ogni filtro attivo.
- Predefinite spente: Debian (`https://www.debian.org/security/dsa`) e Microsoft MSRC (`https://api.msrc.microsoft.com/update-guide/rss`, 3,5 MB per lettura).
- Google News unisce le parole del filtro a termini come attacco, hacker, data breach, ransomware e vulnerabilità. L'app avvisa che quelle parole vengono inviate a Google.
- L'utente può aggiungere feed RSS, Atom o RDF. Le predefinite si spengono ma non si eliminano, e si possono ripristinare.
- Intervallo generale di 300 secondi, minimo 60, modificabile per fonte. Partono più lente Google News (900 secondi) e Have I Been Pwned (6 ore).
- Solo HTTPS, massimo 30 secondi e 10 MB per risposta. Se la fonte lo supporta, si riscarica solo ciò che è cambiato.
- Sicurezza: dalle fonti si legge solo testo RSS/Atom/RDF o JSON; ogni altro contenuto viene rifiutato. Niente immagini, allegati, script o file salvati sul telefono, e le pagine degli articoli non vengono mai scaricate.
- L'HTML dentro le notizie diventa testo semplice. Nei file XML le entità esterne non vengono mai caricate.
- I reindirizzamenti sono al massimo 5, solo HTTPS e mai verso indirizzi della rete locale; lo stesso vale per i feed aggiunti a mano.
- NVD si legge a pagine, dall'ultimo controllo riuscito, entro i suoi limiti: 5 richieste ogni 30 secondi e 120 giorni per ricerca.
- Una fonte in errore non blocca le altre: l'app mostra l'errore e l'ultimo controllo riuscito.
- Ogni filtro vale su tutte le fonti attive oppure solo su quelle scelte. All'importazione, le fonti sconosciute vengono ignorate e segnalate.

### Changes
- `lib/data/`: migrazione con tabella delle fonti, valori predefiniti e fonti scelte per filtro.
- `lib/sources/`: scaricamento, lettori RSS/Atom/RDF, KEV, NVD e HIBP, che producono tutti lo stesso tipo di notizia: id, titolo, testo, link, data, gravità, CVE.
- Schermate elenco, modifica e "Prova fonte"; scelta delle fonti nel filtro e nel file esportato.
- Test dei lettori su risposte reali salvate, più risposte rotte, troppo grandi, lente o ostili: script nel testo, entità XML, file al posto del feed, reindirizzamenti vietati.

## 4. storico: Controllo, storico e gestione avvisi

Il pulsante "Controlla ora" confronta le fonti con i filtri e salva gli avvisi, distinguendo novità, modifiche e cose già viste.
Dalla sezione Avvisi si leggono, si gestiscono e si vede cosa è cambiato.

### Decisions
- App Flutter solo Android, in italiano e inglese, senza server; dati in SQLite.
- Librerie: solo versioni uscite da almeno 30 giorni, senza vulnerabilità note, seguite da Dependabot e bloccate in `pubspec.lock`. Qui: `url_launcher` 6.3.2.
- Un avviso per notizia, riconosciuta da fonte e id. Se corrisponde a più filtri resta un solo avviso, con i nomi di tutti.
- Articoli diversi sullo stesso attacco sono avvisi separati, come scelto.
- È una modifica se cambiano titolo, testo, gravità o sfruttamento attivo. Date, link e formattazione non contano. Per Google News conta solo il titolo, perché il resto varia di continuo.
- Una notizia che sparisce dalla fonte e poi ritorna uguale non è una novità.
- Stati: Nuovo, Visto, Risolto. Una modifica riporta l'avviso a Nuovo. Un avviso silenziato registra le modifiche ma non notifica più, finché non lo riattivi.
- Filtro nuovo o modificato, o fonte appena attivata: le notizie precedenti entrano già come Viste. Quelle più vecchie di 7 giorni restano nascoste finché non cambiano.
- Le notizie senza data valgono come precedenti solo al primo controllo riuscito.
- Eliminare un filtro non elimina i suoi avvisi. Gli avvisi non più presenti nelle fonti da 365 giorni vengono cancellati.
- I link si aprono solo se li tocchi, solo HTTPS e nel browser del telefono, dopo una conferma che mostra il sito di destinazione. Nessuna pagina web dentro l'app.
- Un solo controllo alla volta. Ogni fonte si salva per intero o per niente, così un'interruzione non perde avvisi.

### Changes
- `lib/data/`: migrazione con tabelle di avvisi, filtri collegati e cronologia delle modifiche.
- `lib/alerts/`: motore di controllo, che restituisce novità e modifiche ancora da notificare; pulizia dello storico.
- Schermata Avvisi con ricerca e selezione per stato, filtro e fonte; dettaglio con testo prima e dopo, link alla fonte e pulsanti Visto, Risolto, Silenzia.
- Test: secondo controllo identico senza novità, modifica, ritorno di una notizia, avviso silenziato, filtro nuovo, fonte in errore.

## 5. notifiche: Controllo automatico e notifiche

Un servizio Android controlla le fonti ogni N secondi, anche ad app chiusa, e notifica solo novità e modifiche.
Riparte da solo quando si riaccende il telefono.

### Decisions
- App Flutter solo Android, in italiano e inglese, senza server; dati in SQLite.
- Librerie: solo versioni uscite da almeno 30 giorni, senza vulnerabilità note, seguite da Dependabot e bloccate in `pubspec.lock`. Qui: `flutter_foreground_task` 11.0.3 e `flutter_local_notifications` 22.3.1.
- Servizio in primo piano di tipo `specialUse`, perché `dataSync` da Android 15 si ferma dopo 6 ore al giorno. Android richiede una notifica fissa, che mostra l'ultimo controllo.
- Intervallo generale di 300 secondi, minimo 60, con intervalli propri per fonte.
- Una notifica per ogni novità o modifica, con titolo, filtro e "Nuovo" o "Aggiornato". Toccandola si apre il dettaglio.
- Oltre 20 in un solo controllo arriva un riepilogo, perché Android limita le notifiche attive. Anche il primo controllo di un filtro nuovo produce un solo riepilogo.
- Un avviso è segnato come notificato solo dopo l'invio: se il servizio si interrompe, si riprova.
- Senza rete non ci sono errori: si riprova al controllo successivo e si recupera ciò che le fonti riportano ancora.
- Se una fonte fallisce per 24 ore con la rete attiva, arriva una notifica: il silenzio non deve sembrare "tutto a posto".
- L'app chiede il permesso per le notifiche e l'esclusione dal risparmio energetico, spiegando perché. Senza la seconda, i controlli possono ritardare.

### Changes
- `android/app/src/main/AndroidManifest.xml`: servizio, permessi e avvio all'accensione.
- `lib/background/`: servizio, calendario delle fonti e invio delle notifiche. A servizio attivo, "Controlla ora" passa da lì, per non avere due controlli insieme.
- Schermata Impostazioni: servizio acceso/spento, intervallo, permessi, stato dell'ultimo controllo.
- Test di calendario, riepilogo e nuovo invio dopo un'interruzione. Prova su telefono: app chiusa, schermo spento per un'ora, riavvio, assenza di rete.
