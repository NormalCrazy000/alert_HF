import 'filter.dart';

/// The filters that come with the app: see `FilterStore.addDefaultsOnce`.
///
/// Their names and words are in Italian whatever the language of the phone, as
/// they are data that the user can change.
final defaultFilters = [
  // Companies, by sector, in every source.
  _filter('Pagamenti', [
    'Nexi',
    'PagoPA',
    'Satispay',
    'Worldline',
    'SumUp',
    'PayPal',
  ]),
  _filter('Poste e corrieri', [
    'Poste Italiane',
    'PostePay',
    'Corriere SDA',
    'SDA Express',
    'BRT',
    'Bartolini',
    'GLS',
    'InPost',
  ]),
  _filter('Negozi', [
    'Unieuro',
    'MediaWorld',
    'Euronics',
    'Trony',
    'Esselunga',
    'Conad',
    'Coop',
    'Carrefour',
    'Lidl',
    'Ikea',
    'Decathlon',
    'Zalando',
    'Amazon Italia',
  ]),
  _filter(
    'Telefonia ed energia',
    [
      'Telecom Italia',
      'Vodafone',
      'Fastweb',
      'WindTre',
      'Wind Tre',
      'Iliad',
      'Ho Mobile',
      'PosteMobile',
      'Enel',
      'Plenitude',
      'A2A',
      'Edison Energia',
      'Acea',
      'Gruppo Hera',
    ],
    // A protocol for AI is called A2A too.
    excluded: ['Agent2Agent', 'Agent-to-Agent'],
  ),
  _filter('Banche', [
    'Intesa Sanpaolo',
    'UniCredit',
    'Banco BPM',
    'BPER',
    'Monte dei Paschi',
    'Mediolanum',
    'Fineco',
    'ING Italia',
    'Revolut',
    'N26',
  ]),
  _filter('Pubblico e trasporti', [
    'INPS',
    'Agenzia delle Entrate',
    'Sogei',
    'Trenitalia',
    'Italo Treno',
    // Not "ATM" alone: it is a cash machine too.
    'ATM Milano',
    "Autostrade per l'Italia",
    'ITA Airways',
  ]),
  _filter('Web e identità digitale', [
    'W3C',
    'SPID',
    'CieID',
    // Not "Aruba" alone: it is a brand of network devices too.
    'Aruba PEC',
    'Aruba.it',
    'InfoCert',
  ]),

  // Not "Java" and "PHP" alone: NVD is full of files such as "login.php".
  _filter('Java', sources: _softwareSources, [
    'Java SE',
    'OpenJDK',
    'JDK',
    'Tomcat',
    'Spring Boot',
    'Spring Framework',
    'Spring Security',
    'Log4j',
    'Struts',
    'WebLogic',
    'Jetty',
    'WildFly',
    'Quarkus',
    'Netty',
  ]),
  _filter('Node.js', sources: _softwareSources, [
    'Node.js',
    'Nodejs',
    'npm',
    'Express.js',
    'Next.js',
    'React',
    'Angular',
    'Vue.js',
    'Electron',
    'Deno',
    'Bun',
  ]),
  _filter('Server e database', sources: _softwareSources, [
    'nginx',
    'Apache HTTP Server',
    'OpenSSL',
    'OpenSSH',
    'PostgreSQL',
    'MySQL',
    'MariaDB',
    'Redis',
    'MongoDB',
    'Elasticsearch',
  ]),
  _filter('Container e cloud', sources: _softwareSources, [
    'Docker',
    'Kubernetes',
    'containerd',
    'runc',
    'Helm',
    'Terraform',
    'GitLab',
    'Jenkins',
  ]),
  _filter('Python e PHP', sources: _softwareSources, [
    'Python',
    'Django',
    'Flask',
    'PHP-FPM',
    'PHP Group',
    'Laravel',
    'Symfony',
  ]),
  _filter('Sistemi e dispositivi', sources: _softwareSources, [
    'Windows',
    'Android',
    'iOS',
    'Chrome',
    'Firefox',
    'Fortinet',
    'FortiOS',
    'Cisco',
    'VMware',
    'Ivanti',
  ]),
  _filter(
    'Linux e WordPress',
    // Not in NVD: it has hundreds of them a week, mostly without a severity or
    // about a single plugin.
    sources: {'cisa-kev', 'csirt-italia', 'cert-eu', 'cyber-canada'},
    ['Linux kernel', 'WordPress'],
  ),

  // All the libraries of an ecosystem, whose name is in the text of each
  // advisory.
  _filter('Librerie Java', sources: {'github-maven'}, ['maven']),
  _filter('Librerie Node.js', sources: {'github-npm'}, ['npm']),
  _filter('Librerie Python', sources: {'github-pip'}, ['pip']),
  _filter('Librerie PHP', sources: {'github-composer'}, ['composer']),

  _filter(
    'Bollettini ufficiali',
    sources: {'nodejs', 'spring', 'oracle', 'kubernetes', 'cisco', 'fortinet'},
    [
      'CVE',
      'attacker',
      'Security Release',
      'Security Releases',
      'Security Advisory',
      'Security Incident',
      'vulnerability',
      'vulnerabilities',
      'bypass',
      'OpenSSL',
      'Critical Patch Update',
      'Critical Security Patch Update',
      'Security Alert',
    ],
    // These feeds have no field for the severity: Spring writes it in the title,
    // Cisco in the text. Fortinet only gives a score, so its less serious
    // bulletins get through too.
    excluded: [
      '- MEDIUM -',
      '- LOW -',
      'Security Impact Rating: Medium',
      'Security Impact Rating: Informational',
    ],
  ),
];

/// Where to look for software. Not in the news, full of generic articles, nor in
/// Google News, which would get the words.
const _softwareSources = {
  'cisa-kev',
  'nvd',
  'csirt-italia',
  'cert-eu',
  'cyber-canada',
};

/// Returns a filter from high severity on, in every source unless [sources] says
/// otherwise.
Filter _filter(
  String name,
  List<String> keywords, {
  List<String> excluded = const [],
  Set<String>? sources,
}) => Filter(
  name: name,
  keywords: keywords,
  excluded: excluded,
  minSeverity: Severity.high,
  sources: sources,
);
