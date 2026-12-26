# apk-firmato: APK firmato dalla pipeline

GitHub Actions controlla ogni push su `main` e, a ogni tag di versione, crea l'APK firmato e lo pubblica in una Release.
Così ogni versione nasce sempre allo stesso modo, e aggiorna quella sul telefono senza perdere i dati.

## Decisions
- **Niente branch:** si lavora e si fa push direttamente su `main`. Vale al posto del branch `feature/…` previsto da forge.
- Si produce un APK, non un JAR: Android non installa i JAR. Uno solo per tutti i telefoni, `alert-hf-<versione>.apk`.
- Ogni push su `main` e ogni pull request: solo analisi e test, senza accesso alla chiave.
- Tag `v<versione>` (es. `v1.1.0`): stessi controlli, poi APK firmato e Release. Se un passo fallisce, non si pubblica nulla.
- La versione sta in `pubspec.yaml` (es. `1.1.0+2`). La pipeline si ferma se il tag non coincide, se il numero dopo il `+` non supera quello del tag precedente o se il commit non è su `main`. Il primo tag non ha un precedente.
- La chiave la crea l'utente, una volta sola, sul suo computer, e ne tiene una copia con le password fuori da GitHub: persa quella, l'app va disinstallata.
- Quattro secret del repository: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`, `KEY_PASSWORD`. Solo il passo di firma li legge, e i file scritti da lì si cancellano alla fine.
- Senza chiave Gradle firmerebbe con quella di debug senza dirlo: la pipeline si ferma se manca un secret o se `apksigner` trova il certificato di debug.
- Permessi minimi: sola lettura ovunque, scrittura solo per il job che pubblica la Release.
- Action bloccate sullo SHA del commit e uscite da almeno 30 giorni, come le librerie. Flutter 3.50.1, letto da `pubspec.yaml`, e Java 17.

## Changes
- `.github/workflows/check.yml` (nuovo): `flutter pub get --enforce-lockfile`, formato, `flutter analyze`, `flutter test`. Si avvia su push e pull request, e lo richiama anche la release.
- `.github/workflows/release.yml` (nuovo): sui tag `v*` esegue controlli, verifica della versione, firma, verifica del certificato e Release con l'APK e il suo SHA-256.
- `.github/dependabot.yml`: aggiunge `github-actions`, ogni settimana e con la stessa attesa di 30 giorni.
- `README.md`: sezione "Releasing" con creazione della chiave, secret, versione e tag; "Installing" indica anche la Release. `android/app/build.gradle.kts` non cambia: legge già `key.properties`.

## Cosa fa l'utente
1. Crea la chiave con il comando `keytool` già nel README, la salva al sicuro e carica i quattro secret da GitHub.
2. Per ogni versione: aumenta `version`, fa push su `main`, poi crea e invia il tag.
3. Se sul telefono c'è un APK firmato con la chiave di debug, lo disinstalla una volta: perde avvisi e impostazioni, ma può prima esportare i filtri.

## Verifica
- Push su `main`: i controlli passano e non nasce nessuna Release.
- Tag sbagliato, numero non aumentato o secret mancante: errore chiaro, niente Release.
- Tag giusto: l'APK della Release si installa, e quello della versione dopo lo aggiorna senza perdere i dati.
