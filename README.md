# Alert HF

An Android app that checks public security sources and alerts you when a piece of news is about a name you follow (Nexi, Unieuro, Ubuntu…).
There is no server: the data stays on the phone, and is left out of Android's automatic backup too.

For now there are the **Filters** and **Sources** sections. The app doesn't check the sources by itself yet: history and notifications are described in [plan/alert-hf.md](plan/alert-hf.md) (in Italian).

## Language

The app is in Italian if the phone is in Italian, and in English otherwise. From Android 13 you can also choose the language of this app alone, in the phone settings.
What you write, the names of the sources and the news stay in their own language.

## Filters

A filter says what you want to be alerted about:

- **Name**: unique, regardless of case and accents.
- **Words to look for**: one per line, any of them is enough. Only whole words count, ignoring case, accents (of European languages) and the kind of apostrophe: "nexi" finds "NEXI" but not "connexion". A line can have several words, such as "data breach".
- **Words to exclude**: one per line. News with any of them is ignored.
- **Minimum severity**: optional. News whose source gives no severity gets through anyway.
- **Sources**: all the active ones, or only those you choose.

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
`sources` is `null` for all the sources, or lists the chosen ones: the default ones by the code in the table below, the others by address. Those that are not on the phone are ignored and reported.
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

- You can add RSS, Atom or RDF feeds. The default sources can be switched off but not deleted; **Restore defaults**, in the menu, puts them back to their initial state and interval.
- The interval between checks is 300 seconds, unless the source has its own: 900 for Google News, 6 hours for Have I Been Pwned. The minimum is 60.
- **Try source** reads it at once and shows what it returns. For NVD, about the last day is enough.
- **Google News gets the words to look for** of the active filters that use it. If you don't want that, switch it off or remove it from the filter.

### Security

- HTTPS only, in redirects too (at most 5), and never to the local network.
- At most 10 MB per answer, 30 seconds to download it and 30 to read it.
- Of the feeds, the first 500 characters of the title and 20,000 of the text are kept: words after that point are not found.
- Only RSS, Atom, RDF or JSON text is accepted. HTML in the news becomes plain text; images, attachments and article pages are never downloaded.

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

## Installing

You need Android 8 or later.

- **From the computer**, with USB debugging enabled on the phone: `adb install -r build/app/outputs/flutter-apk/app-release.apk`
- **From the phone**: copy the APK, open it and allow the installation from that source.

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
Dependabot takes care of it, configured in [.github/dependabot.yml](.github/dependabot.yml): every week it proposes the updates in a pull request, 30 days after their release. Security ones come at once.

In the repository settings on GitHub, "Dependabot alerts" and "Dependabot security updates" must be on.
Before accepting a pull request, run `flutter test` on its branch. If you update a library by hand, check the release date yourself on [pub.dev](https://pub.dev): Dependabot doesn't block versions that are too recent.

Only two exceptions to the 30 days are allowed, to be noted here: versions required by Flutter and security fixes. At the moment there are none.
