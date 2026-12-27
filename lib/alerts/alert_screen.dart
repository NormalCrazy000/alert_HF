import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../filters/filter.dart';
import '../forms.dart';
import '../l10n/app_localizations.dart';
import '../l10n/texts.dart';
import '../settings/settings_store.dart';
import '../sources/sites.dart';
import '../sources/source_list_screen.dart';
import 'alert.dart';
import 'alert_store.dart';

/// An alert, with what changed in it and the buttons to handle it.
class AlertScreen extends StatefulWidget {
  /// Creates the screen of the alert with this [id] in [store], which reads it
  /// again after each of the [checks] and when [closed] notifies.
  const AlertScreen({
    super.key,
    required this.store,
    required this.settings,
    required this.id,
    required this.checks,
    required this.closed,
  });

  /// Where the alert is.
  final AlertStore store;

  /// Where the setting that blocks the links is.
  final SettingsStore settings;

  /// The id of the alert.
  final int id;

  /// Has an event at the end of each check.
  final Stream<void> checks;

  /// Notifies when an alert opened from a notification is closed. It can be this
  /// same one, opened again over this screen.
  final Listenable closed;

  @override
  State<AlertScreen> createState() => _AlertScreenState();
}

class _AlertScreenState extends State<AlertScreen> {
  /// The alert shown, or null until it is read or if it is gone.
  Alert? _alert;

  /// Whether the settings block every link.
  bool _blocksLinks = true;

  /// Whether the alert has been looked for.
  bool _isRead = false;

  late final StreamSubscription<void> _checks;

  @override
  void initState() {
    super.initState();
    _checks = widget.checks.listen((_) => _reload());
    widget.closed.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    _checks.cancel();
    widget.closed.removeListener(_reload);
    super.dispose();
  }

  /// Reads the alert again and shows it.
  Future<void> _reload() async {
    final alert = await widget.store.byId(widget.id);
    final blocksLinks = await widget.settings.blocksLinks();
    if (!mounted) return;
    setState(() {
      _alert = alert;
      _blocksLinks = blocksLinks;
      _isRead = true;
    });
  }

  /// Waits for a [change] to be written and shows the result.
  Future<void> _apply(Future<void> change) async {
    await change;
    await _reload();
  }

  /// Opens [link] in the browser of the phone, if the user agrees to go to that
  /// site: anyone can write a link in a feed. It warns if the site is not one of
  /// [sites], those of the source.
  Future<void> _open(Uri link, List<String> sites) async {
    final texts = AppLocalizations.of(context);
    final confirmed = await confirm(
      context,
      question: texts.openQuestion(link.host),
      warning: isOnSites(link, sites) ? null : texts.otherSite,
      details: isOnSites(link, const [googleNewsSite])
          ? texts.throughGoogle
          : null,
      action: texts.open,
    );
    if (!confirmed) return;
    var isOpen = false;
    try {
      isOpen = await launchUrl(link, mode: LaunchMode.externalApplication);
    } on PlatformException {
      // As when the phone has no browser.
    }
    if (isOpen || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(texts.linkNotOpened)));
  }

  /// The button to open the [link] of [alert] or, if it can't be opened, why.
  Widget _link(AppLocalizations texts, Alert alert, Uri link) {
    final reason = _blocksLinks
        ? texts.linkBlockedByApp(link.host)
        : switch (alert.allowsLinks) {
            null => texts.linkBlockedWithoutSource(link.host),
            false => texts.linkBlockedBySource(link.host),
            true when !link.isScheme('https') => texts.linkNotSafe,
            true when isFile(link) => texts.linkIsFile,
            true => null,
          };
    return reason != null
        ? Text(reason)
        : OutlinedButton.icon(
            onPressed: () => _open(link, alert.sites),
            icon: const Icon(Icons.open_in_new),
            label: Text(texts.openLink),
          );
  }

  /// The buttons to handle [alert].
  Widget _buttons(AppLocalizations texts, Alert alert) {
    /// The button that puts the alert in [state], off if it already is.
    Widget button(String label, AlertState state) => FilledButton.tonal(
      onPressed: alert.state == state
          ? null
          : () => _apply(widget.store.setState(alert, state)),
      child: Text(label),
    );
    return Wrap(
      spacing: 8,
      children: [
        button(texts.markSeen, AlertState.seen),
        button(texts.markResolved, AlertState.resolved),
        OutlinedButton.icon(
          onPressed: () =>
              _apply(widget.store.setMuted(alert.id, !alert.muted)),
          icon: Icon(
            alert.muted ? Icons.notifications : Icons.notifications_off,
          ),
          label: Text(alert.muted ? texts.unmute : texts.mute),
        ),
      ],
    );
  }

  /// What the change found at [AlertVersion.until] of [before] did, given what
  /// the alert said [after] it.
  Widget _change(
    AppLocalizations texts,
    AlertVersion before,
    ({String title, String text, Severity? severity, bool exploited}) after,
  ) {
    /// How a field was and how it became, if it changed.
    List<Widget> field(String name, String old, String now) => [
      if (old != now) ...[
        const SizedBox(height: 8),
        Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(texts.before(old)),
        const SizedBox(height: 4),
        Text(texts.after(now)),
      ],
    ];
    String severity(Severity? severity) =>
        severity == null ? texts.unknownSeverity : texts.severity(severity);
    String exploited(bool exploited) => exploited ? texts.yes : texts.no;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              texts.changedOn(formatTime(context, before.until)),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            ...field(texts.newsTitle, before.title, after.title),
            ...field(texts.newsText, before.text, after.text),
            ...field(
              texts.severityField,
              severity(before.severity),
              severity(after.severity),
            ),
            ...field(
              texts.exploited,
              exploited(before.exploited),
              exploited(after.exploited),
            ),
          ],
        ),
      ),
    );
  }

  /// All that there is about [alert].
  Widget _body(AppLocalizations texts, Alert alert) {
    final news = alert.news;
    final link = news.link;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(news.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          [
            texts.state(alert.state),
            alert.filters.join(', '),
            alert.sourceName,
            if (news.date case final date?) formatTime(context, date),
            if (news.severity case final severity?)
              texts.newsSeverity(texts.severity(severity)),
            if (news.exploited) texts.exploited,
          ].join(' · '),
        ),
        const SizedBox(height: 16),
        _buttons(texts, alert),
        const SizedBox(height: 16),
        Text(news.text),
        const SizedBox(height: 16),
        if (link != null) _link(texts, alert, link),
        if (alert.changes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(texts.changes, style: Theme.of(context).textTheme.titleMedium),
          for (final (index, before) in alert.changes.indexed)
            _change(
              texts,
              before,
              // They go from the latest: after each there is the one above it.
              index == 0
                  ? (
                      title: news.title,
                      text: news.text,
                      severity: news.severity,
                      exploited: news.exploited,
                    )
                  : (
                      title: alert.changes[index - 1].title,
                      text: alert.changes[index - 1].text,
                      severity: alert.changes[index - 1].severity,
                      exploited: alert.changes[index - 1].exploited,
                    ),
            ),
        ],
        // Last, as some news has hundreds of them.
        if (news.cves.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(news.cves.join(' · ')),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(texts.alert)),
      body: switch (_alert) {
        final alert? => _body(texts, alert),
        null when _isRead => Center(child: Text(texts.alertGone)),
        null => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
