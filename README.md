# Alert HF

An Android app that checks public security sources and alerts you when a piece of news is about a name you follow (Nexi, Unieuro, Ubuntu…).
There is no server: the data stays on the phone, and is left out of Android's automatic backup too.

How it was planned is in [plan/alert-hf.md](plan/alert-hf.md) (in Italian).

To start, turn on **Automatic check** in the settings: many companies and software are already followed by the [default filters](#default-filters). Add filters for the other names you care about.

## Language

The app is in Italian if the phone is in Italian, and in English otherwise. From Android 13 you can also choose the language of this app alone, in the phone settings.
What you write, the names of the sources and the news stay in their own language.

## Alerts

**Check now** reads the active sources and keeps, as alerts, the news that at least one active filter looks for. News found by several filters is one alert, with the names of them all; articles of different sources about the same attack stay separate.

- An alert is **New**, **Seen** or **Resolved**. You choose the last two when you open it.
- If its title, text, severity or "already exploited" changes, it goes back to **New**, and shows how it was before and after. Dates, links, spaces and [characters that can deceive](#security) don't count. For Google News only the title does, as the rest changes all the time.
- A **muted** alert still records its changes, but doesn't notify them.
- For a filter that is new, or now looks for something else, and for a source just switched on, the news already there enters as **Seen**. News over 7 days old stays hidden until it changes. NVD also tells of old CVEs that have just changed: those never seen before come in as **New** only if they are critical or already exploited, otherwise they stay hidden.
- Links are blocked until you turn them on: see [Links](#links). They open in the browser of the phone, only if they are HTTPS and after you confirm the site.
- Deleting a filter leaves its alerts. An alert is deleted when its news has been gone from the source for 365 days.

### Automatic check

When it is on, a service checks the sources even with the app closed, and starts again by itself when the phone restarts or the app is updated. Android demands a fixed notification, which shows the last check.

- Each new or changed alert has its own notification: tap it to open the alert. If a check has more than 20, or Android has no room for them, there is a single summary. With about 45 notifications still on the screen, each new summary takes the place of the last: the alerts are all in the list anyway. The first check of a filter has a single summary too.
- Without network nothing is lost, as long as the source still has the news when the network is back.
- If a source fails for 24 hours while there is network, a notification says so.
- The app asks to send notifications and to be left out of the battery saving. Without the second, Android can delay the checks, even by hours.
- To be on time, the service keeps the processor awake: it uses more battery. A longer interval helps only in part.
- Some brands stop the apps in the background anyway: see [dontkillmyapp.com](https://dontkillmyapp.com). If it happens, the service starts again when you open the app.

## Filters

A filter says what you want to be alerted about:

- **Name**: unique, regardless of case and accents.
- **Words to look for**: one per line, any of them is enough. Only whole words count, ignoring case, accents (of European languages) and the kind of apostrophe: "nexi" finds "NEXI" but not "connexion". A line can have several words, such as "data breach".
- **Words to exclude**: one per line. News with any of them is ignored.
- **Minimum severity**: optional. News whose source gives no severity gets through anyway.
- **Sources**: all the active ones, or only those you choose.

### Default filters

The first time it opens, the app adds these filters, all on, even if you had the app before they existed. If you already have a filter with the same name, yours stays as it is. You can change them, switch them off and delete them: they don't come back by themselves.

| Filters | What they look for | Sources |
|---|---|---|
| Pagamenti, Poste e corrieri, Negozi, Telefonia ed energia, Banche, Pubblico e trasporti, Web e identità digitale | companies and services used in Italy, by sector | all the active ones |
| Java, Node.js, Server e database, Container e cloud, Python e PHP, Sistemi e dispositivi | software | CISA KEV, NVD, CSIRT Italia, CERT-EU and the Canadian Centre for Cyber Security |
| Linux e WordPress | the Linux kernel and WordPress | the same, but not NVD, which has hundreds of them a week |
| Librerie Java, Librerie Node.js, Librerie Python, Librerie PHP | every library of the ecosystem | the GitHub source of that ecosystem |
| Bollettini ufficiali | the bulletins of the makers | Node.js, Spring, Oracle, Kubernetes, Cisco and Fortinet |

- Their names and words are in Italian in both languages of the app, as you can change them. They are all in [lib/filters/default_filters.dart](lib/filters/default_filters.dart).
- The minimum severity is high for all of them. News without a severity gets through anyway. The bulletins of Spring and Cisco of a lower severity are left out by the words to exclude; those of Fortinet don't give it in a way the app can read, so the less serious ones get through too.
- **Restore default filters**, in the menu at the top right, adds those that are missing. It never touches the ones you have, even if you changed them.
- The words of the first row are sent to Google News. If you don't want that, switch the Google News source off, or remove it from those filters. The other default filters don't use it.

### Export and import

From the menu at the top right. Before importing, the app asks whether to merge (if two filters have the same name, the one in the file wins) or replace all.
The whole file is checked: if it has an error or is over 1 MB (1,048,576 bytes), the app explains why and changes nothing.

Save each export as a new file: the proposed name has the date and time. If you overwrite a longer file, a piece of the old content can be left at the end, and the file can't be imported any more. It is a bug of `android_file_picker`, fixed in version 2.4.1.

```json
{
  "version": 2,
  "filters": [
    {
      "name": "Payments",
      "active": true,
      "keywords": ["nexi", "data breach"],
      "excluded": ["football"],
      "minSeverity": "high",
      "sources": ["cert-agid", "https://example.org/feed"]
    }
  ]
}
```

The format is the same in both languages: a file exported in one can be imported in the other.
`minSeverity` is `low`, `medium`, `high`, `critical` or `null`. Unknown fields are refused.
`sources` is `null` for all the sources, or lists the chosen ones: the default ones by the code in the table below, the others by address. The address of a default source works too, as in files exported before it became one. Those that are not on the phone are ignored and reported.
Files with `"version": 1`, without `sources`, can still be imported.

## Sources

| Source | Code | Content |
|---|---|---|
| CSIRT Italia | `csirt-italia` | security advisories |
| CERT-AGID | `cert-agid` | malicious campaigns in Italy |
| Ubuntu Security Notices | `ubuntu` | Ubuntu security updates |
| CISA KEV | `cisa-kev` | vulnerabilities already exploited |
| NVD | `nvd` | every CVE |
| Have I Been Pwned | `hibp` | data breaches |
| Ransomware.live | `ransomware-live` | companies hit |
| BleepingComputer | `bleeping-computer` | news |
| The Hacker News | `hacker-news` | news |
| Google News Italia | `google-news` | Italian articles of the last 7 days, searched with the words of each active filter |
| Debian (off) | `debian` | Debian security updates |
| Microsoft MSRC (off) | `microsoft` | vulnerabilities of Microsoft products, 3.5 MB per reading |
| Cybersecurity360 | `cybersecurity360` | Italian news |
| Insicurezza Digitale (off) | `insicurezza-digitale` | Italian news |
| SecurityWeek | `securityweek` | news |
| Node.js Security | `nodejs` | Node.js security releases |
| Spring Security Advisories | `spring` | vulnerabilities of the Spring projects |
| Oracle Security Alerts | `oracle` | security updates of Oracle products, Java included |
| Kubernetes CVE | `kubernetes` | vulnerabilities of Kubernetes |
| Krebs on Security | `krebs` | news and investigations |
| The Record | `the-record` | news |
| The Register Security (off) | `the-register` | news |
| DataBreaches.net | `databreaches` | news about data breaches |
| CERT-EU | `cert-eu` | advisories for the institutions of the European Union |
| Canadian Centre for Cyber Security | `cyber-canada` | alerts and advisories on many products |
| Cisco Security Advisories | `cisco` | vulnerabilities of Cisco products |
| Fortinet PSIRT | `fortinet` | vulnerabilities of Fortinet products |
| GitHub: Maven | `github-maven` | vulnerabilities of Java libraries |
| GitHub: npm | `github-npm` | vulnerabilities of Node.js libraries |
| GitHub: pip | `github-pip` | vulnerabilities of Python libraries |
| GitHub: Composer | `github-composer` | vulnerabilities of PHP libraries |

- You can add RSS, Atom or RDF feeds. The default sources can be switched off but not deleted; **Restore defaults**, in the menu, puts them back to their initial state, interval and permission to open links.
- If an update brings a default source that you had already added by hand, with the same address, yours becomes the default one: it keeps its alerts, state, interval and permission to open links.
- The interval between checks is 300 seconds, which you can change in the settings, unless the source has its own: 900 for Google News, 6 hours for Have I Been Pwned, and one hour for Node.js, Spring, Oracle, Kubernetes, CERT-EU, the Canadian Centre for Cyber Security, Cisco, Fortinet and the GitHub sources. The minimum is 60.
- **Try source** reads it at once and shows what it returns. For NVD, about the last day is enough.
- The GitHub sources read the last 100 reviewed advisories of the [GitHub Advisory Database](https://github.com/advisories), one source per ecosystem, without an account. The text lists the ecosystem, name, vulnerable versions and first fixed version of each package. Withdrawn advisories are left out. The date is that of the review, which can come weeks after the publication: an advisory reviewed when 100 newer ones are already out is never read.
- GitHub allows 60 requests an hour from one IP address, shared by everything on the same network. Over the limit the source shows an HTTP error, and is read again at its next check. So don't shorten the interval of these sources too much.
- An advisory on packages of several ecosystems is one alert in each of their sources, and the same CVE can come from NVD too.
- Google News gives at most 100 articles per search, and reads only the first 32 words of one. So the words of a filter are split over several searches and, if one is full (90 articles or more), it is split in two until each part is no longer full or has a single word or phrase. If that alone fills a search, its articles of the last day are searched too.
- Google refuses those who ask too much. So the searches are made one at a time, 2 seconds apart, and after 40 in a reading the full ones are no longer split: with many filters a check can take minutes. If one of the searches made by splitting fails, what was already found is kept. **Try source** during an automatic check makes its own searches, on top of those. Don't shorten the interval of this source too much.
- **Known limit**: a name with more than 100 articles in a day can still lose some of them, and so can the full searches that are not split.
- When it searches many names together, Google News can leave out articles that it gives for a name alone, even if the search isn't full. Each filter makes its own searches: put a name that matters most in a filter of its own.
- **Google News gets the words to look for** of the active filters that use it. If you don't want that, switch it off or remove it from the filter.

### Security

- HTTPS only, in redirects too (at most 5), and never to the local network. The default sources can only redirect to their own [sites](#links).
- Nobody has verified the feeds you add: their news can be false. The app says so before it saves a new address.
- Control characters, invisible ones and those that turn around the direction of the text are removed from titles and texts, as they can make them look like others.
- At most 10 MB per answer, 30 seconds to download it and 30 to read it.
- Of the feeds and the GitHub advisories, the first 500 characters of the title and 20,000 of the text are kept: words after that point are not found.
- Only RSS, Atom, RDF or JSON text is accepted. HTML in the news becomes plain text; images, attachments and article pages are never downloaded. The descriptions of GitHub are Markdown, shown as they are written.

#### Links

A hacked source could publish links that deceive, and on a phone that is not up to date opening a page can be enough to be attacked. So a link opens only if both of these allow it:

- **Never open links**, in the settings, is off. It starts on, and blocks the links of every source.
- **Allow opening links**, in the source, is on. It starts on for the default sources, except Ransomware.live and Insicurezza Digitale, and off for the feeds you add. It goes back off if you change the address of the feed.

When a link is blocked, the alert says by what, and shows its site. The links of a deleted source are always blocked.

When links are allowed:

- The app knows the sites of each default source: they are in [lib/sources/sites.dart](lib/sources/sites.dart). For a feed you add, it is the one of its address. Subdomains are included. If a link leads to another site, the app warns you before opening it.
- The links of Google News go through Google: the app can't tell where they end.
- Links straight to a program, a script or an archive, such as `.apk`, `.exe` or `.zip`, don't open, not even with a `/`, a dot, a space or a `;` parameter after them. PDFs do, as many bulletins are.

**Known limit**: a site can start a download from a normal address too. If your browser downloads a file you didn't ask for, don't open it.

## Building the APK

You need Flutter 3.50.1 and the Android SDK.

```sh
flutter pub get --enforce-lockfile
flutter build apk --release
```

The APK is in `build/app/outputs/flutter-apk/app-release.apk`.

### Signing key

Without a key of your own, the APK is signed with the debug one of this computer: only good for testing.
Android accepts an update only if it is signed with the same key; otherwise you have to uninstall the app, losing the data. So create the key before using the app for real, and keep a copy of it:

```sh
keytool -genkeypair -v -keystore android/alert-hf.jks -alias alert-hf -keyalg RSA -keysize 4096 -validity 10000
```

Then create `android/key.properties` (Git ignores both this file and the key):

```properties
storeFile=alert-hf.jks
storePassword=…
keyAlias=alert-hf
keyPassword=…
```

## Releasing

GitHub Actions checks every push on `main` and every pull request: format, analysis and tests. It also looks for [known vulnerabilities](#vulnerabilities). On a version tag it repeats all of this, then builds the signed APK and publishes it in a [Release](https://github.com/NormalCrazy000/alert_HF/releases) with its SHA-256. If a step fails, nothing is published.

### Only once

1. Create the [signing key](#signing-key). Keep a copy of it and of its passwords outside GitHub, which doesn't show the secrets again: without the key the app can't be updated any more, only uninstalled.
2. In the repository settings on GitHub, under "Secrets and variables" → "Actions", add four repository secrets:

| Secret | Value |
|---|---|
| `KEYSTORE_BASE64` | what `base64 -w 0 android/alert-hf.jks` prints |
| `KEYSTORE_PASSWORD` | the password of the file |
| `KEY_ALIAS` | `alert-hf` |
| `KEY_PASSWORD` | the password of the key: the same as the file, unless `keytool` asked for another |

If the phone has an APK signed with the debug key, uninstall it before installing the first Release: alerts and settings are lost, but you can export the filters first.

### Every version

1. In `pubspec.yaml` raise `version`, both the name and the number after the `+`: from `1.0.0+1` to `1.1.0+2`.
2. Commit, and push on `main`.
3. Create the tag, `v` and the name of the version, and push it:

```sh
git tag v1.1.0
git push origin v1.1.0
```

The pipeline refuses a tag different from the version, a number not higher than those of the other version tags, and a commit that is not on `main`.
To correct a refused tag, delete it with `git push --delete origin v1.1.0` and `git tag -d v1.1.0`, then create it again. If only a secret was missing, add it and run the failed jobs again from GitHub.

## Installing

You need Android 8 or later. The signed APK of each version is in the [Releases](https://github.com/NormalCrazy000/alert_HF/releases); for one you build yourself, see "Building the APK".

- **From the computer**, with USB debugging enabled on the phone: `adb install -r build/app/outputs/flutter-apk/app-release.apk`
- **From the phone**: download the APK from the Release, or copy it, then open it and allow the installation from that source.

## Development

```sh
flutter pub get
flutter analyze
flutter test
```

The tests use SQLite on the computer: the first time, the `sqlite3` package downloads a copy of it from GitHub. It doesn't go into the APK: the app uses the SQLite of Android.

### Texts

Every text the user sees is in `lib/l10n/app_en.arb` and `lib/l10n/app_it.arb`: add it to both, or the tests fail. `flutter pub get` writes the Dart code from them, which Git ignores; after changing a text, run `flutter gen-l10n`.

### Dependencies

Only versions released at least 30 days ago and without known vulnerabilities are used, indirect ones included.
The same wait applies to the actions of the pipeline, which are locked to the SHA of a commit: a tag can be moved, a commit can't.
Dependabot takes care of it, configured in [.github/dependabot.yml](.github/dependabot.yml): every week it proposes the updates in a pull request, 30 days after their release. Security ones come at once.

In the repository settings on GitHub, "Dependabot alerts" and "Dependabot security updates" must be on.
Before accepting a pull request, wait for its checks to pass. If you update a library by hand, check the release date yourself on [pub.dev](https://pub.dev), or on GitHub for an action: Dependabot doesn't block versions that are too recent.

Only two exceptions to the 30 days are allowed, to be noted here: versions required by Flutter and security fixes. At the moment there are none.

### Vulnerabilities

Three scans look for known vulnerabilities (CVEs) in the libraries:

| Scan | Libraries | When | If it finds one |
|---|---|---|---|
| `osv-scanner` | Dart and Android | every push, pull request and version tag, and every morning | the check fails and the Release doesn't start |
| Trivy | Dart and Android | the same | the same |
| Dependabot | Dart | on its own, on GitHub | it warns you and proposes the update, but stops nothing |

The first two are in [.github/workflows/security.yml](.github/workflows/security.yml). They run on GitHub, on `pubspec.lock` and on the Android libraries that Gradle puts in the APK, and fail whatever the severity. They also fail if they can't check: in that case run the job again.

The same tools also run on your computer. `scripts/vuln_scan.sh` checks `pubspec.lock`, and `scripts/vuln_scan.sh --gradle` the Android libraries (slower). To get a warning on every commit, which goes on anyway, run this once per clone:

```bash
git config core.hooksPath .githooks
```

When a vulnerability is found, update the library: if it is an Android one, usually the Dart library that brings it. If there is no fix yet, or it doesn't concern the app, add an exception in both files, in the project folder, with the reason and an expiry at most 30 days away. After that date the check fails again.

`osv-scanner.toml`:

```toml
[[IgnoredVulns]]
id = "CVE-2026-0000"
effectiveUntil = 2026-01-31
reason = "Why it can wait"
```

`.trivyignore.yaml`:

```yaml
vulnerabilities:
  - id: CVE-2026-0000
    expired_at: 2026-01-31
    statement: Why it can wait
```

Dependabot doesn't update `osv-scanner` and Trivy: now and then, change their version and SHA-256 in `security.yml` by hand, choosing a version released at least 30 days ago. The SHA-256 is in the checksums file of each release.

Only published vulnerabilities are found, not mistakes in the code of the app, and Flutter itself is only partly covered: update it by hand. GitHub suspends the morning check after 60 days without activity in the repository: turn it on again from the Actions tab.
