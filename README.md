# Alert HF

App Android che controlla fonti pubbliche di sicurezza e avvisa quando una notizia riguarda un nome che segui (Nexi, Unieuro, Ubuntu…).
Non c'è nessun server: i dati restano sul telefono, esclusi anche dal backup automatico di Android.

Per ora ci sono le sezioni **Filtri** e **Fonti**. L'app non controlla ancora le fonti da sola: storico e notifiche sono descritti in [plan/alert-hf.md](plan/alert-hf.md).

## Filtri

Un filtro dice di che cosa vuoi essere avvisato:

- **Nome**: unico, senza distinguere maiuscole e accenti.
- **Parole da cercare**: una per riga, ne basta una. Contano solo se intere, ignorando maiuscole, accenti (delle lingue europee) e tipo di apostrofo: "nexi" trova "NEXI" ma non "connexion". Una riga può contenere più parole, come "data breach".
- **Parole da escludere**: una per riga. Se nella notizia ce n'è una, la notizia è ignorata.
- **Gravità minima**: facoltativa. Le notizie di cui la fonte non indica la gravità passano comunque.
- **Fonti**: tutte quelle attive, oppure solo quelle scelte.

### Esportare e importare

Dal menu in alto a destra. Prima di importare, l'app chiede se unire (a parità di nome vale il filtro del file) o sostituire tutto.
Il file viene controllato per intero: se ha un errore o supera 1 MB (1.048.576 byte), l'app spiega perché e non cambia nulla.

Salva ogni esportazione come file nuovo: il nome proposto contiene data e ora. Se ne sovrascrivi uno più lungo, in fondo può restare un pezzo del vecchio contenuto e il file non si importa più. È un difetto di `android_file_picker`, corretto nella versione 2.4.1.

```json
{
  "version": 2,
  "filters": [
    {
      "name": "Pagamenti",
      "active": true,
      "keywords": ["nexi", "data breach"],
      "excluded": ["calcio"],
      "minSeverity": "high",
      "sources": ["cert-agid", "https://example.org/feed"]
    }
  ]
}
```

`minSeverity` vale `low`, `medium`, `high`, `critical` oppure `null`. I campi sconosciuti vengono rifiutati.
`sources` vale `null` per tutte le fonti, oppure elenca quelle scelte: le predefinite con il codice della tabella qui sotto, le altre con l'indirizzo. Quelle che non ci sono sul telefono vengono ignorate e segnalate.
I file con `"version": 1`, senza `sources`, si importano ancora.

## Fonti

| Fonte | Codice | Contenuto |
|---|---|---|
| CSIRT Italia | `csirt-italia` | avvisi di sicurezza |
| CERT-AGID | `cert-agid` | campagne malevole in Italia |
| Ubuntu Security Notices | `ubuntu` | aggiornamenti di sicurezza di Ubuntu |
| CISA KEV | `cisa-kev` | vulnerabilità già sfruttate |
| NVD | `nvd` | tutte le CVE |
| Have I Been Pwned | `hibp` | furti di dati |
| Ransomware.live | `ransomware-live` | aziende colpite |
| BleepingComputer | `bleeping-computer` | notizie |
| The Hacker News | `hacker-news` | notizie |
| Google News Italia | `google-news` | articoli degli ultimi 7 giorni, cercati con le parole di ogni filtro attivo |
| Debian (spenta) | `debian` | aggiornamenti di sicurezza di Debian |
| Microsoft MSRC (spenta) | `microsoft` | vulnerabilità dei prodotti Microsoft, 3,5 MB per lettura |

- Puoi aggiungere feed RSS, Atom o RDF. Le predefinite si spengono ma non si eliminano; **Ripristina predefinite**, nel menu, le riporta allo stato e all'intervallo iniziali.
- L'intervallo tra i controlli è di 300 secondi, salvo che la fonte ne abbia uno suo: 900 per Google News, 6 ore per Have I Been Pwned. Il minimo è 60.
- **Prova fonte** la legge subito e mostra cosa restituisce. Per NVD bastano le ultime 24 ore.
- **Google News riceve le parole da cercare** dei filtri attivi che la usano. Se non vuoi, spegnila o toglila dal filtro.

### Sicurezza

- Solo HTTPS, anche nei reindirizzamenti (al massimo 5), e mai verso la rete locale.
- Al massimo 10 MB per risposta, 30 secondi per scaricarla e 30 per leggerla.
- Dei feed si tengono i primi 500 caratteri del titolo e 20.000 del testo: le parole oltre quel punto non vengono trovate.
- Si accetta solo testo RSS, Atom, RDF o JSON. L'HTML nelle notizie diventa testo semplice; immagini, allegati e pagine degli articoli non vengono mai scaricati.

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
