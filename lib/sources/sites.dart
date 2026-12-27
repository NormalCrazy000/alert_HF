/// The sites that each default source is expected to lead to, by its key. The
/// source is not read from any other either: without one that it uses, it fails.
///
/// They are here and not in the database, so that nothing can change them.
const defaultSites = {
  'csirt-italia': ['acn.gov.it'],
  'cert-agid': ['cert-agid.gov.it'],
  'ubuntu': ['ubuntu.com'],
  'cisa-kev': ['cisa.gov', 'nvd.nist.gov'],
  'nvd': ['nist.gov'],
  'hibp': ['haveibeenpwned.com'],
  'ransomware-live': ['ransomware.live'],
  'bleeping-computer': ['bleepingcomputer.com'],
  'hacker-news': ['feedburner.com', 'thehackernews.com'],
  'google-news': [googleNewsSite],
  'debian': ['debian.org'],
  'microsoft': ['microsoft.com'],
  'cybersecurity360': ['cybersecurity360.it'],
  'insicurezza-digitale': ['insicurezzadigitale.com'],
  'securityweek': ['securityweek.com'],
  'nodejs': ['nodejs.org'],
  'spring': ['spring.io'],
  'oracle': ['oracle.com'],
  // All of its links lead to GitHub.
  'kubernetes': ['kubernetes.io', 'github.com'],
  'krebs': ['krebsonsecurity.com'],
  'the-record': ['therecord.media'],
  'the-register': ['theregister.com'],
  'databreaches': ['databreaches.net'],
  'cert-eu': ['cert.europa.eu'],
  'cyber-canada': ['cyber.gc.ca'],
  'cisco': ['cisco.com'],
  'fortinet': ['fortinet.com'],
  'github-maven': ['github.com', 'api.github.com'],
  'github-npm': ['github.com', 'api.github.com'],
  'github-pip': ['github.com', 'api.github.com'],
  'github-composer': ['github.com', 'api.github.com'],
};

/// The site whose links lead to the articles of others.
const googleNewsSite = 'news.google.com';

/// The endings of the files that can harm, or hide others that do. PDFs are not
/// there: many bulletins are.
/// Dots, spaces and control characters after them don't change the file.
final _file = RegExp(
  r'\.(apk|apks|xapk|aab|exe|msi|bat|cmd|ps1|scr|js|vbs|jar|dmg|pkg|deb|rpm|'
  r'iso|zip|rar|7z|gz|tar)(?:\.|%20|%[01][0-9a-f])*$',
  caseSensitive: false,
);

/// A part of a path without a name, only with what doesn't change the file in
/// the part before it, as after "x.apk" in "x.apk/%20" and "x.apk/;v=1".
final _filler = RegExp(
  r'^(?:\.|%20|%[01][0-9a-f])*(?:;|$)',
  caseSensitive: false,
);

/// Returns the sites that the source with this [key] and [url] is expected to
/// lead to. For a feed of the user it is the one of its address.
List<String> sitesOf(String key, Uri url) =>
    defaultSites[key] ??
    // Of "www.it" the rest would be every Italian site.
    [url.host.replaceFirst(RegExp(r'^www\.(?=.*\.)'), '')];

/// Whether [url] is on one of [sites] or of their subdomains.
bool isOnSites(Uri url, List<String> sites) =>
    sites.any((site) => url.host == site || url.host.endsWith('.$site'));

/// Whether [link] leads straight to a file that is not to be opened.
///
/// [Uri] has already decoded the letters, digits and dots of the path, and has
/// encoded the spaces.
bool isFile(Uri link) {
  // There can be parameters, as in "x.apk;v=1".
  bool endsAsFile(String part) => part.split(';').any(_file.hasMatch);
  return endsAsFile(
    link.path
        .split('/')
        .lastWhere(
          (part) => endsAsFile(part) || !_filler.hasMatch(part),
          orElse: () => '',
        ),
  );
}
