# fonti-filtri-predefiniti: Fonti e filtri predefiniti

L'app avvisa da subito, senza configurarla, su aziende e servizi italiani e sulle vulnerabilità gravi del software.
Cinque punti: protezioni su link e testi, nuovi feed, lettore delle librerie da GitHub, filtri già attivi, ricerche complete su Google News.

## [x] 1. link-sicuri: Protezioni su link, testi e reindirizzamenti

Una fonte violata potrebbe pubblicare link o testi ingannevoli: l'app avvisa, pulisce o blocca.
I link sono bloccati finché non li accendi: su un telefono non aggiornato può bastare aprire una pagina violata.

### Decisions
- Impostazione generale "Non aprire mai link", accesa all'inizio, anche per chi ha già l'app. Se è accesa, nessun link si apre, neanche quelli delle fonti ufficiali.
- Ogni fonte ha in più il suo "Consenti l'apertura dei link", modificabile nella schermata della fonte. Un link si apre solo se l'impostazione generale è spenta e la fonte lo consente.
- Il permesso della fonte parte spento per `ransomware-live` e per tutti i feed aggiunti dall'utente, compresi quelli già presenti; acceso per le altre predefinite. "Ripristina predefinite" lo riporta al valore iniziale delle predefinite, senza toccare i feed dell'utente.
- Se i link sono bloccati, al posto del pulsante c'è una riga che dice da cosa (impostazione generale o fonte), con il nome del sito come testo non toccabile. Un avviso la cui fonte non esiste più ha i link bloccati.
- Quando si salva un feed nuovo, o se ne cambia l'indirizzo, l'app chiede conferma: la fonte non è verificata, le sue notizie possono essere false e i suoi link restano spenti finché non li si accende. Se si annulla, non salva nulla. Cambiando indirizzo, il permesso dei link torna spento.
- Le regole seguenti sui link valgono quando i link sono consentiti.
- Ogni fonte predefinita ha un elenco di siti previsti, nel codice e non nel database, legato alla sua chiave. Un sito vale con i suoi sottodomini: `oracle.com` comprende `www.oracle.com`, non `falsooracle.com`.
- Siti previsti: `csirt-italia` acn.gov.it; `cert-agid` cert-agid.gov.it; `ubuntu` ubuntu.com; `cisa-kev` cisa.gov, nvd.nist.gov; `nvd` nist.gov; `hibp` haveibeenpwned.com; `ransomware-live` ransomware.live; `bleeping-computer` bleepingcomputer.com; `hacker-news` feedburner.com, thehackernews.com; `google-news` news.google.com; `debian` debian.org; `microsoft` microsoft.com.
- Per i feed aggiunti dall'utente vale il sito del loro indirizzo, senza `www.`.
- Link verso un sito previsto: stessa conferma di oggi. Verso un altro sito: la conferma avvisa in evidenza che non è quello della fonte, ma si può aprire.
- Link di Google News: la conferma dice che si passa da Google e che la destinazione finale non è nota.
- Link diretti a file: non si aprono e l'app spiega perché. Conta la fine del percorso, senza maiuscole e dopo la decodifica: apk, apks, xapk, aab, exe, msi, bat, cmd, ps1, scr, js, vbs, jar, dmg, pkg, deb, rpm, iso, zip, rar, 7z, gz, tar. I PDF restano permessi: molti bollettini lo sono.
- Limite noto, da scrivere nel README: un sito può avviare un download anche da un indirizzo normale.
- Da titoli e testi si tolgono i caratteri di controllo e quelli che invertono la direzione (U+202A–202E, U+2066–2069, U+200E, U+200F) o sono invisibili (U+200B, U+2060, U+FEFF). Restano U+200D e U+200C: il primo compone le emoji, presenti in ogni titolo di Ransomware.live.
- La pulizia vale per tutti i tipi di fonte e viene dopo la decodifica delle entità HTML. Gli avvisi già salvati non devono risultare modificati solo per questo: il confronto ignora quei caratteri.
- Reindirizzamenti: una fonte predefinita segue solo quelli verso i suoi siti previsti, altrimenti dà errore. Per i feed dell'utente resta la regola attuale: HTTPS, al massimo 5, mai rete locale.

