# Alert HF

App Android che controlla fonti pubbliche di sicurezza e avvisa quando una notizia riguarda un nome che segui (Nexi, Unieuro, Ubuntu…).
Non c'è nessun server: i dati restano sul telefono, esclusi anche dal backup automatico di Android.

Per ora c'è la sezione **Filtri**. Fonti, storico e notifiche sono descritti in [plan/alert-hf.md](plan/alert-hf.md).

## Filtri

Un filtro dice di che cosa vuoi essere avvisato:

- **Nome**: unico, senza distinguere maiuscole e accenti.
- **Parole da cercare**: una per riga, ne basta una. Contano solo se intere, ignorando maiuscole, accenti (delle lingue europee) e tipo di apostrofo: "nexi" trova "NEXI" ma non "connexion". Una riga può contenere più parole, come "data breach".
- **Parole da escludere**: una per riga. Se nella notizia ce n'è una, la notizia è ignorata.
- **Gravità minima**: facoltativa. Le notizie di cui la fonte non indica la gravità passano comunque.

### Esportare e importare

Dal menu in alto a destra. Prima di importare, l'app chiede se unire (a parità di nome vale il filtro del file) o sostituire tutto.
Il file viene controllato per intero: se ha un errore o supera 1 MB (1.048.576 byte), l'app spiega perché e non cambia nulla.

Salva ogni esportazione come file nuovo: il nome proposto contiene data e ora. Se ne sovrascrivi uno più lungo, in fondo può restare un pezzo del vecchio contenuto e il file non si importa più. È un difetto di `android_file_picker`, corretto nella versione 2.4.1.

```json
{
  "version": 1,
  "filters": [
    {
      "name": "Pagamenti",
      "active": true,
      "keywords": ["nexi", "data breach"],
      "excluded": ["calcio"],
      "minSeverity": "high"
    }
  ]
}
```

`minSeverity` vale `low`, `medium`, `high`, `critical` oppure `null`. I campi sconosciuti vengono rifiutati.

## Compilare l'APK

Servono Flutter 3.50.1 e l'Android SDK.

```sh
flutter pub get --enforce-lockfile
flutter build apk --release
```

L'APK è in `build/app/outputs/flutter-apk/app-release.apk`.

### Chiave di firma

Senza una chiave propria, l'APK è firmato con quella di debug di questo computer: va bene solo per una prova.
Android accetta un aggiornamento solo se è firmato con la stessa chiave; altrimenti bisogna disinstallare l'app, perdendo i dati. Conviene quindi creare la chiave prima di usare l'app davvero, e conservarne una copia:

```sh
keytool -genkeypair -v -keystore android/alert-hf.jks -alias alert-hf -keyalg RSA -keysize 4096 -validity 10000
```

Poi crea `android/key.properties` (Git ignora sia questo file sia la chiave):

```properties
storeFile=alert-hf.jks
storePassword=…
keyAlias=alert-hf
keyPassword=…
```

## Installare

Serve Android 8 o successivo.

- **Dal computer**, con il debug USB attivo sul telefono: `adb install -r build/app/outputs/flutter-apk/app-release.apk`
- **Dal telefono**: copia l'APK, aprilo e consenti l'installazione da questa origine.

## Sviluppo

```sh
flutter analyze
flutter test
```

I test usano SQLite sul computer: la prima volta il pacchetto `sqlite3` ne scarica una copia da GitHub. Nell'APK non entra: l'app usa l'SQLite di Android.

### Dipendenze

Si usano solo versioni uscite da almeno 30 giorni e senza vulnerabilità note, comprese quelle indirette.
Se ne occupa Dependabot, configurato in [.github/dependabot.yml](.github/dependabot.yml): ogni settimana propone gli aggiornamenti con una pull request, dopo 30 giorni dall'uscita. Quelli di sicurezza arrivano subito.

Nelle impostazioni del repository su GitHub devono essere attivi "Dependabot alerts" e "Dependabot security updates".
Prima di accettare una pull request, esegui `flutter test` sul suo branch. Se aggiorni una libreria a mano, controlla tu la data di uscita su [pub.dev](https://pub.dev): Dependabot non blocca le versioni troppo recenti.

Sono ammesse solo due eccezioni ai 30 giorni, da annotare qui: versioni imposte da Flutter e correzioni di sicurezza. Al momento non ce ne sono.
