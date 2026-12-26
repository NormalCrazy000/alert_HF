# verifica-cve: Controllo automatico delle CVE

Ogni giorno, a ogni push e prima di ogni Release, la pipeline cerca vulnerabilità note in tutto ciò che finisce nell'APK.
Dependabot non controlla le librerie Android, che arrivano quasi tutte tramite quelle Dart, e nulla ferma una pubblicazione se esce una CVE.

## Decisions
- **Niente branch:** si lavora e si fa push direttamente su `main`. Vale al posto del branch `feature/…` previsto da forge.
- **Prima serve `plan/apk-firmato.md`**, che crea `.github/workflows/release.yml`.
- **Quando:** ogni mattina, a ogni push su `main`, a ogni pull request e a ogni tag di versione. Il controllo giornaliero serve perché una CVE può uscire anche se il codice non cambia.
- **Strumento:** `osv-scanner` di Google. Invia a OSV solo nomi e versioni delle librerie.
- **Che cosa controlla:** le librerie Dart da `pubspec.lock` e quelle Android (`releaseRuntimeClasspath`) dall'elenco che Gradle calcola al momento. Nessun nuovo file da tenere aggiornato: un elenco Gradle nel repository andrebbe rifatto a ogni aggiornamento di Dependabot.
- **Se trova una CVE** il controllo fallisce, qualunque sia la gravità: GitHub avvisa via email e la Release non parte.
- **Se non riesce a controllare** (OSV non risponde, elenco Android vuoto) fallisce comunque: mai un "tutto bene" senza verifica.
- **Eccezioni:** se la correzione non esiste ancora o la CVE non riguarda l'app, si esclude in `osv-scanner.toml` con motivo e scadenza, al massimo 30 giorni. Poi torna a bloccare.
- **Aggiornamenti:** li propone Dependabot, subito se sono di sicurezza. Nessuna unione automatica.
- Permessi di sola lettura e nessun secret. Action e `osv-scanner` a versione bloccata (le action sullo SHA del commit), usciti da almeno 30 giorni come le librerie.

## Changes
- `.github/workflows/security.yml` (nuovo): le due verifiche, su push, pull request e ogni giorno; lo richiama anche la release.
- `.github/workflows/release.yml`: la firma parte solo se il controllo delle CVE è passato.
- `osv-scanner.toml`: nasce solo alla prima eccezione.
- `README.md`, sezione "Dependencies": che cosa viene controllato, che cosa fare quando fallisce, come aggiungere un'eccezione.

## Cosa fa l'utente
- Verifica su GitHub che "Dependabot alerts" e "Dependabot security updates" siano attivi e che le email di Actions arrivino.

## Verifica
- Con le librerie attuali il controllo passa.
- Con una vecchia versione vulnerabile, prima Dart e poi Android, fallisce e indica CVE e libreria. È una prova da non committare.
- Con un'eccezione scaduta torna a fallire.
- Con un controllo fallito, un tag di versione non pubblica nessuna Release.

## Limiti
- Trova solo CVE già pubblicate, non errori nel codice dell'app.
- Flutter e Android hanno copertura parziale: Flutter va aggiornato a mano.
- Se il repository è pubblico, GitHub sospende i controlli giornalieri dopo 60 giorni senza attività: vanno riattivati a mano.