### Changes
- `lib/data/database.dart`: nuova migrazione in coda, con due colonne nelle fonti: permesso dei link e suo valore predefinito.
- `lib/settings/`: impostazione generale, nello store e nella schermata; se manca nel database, vale come accesa.
- `lib/sources/source.dart`, `source_store.dart`, `source_edit_screen.dart`: permesso dei link, ripristino, conferma per i feed non verificati.
- `lib/sources/`: elenco dei siti previsti, controllo nel `downloader.dart` a ogni passaggio, pulizia in `plain_text.dart` applicata da `parsers.dart`.
- `lib/alerts/alert_screen.dart`: conferma, avviso e blocco. `lib/alerts/checker.dart`: confronto senza i caratteri tolti.
- `lib/l10n/app_it.arb`, `app_en.arb`: nuovi testi, compreso l'errore del reindirizzamento.
- Test: link bloccati all'inizio, tutte le combinazioni di impostazione generale e permesso della fonte, migrazione con un feed dell'utente, ripristino, conferma accettata e annullata, cambio di indirizzo.
- Test: sottodomini e siti dal nome simile, file con maiuscole o codificati, reindirizzamento vietato, emoji intatte, avviso vecchio non segnato come modificato, ogni fonte predefinita con i suoi siti.
- `README.md` (in inglese): sezione sulla sicurezza.

## [x] 2. nuovi-feed: Nuovi feed predefiniti

Quindici feed in più tra le fonti predefinite, italiani e internazionali: notizie per i vendor, bollettini ufficiali per il software.
Usano il lettore RSS/Atom che c'è già.

### Decisions
- Attivi tranne `the-register` e `insicurezza-digitale`, che partono spenti. Provati il 27/12/2026 con il lettore dell'app, con l'intervallo generale salvo dove indicato:
  - `cybersecurity360`, Cybersecurity360: `https://www.cybersecurity360.it/feed/`
  - `insicurezza-digitale`, Insicurezza Digitale: `https://insicurezzadigitale.com/feed/`
  - `securityweek`, SecurityWeek: `https://www.securityweek.com/feed/`
  - `nodejs`, Node.js Security: `https://nodejs.org/en/feed/vulnerability.xml`, ogni ora
  - `spring`, Spring Security Advisories: `https://spring.io/security.atom`, ogni ora
  - `oracle`, Oracle Security Alerts (Java compreso): `https://www.oracle.com/ocom/groups/public/@otn/documents/webcontent/rss-otn-sec.xml`, ogni ora
  - `kubernetes`, Kubernetes CVE: `https://kubernetes.io/docs/reference/issues-security/official-cve-feed/feed.xml`, ogni ora
  - `krebs`, Krebs on Security: `https://krebsonsecurity.com/feed/`
  - `the-record`, The Record: `https://therecord.media/feed/`
  - `the-register`, The Register Security: `https://www.theregister.com/security/headlines.atom`
  - `databreaches`, DataBreaches.net: `https://databreaches.net/feed/`
  - `cert-eu`, CERT-EU: `https://cert.europa.eu/publications/security-advisories-rss`, ogni ora
  - `cyber-canada`, Canadian Centre for Cyber Security: `https://www.cyber.gc.ca/api/cccs/rss/v1/get?feed=alerts_advisories&lang=en`, ogni ora
  - `cisco`, Cisco Security Advisories: `https://sec.cloudapps.cisco.com/security/center/psirtrss20/CiscoSecurityAdvisory.xml`, ogni ora
  - `fortinet`, Fortinet PSIRT: `https://filestore.fortinet.com/fortiguard/rss/ir.xml`, ogni ora
