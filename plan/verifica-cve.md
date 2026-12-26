# verifica-cve: Controllo automatico delle CVE

Ogni giorno, a ogni push e prima di ogni Release, la pipeline cerca con due strumenti, `osv-scanner` e Trivy, le vulnerabilità note in tutto ciò che finisce nell'APK.
Dependabot non controlla le librerie Android, che arrivano quasi tutte tramite quelle Dart, e nulla ferma una pubblicazione se esce una CVE.

## Decisions
- **Niente branch:** si lavora e si fa push direttamente su `main`. Vale al posto del branch `feature/…` previsto da forge.
- `.github/workflows/release.yml`, creato con `plan/apk-firmato.md`, esiste già.
- **Solo su GitHub:** niente script, hook o strumenti da installare sul computer.
- **Quando:** ogni mattina, a ogni push su `main`, a ogni pull request e a ogni tag di versione. Se un push contiene più commit, GitHub controlla l'ultimo, che comprende gli altri. Il controllo giornaliero serve perché una CVE può uscire anche se il codice non cambia.
- **Strumenti:** `osv-scanner` di Google e Trivy di Aqua Security, sugli stessi elenchi. Le fonti si sovrappongono in buona parte: Trivy serve come secondo controllo indipendente. Girano sempre entrambi, anche se il primo trova qualcosa, e basta che uno fallisca per bloccare.
- **Dependabot resta attivo**, come terza scansione: avvisa delle CVE nelle librerie Dart e propone gli aggiornamenti. Lavora per conto suo, fuori dalla pipeline: a fermare la Release sono solo `osv-scanner` e Trivy. `.github/dependabot.yml` non cambia.
- **Dati inviati:** `osv-scanner` manda a OSV solo nomi e versioni delle librerie; Trivy scarica il suo database e confronta sulla macchina di GitHub.
- **Installazione:** i programmi ufficiali a versione bloccata, con lo SHA-256 scritto nel workflow e verificato prima di eseguirli. Niente `trivy-action` né script di installazione: a marzo 2026 la distribuzione di Trivy è stata compromessa (GHSA-69fq-xp46-6x23). Al 26 dicembre 2026 le versioni giuste sono `osv-scanner` 2.7.1 e Trivy 0.76.2.
- **Che cosa controlla:** le librerie Dart da `pubspec.lock` e quelle Android (`releaseRuntimeClasspath` e `coreLibraryDesugaring`) dall'elenco che Gradle calcola al momento, scritto come `gradle.lockfile` temporaneo perché lo leggono entrambi. Nessun nuovo file da tenere aggiornato: un elenco Gradle nel repository andrebbe rifatto a ogni aggiornamento di Dependabot.
- **Se uno dei due trova una CVE** il controllo fallisce, qualunque sia la gravità e anche se non c'è ancora una correzione: GitHub avvisa via email e la Release non parte.
- **Se non riesce a controllare** (OSV non risponde, il database di Trivy non si scarica, un elenco è vuoto) fallisce comunque: mai un "tutto bene" senza verifica. Trivy da solo passa se non trova librerie, quindi gli elenchi vuoti si controllano prima.
- **Eccezioni:** se la correzione non esiste ancora o la CVE non riguarda l'app, si esclude con motivo e scadenza, al massimo 30 giorni, in `osv-scanner.toml` (`effectiveUntil`) e in `.trivyignore.yaml` (`expired_at`): in entrambi, se la segnalano entrambi. Poi torna a bloccare.
- **Aggiornamenti:** quelli delle librerie li propone Dependabot, subito se sono di sicurezza. Nessuna unione automatica. I due strumenti si aggiornano a mano, versione e SHA-256 insieme: Dependabot non li vede.
- Permessi di sola lettura e nessun secret. Action bloccate sullo SHA del commit; action e strumenti usciti da almeno 30 giorni, come le librerie.

## Changes
- `.github/workflows/security.yml` (nuovo): calcola l'elenco Android, installa i due strumenti e controlla entrambi gli elenchi, su push, pull request e ogni giorno; lo richiama anche la release.
- `.github/workflows/release.yml`: la firma parte solo se il controllo delle CVE è passato.
- `osv-scanner.toml` e `.trivyignore.yaml`: nascono solo alla prima eccezione.
- `README.md`, sezione "Dependencies": che cosa viene controllato, che cosa fare quando fallisce, come aggiungere un'eccezione, come aggiornare i due strumenti.

## Cosa fa l'utente
- Verifica su GitHub che "Dependabot alerts" e "Dependabot security updates" siano attivi e che le email di Actions arrivino.

## Verifica
- Con le librerie attuali il controllo passa, e il log mostra che entrambi gli strumenti hanno letto librerie Dart e Android.
- Con una vecchia versione vulnerabile, prima Dart e poi Android, fallisce e indica CVE e libreria. Si guarda che cosa trova ciascuno strumento. È una prova da non lasciare su `main`: si fa in una pull request da chiudere.
- Con un'eccezione scaduta torna a fallire, in entrambi gli strumenti.
- Con uno SHA-256 sbagliato lo strumento non viene eseguito.
- Con un controllo fallito, un tag di versione non pubblica nessuna Release.

## Limiti
- Trova solo CVE già pubblicate, non errori nel codice dell'app.
- Flutter e Android hanno copertura parziale: Flutter va aggiornato a mano.
- Se il repository è pubblico, GitHub sospende i controlli giornalieri dopo 60 giorni senza attività: vanno riattivati a mano.