- Ogni fonte ha il permesso "Consenti l'apertura dei link": acceso all'inizio per queste, spento per `insicurezza-digitale`. L'impostazione generale "Non aprire mai link" resta quella scelta dall'utente.
- Ogni fonte predefinita ha nel codice i siti previsti per link e reindirizzamenti: per queste è il dominio del loro indirizzo (`cisco.com`, `fortinet.com`, `cyber.gc.ca`…). Per `kubernetes` si aggiunge `github.com`, dove portano tutti i suoi link.
- Esclusi: Red Hot Cyber (risponde HTML invece del feed), avvisi CISA (3 MB e date non leggibili; restano KEV e NVD), notizie W3C (parlano di standard, non di sicurezza), Chrome Releases (reindirizza a HTTP), ZDI (link solo HTTP, che l'app non apre), CERT australiano (non risponde in tempo), CERT francese e tedesco (nella loro lingua; il tedesco ha 250 avvisi in un giorno), Dark Reading (date nel futuro), blog di produttori di antivirus.
- Le fonti già sul telefono non cambiano stato né intervallo.
- Se l'utente ha già aggiunto a mano uno di questi indirizzi, quella fonte diventa predefinita: conserva avvisi, stato, intervallo e permesso dei link.
- Come per ogni fonte appena accesa, le notizie già presenti entrano come Viste.

### Changes
- `lib/data/database.dart`: nuova migrazione in coda, senza toccare le precedenti. Prima converte le fonti con lo stesso indirizzo (chiave, nome, valori predefiniti e `source_key` degli avvisi), poi inserisce le mancanti con `since` = adesso.
- `lib/sources/`: siti previsti delle nuove fonti.
- `test/data/database_test.dart`: aggiornamento da un database esistente, anche con uno dei feed già aggiunto a mano. Aggiornare i test che contano le fonti.
- `test/sources/`: risposte reali ridotte di Node.js, Spring, Oracle, Kubernetes, CERT-EU, Canada, Cisco e Fortinet, lette dal lettore.
- `README.md` (in inglese): righe nuove nella tabella delle fonti e intervalli.

## [x] 3. librerie-github: Vulnerabilità delle librerie da GitHub

Nuovo tipo di fonte che legge il GitHub Advisory Database: librerie Java, Node, Python e PHP, con gravità e versioni colpite.
Copre casi come log4j o axios, che i feed delle piattaforme non riportano.

### Decisions
- Nuovo `SourceKind.githubAdvisories`, risposta JSON, senza chiave di accesso.
- Quattro fonti attive, una per ecosistema: `github-maven` (GitHub: Maven), `github-npm` (GitHub: npm), `github-pip` (GitHub: pip), `github-composer` (GitHub: Composer).
- Indirizzo: `https://api.github.com/advisories?ecosystem=<ecosistema>&type=reviewed&sort=published&direction=desc&per_page=100`.
- Una sola richiesta, senza altre pagine: le ultime 100 coprono almeno 18 giorni (misurato il 27/12/2026). Pesa circa 200 KB compressi.
- Intervallo di 3600 secondi, con l'ETag già gestito: GitHub concede 60 richieste l'ora per indirizzo IP. Oltre il limite, la fonte mostra l'errore HTTP come le altre.
- Ogni avviso: id `ghsa_id`, titolo `summary`, link `html_url`, data `github_reviewed_at`, CVE da `cve_id` se presente. Non `published_at`: GitHub può verificare un avviso settimane dopo averlo pubblicato, e l'app lo crederebbe già vecchio.
- Testo: per ogni pacchetto ecosistema, nome, versioni colpite e prima versione corretta (può mancare); poi la descrizione. Il nome dell'ecosistema deve sempre comparire: i filtri lo cercano.
- Titolo e testo hanno gli stessi limiti dei feed: 500 e 20.000 caratteri.
- Gravità: `critical`, `high`, `medium`, `low`; ogni altro valore vale come assente. La soglia sta nei filtri, non nell'indirizzo.
- Permesso "Consenti l'apertura dei link" acceso per queste fonti, come per le altre ufficiali; vale solo se l'impostazione generale "Non aprire mai link" è spenta.
- I siti previsti di queste fonti, per link e reindirizzamenti, sono `github.com` e `api.github.com`, nell'elenco che sta nel codice.
- Gli avvisi ritirati (`withdrawn_at` valorizzato) si scartano.
- La stessa CVE può arrivare anche da NVD: restano due avvisi separati, come già deciso per l'app.

### Changes
- `lib/sources/source.dart`, `parsers.dart`, `source_reader.dart`: nuovo tipo, lettore e scaricamento come per gli altri JSON a richiesta singola.
- `lib/data/database.dart`: nuova migrazione in coda con le quattro fonti, `since` = adesso, senza duplicare un indirizzo già presente.
- `test/sources/`: risposta reale ridotta; casi senza CVE, senza versione corretta, ritirato, gravità sconosciuta, risposta malformata.
- `README.md` (in inglese): tabella delle fonti, intervallo e limite di GitHub.

## [x] 4. filtri-predefiniti: Filtri predefiniti già attivi

All'apertura l'app aggiunge filtri pronti per settore e per software. Si possono modificare, spegnere ed eliminare.
Una voce di menu rimette quelli mancanti.

### Decisions
- Aggiunti una sola volta, attivi, anche a chi ha già l'app. Un filtro dell'utente con lo stesso nome resta com'è; uno eliminato non torna da solo.
- "Ripristina filtri predefiniti" aggiunge solo quelli che mancano e non tocca mai quelli presenti, neanche se modificati.
- Nomi e parole sono in italiano, in entrambe le lingue dell'app, perché sono dati modificabili.
- Gravità minima alta per tutti. Le notizie senza gravità passano comunque.
- **Vendor**: un filtro per settore, su tutte le fonti. Google News riceve questi nomi, come per ogni filtro.
  - Pagamenti: Nexi, PagoPA, Satispay, Worldline, SumUp, PayPal
  - Poste e corrieri: Poste Italiane, PostePay, Corriere SDA, SDA Express, BRT, Bartolini, GLS, InPost
  - Negozi: Unieuro, MediaWorld, Euronics, Trony, Esselunga, Conad, Coop, Carrefour, Lidl, Ikea, Decathlon, Zalando, Amazon Italia
  - Telefonia ed energia: Telecom Italia, Vodafone, Fastweb, WindTre, Wind Tre, Iliad, Ho Mobile, PosteMobile, Enel, Plenitude, A2A, Edison Energia, Acea, Gruppo Hera. Escluse: Agent2Agent, Agent-to-Agent (protocollo IA chiamato A2A)
  - Banche: Intesa Sanpaolo, UniCredit, Banco BPM, BPER, Monte dei Paschi, Mediolanum, Fineco, ING Italia, Revolut, N26
  - Pubblico e trasporti: INPS, Agenzia delle Entrate, Sogei, Trenitalia, Italo Treno, ATM Milano, Autostrade per l'Italia, ITA Airways
  - Web e identità digitale: W3C, SPID, CieID, Aruba PEC, Aruba.it, InfoCert
- Nomi ambigui resi precisi: "ATM" è anche il bancomat, "Aruba" anche una marca di apparati di rete.
- **Software**: solo su `cisa-kev`, `nvd`, `csirt-italia`, `cert-eu` e `cyber-canada`, per evitare gli articoli generici e non inviare nulla a Google.
  - Java: Java SE, OpenJDK, JDK, Tomcat, Spring Boot, Spring Framework, Spring Security, Log4j, Struts, WebLogic, Jetty, WildFly, Quarkus, Netty
  - Node.js: Node.js, Nodejs, npm, Express.js, Next.js, React, Angular, Vue.js, Electron, Deno, Bun
  - Server e database: nginx, Apache HTTP Server, OpenSSL, OpenSSH, PostgreSQL, MySQL, MariaDB, Redis, MongoDB, Elasticsearch
  - Container e cloud: Docker, Kubernetes, containerd, runc, Helm, Terraform, GitLab, Jenkins
  - Python e PHP: Python, Django, Flask, PHP-FPM, PHP Group, Laravel, Symfony
  - Sistemi e dispositivi: Windows, Android, iOS, Chrome, Firefox, Fortinet, FortiOS, Cisco, VMware, Ivanti
  - Linux e WordPress: Linux kernel, WordPress. Questo filtro non legge `nvd`, ma solo le altre quattro fonti: in una settimana NVD ne porta circa 700, quasi tutte senza gravità o su singoli plugin.
- "Java" e "PHP" da soli no: su NVD scattano sui nomi di file, come `login.php` (34 CVE in una settimana per "php").
- **Librerie**: quattro filtri, ognuno solo sulla sua fonte GitHub: Librerie Java (parola `maven`, fonte `github-maven`), Librerie Node.js (`npm`, `github-npm`), Librerie Python (`pip`, `github-pip`), Librerie PHP (`composer`, `github-composer`).
- **Bollettini ufficiali**: solo su `nodejs`, `spring`, `oracle`, `kubernetes`, `cisco`, `fortinet`. Parole: CVE, attacker, Security Release, Security Releases, Security Advisory, Security Incident, vulnerability, vulnerabilities, bypass, OpenSSL, Critical Patch Update, Critical Security Patch Update, Security Alert. Escluse: "- MEDIUM -" e "- LOW -", con cui Spring scrive la gravità nel titolo, e "Security Impact Rating: Medium" e "Security Impact Rating: Informational" di Cisco. Fortinet non indica la gravità in modo leggibile: passano anche i bollettini meno gravi.
- Volume atteso, misurato a fine dicembre 2026: circa 45 avvisi a settimana dalle librerie e circa 200 da NVD, comprese le CVE ancora senza gravità, più i bollettini e le notizie delle altre fonti. Il primo controllo dà un solo riepilogo, come per ogni filtro nuovo.

### Changes
- `lib/filters/default_filters.dart`: elenco dei filtri.
- `lib/filters/filter_store.dart`: aggiunta dei mancanti per nome, in un'unica transazione, tutti o nessuno.
- `lib/settings/settings_store.dart`: segno che i filtri sono già stati aggiunti, scritto nella stessa transazione.
- `lib/main.dart`: aggiunta prima di mostrare l'app e di avviare il servizio.
- `lib/filters/filter_list_screen.dart`, `lib/l10n/app_it.arb`, `app_en.arb`: voce di menu e messaggio con quanti filtri sono stati aggiunti.
- Test: primo avvio, secondo avvio, filtro eliminato che non torna, stesso nome già presente, ripristino, fonti di ogni filtro esistenti nel database, esportazione e importazione.
- Test sulle parole: "Attacco ad A2A" trovato, "A2A (Agent2Agent)" no, `login.php` no, Spring e Cisco di gravità media no e alta sì, notizie reali di Node.js, Oracle, Kubernetes e Fortinet trovate.
- `README.md` (in inglese): filtri predefiniti, ripristino, nomi inviati a Google News e come evitarlo; togliere l'invito a creare un filtro per iniziare.

## [x] 5. ricerche-google: Ricerche complete su Google News

Oggi un nome molto citato può nascondere gli altri dello stesso filtro, e i filtri con molte parole ricevono articoli vecchi di mesi.
Google News è la fonte principale per i vendor: ogni nome deve avere spazio, senza fare troppe richieste.

### Decisions
- Misurato il 27/12/2026. Google dà al massimo 100 risultati per ricerca: per "Pagamenti" 99 su 100 erano su Nexi. Inoltre conta anche gli `OR` tra le 32 parole che accetta: nei filtri lunghi `when:7d`, scritto in fondo, veniva ignorato, e per "Banche" tutti i 100 risultati erano vecchi.
- `when:7d` va all'inizio della ricerca, così non viene mai tagliato.
- Il limite di 32 comprende gli `OR`, i termini fissi e `when:7d`. Con i termini attuali, che restano uguali, alle parole del filtro restano 21 posti, `OR` compresi. Una parola chiave più lunga sta in una ricerca da sola, come oggi.
- Una ricerca con almeno 90 risultati è piena: Google a volte ne dà 99 invece di 100. Se ha più parole chiave si divide in due metà e si ripete, finché le ricerche non sono più piene o hanno una sola parola chiave.
- Se è piena anche con una sola parola chiave, si aggiunge una ricerca uguale con `when:1d`, per non perdere le notizie più recenti.
- I risultati di tutte le ricerche si uniscono, compresi quelli delle ricerche piene; ogni notizia compare una volta sola, come oggi.
- Google rifiuta chi fa troppe richieste (errore 429, visto dopo circa 60 in pochi minuti). Quindi: ricerche una alla volta, 2 secondi tra una e la successiva, e al massimo 40 per lettura contando anche quelle iniziali. Le iniziali si fanno sempre tutte, anche se sono più di 40; raggiunto il limite non si divide più.
- Prima si fanno tutte le ricerche iniziali, poi le divisioni. Se fallisce una iniziale, la fonte è in errore come oggi. Se fallisce una divisione, per qualsiasi motivo, ci si ferma e si tiene ciò che si è già trovato: la lettura vale come riuscita.
- L'intervallo di Google News resta di 900 secondi. Nella simulazione i sette filtri vendor hanno richiesto 16 ricerche, 11 iniziali e 5 aggiuntive, senza alcun articolo oltre i 7 giorni.
- Google mette nei titoli altri caratteri invisibili, da U+2061 a U+2064: si tolgono come quelli già previsti nella pulizia di titoli e testi, e il confronto con gli avvisi salvati li ignora.
- Restano fuori: cambiare i termini fissi ("attacco" trova anche notizie di sport) e i nomi rumorosi come A2A, che si possono modificare nei filtri.

### Changes
- `lib/sources/source_reader.dart`: ordine della ricerca, conteggio delle parole, divisione, pausa e limite. La pausa si può azzerare nei test, come quella di NVD.
- `lib/sources/plain_text.dart`: i quattro caratteri in più.
- `test/sources/source_reader_test.dart`: `when:7d` all'inizio; mai più di 32 parole contando gli `OR`; ricerca piena divisa fino alla singola parola; aggiunta di `when:1d`; nessuna divisione sotto i 90 risultati; notizie ripetute una volta sola; limite di 40; pausa tra le ricerche; errore su una ricerca iniziale e su una divisione. Aggiornare i test che controllano il testo della ricerca.
- `test/sources/plain_text_test.dart`: caratteri nuovi, con le emoji intatte.
- `README.md` (in inglese): come si divide la ricerca e il limite che resta, cioè che un nome con più di 100 articoli in un giorno può comunque perderne qualcuno.
- Prova finale fuori dai test: una sola lettura vera con i filtri predefiniti, per non farsi bloccare da Google.
