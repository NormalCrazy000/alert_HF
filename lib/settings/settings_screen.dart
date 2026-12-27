import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../background/background.dart';
import '../background/tray.dart';
import '../forms.dart';
import '../l10n/app_localizations.dart';
import '../sources/source.dart';
import '../sources/source_list_screen.dart';
import '../sources/source_store.dart';
import 'settings_store.dart';

/// What the screen shows, read all together.
typedef _Status = ({
  bool isRunning,
  int interval,
  bool blocksLinks,
  bool canNotify,
  bool isUnrestricted,
  DateTime? lastCheck,
  bool isOffline,
  int failing,
});

/// The settings of the automatic check and of the links, and how the last check
/// went.
class SettingsScreen extends StatefulWidget {
  /// Creates the screen of the settings in [store].
  const SettingsScreen({
    super.key,
    required this.store,
    required this.sources,
    required this.background,
    required this.tray,
  });

  /// Where the settings are.
  final SettingsStore store;

  /// Where the sources are, to count those that fail.
  final SourceStore sources;

  /// The service.
  final Background background;

  /// The notifications.
  final Tray tray;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// What is shown, or null until it is read.
  _Status? _status;

  /// Whether the service is being switched on or off.
  bool _isSwitching = false;

  late final StreamSubscription<void> _results;

  /// The user gives the permissions in the settings of the phone, and then comes
  /// back here.
  late final _lifecycle = AppLifecycleListener(onResume: _reload);

  @override
  void initState() {
    super.initState();
    _results = widget.background.results.listen((_) => _reload());
    _lifecycle;
    _reload();
  }

  @override
  void dispose() {
    _results.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Reads everything again and shows it.
  Future<void> _reload() async {
    final sources = await widget.sources.all();
    final status = (
      isRunning: await widget.background.isRunning(),
      interval: await widget.store.interval(),
      blocksLinks: await widget.store.blocksLinks(),
      canNotify: await widget.tray.isAllowed(),
      isUnrestricted: await widget.background.isUnrestricted(),
      lastCheck: await widget.store.lastCheck(),
      isOffline: await widget.store.isOffline(),
      failing: sources.where((s) => s.active && s.error != null).length,
    );
    if (mounted) setState(() => _status = status);
  }

  /// Switches the service on, after asking for the permissions, or off.
  Future<void> _setAutomatic(bool on) async {
    final texts = AppLocalizations.of(context);
    setState(() => _isSwitching = true);
    try {
      if (!on) {
        if (await widget.background.stop() || !mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(texts.serviceNotStopped)));
        return;
      }
      if (!_status!.canNotify) await _askNotifications();
      if (!_status!.isUnrestricted) await _askUnrestricted();
      // Without the permissions it still works, only worse: the screen says how.
      if (await widget.background.start(texts) || !mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(texts.serviceNotStarted)));
    } finally {
      if (mounted) setState(() => _isSwitching = false);
      await _reload();
    }
  }

  /// Asks for the permission to notify, saying why.
  Future<void> _askNotifications() async {
    final texts = AppLocalizations.of(context);
    final confirmed = await confirm(
      context,
      question: texts.notificationsQuestion,
      details: texts.notificationsReason,
      action: texts.goOn,
    );
    if (!confirmed) return;
    // Android doesn't ask again after two refusals: only its settings are left.
    if (!await widget.tray.ask() && !await widget.tray.canAskAgain()) {
      await widget.tray.openSettings();
    }
    await _reload();
  }

  /// Asks to leave the service out of the battery saving, saying why.
  Future<void> _askUnrestricted() async {
    if (!mounted) return;
    final texts = AppLocalizations.of(context);
    final confirmed = await confirm(
      context,
      question: texts.batteryQuestion,
      details: texts.batteryReason,
      action: texts.goOn,
    );
    if (!confirmed) return;
    await widget.background.askUnrestricted();
    await _reload();
  }

  /// Asks for a new general interval, instead of [current].
  Future<void> _changeInterval(int current) async {
    final seconds = await showDialog<int>(
      context: context,
      builder: (_) => _IntervalDialog(current),
    );
    if (seconds == null) return;
    await widget.store.setInterval(seconds);
    await _reload();
  }

  /// Blocks every link, or leaves it to each source.
  Future<void> _setBlocksLinks(bool on) async {
    await widget.store.setBlocksLinks(on);
    await _reload();
  }

  /// The row of a permission: whether it is given and, if not, why it matters
  /// and the way to give it.
  Widget _permission(
    AppLocalizations texts, {
    required String title,
    required bool isGiven,
    required String reason,
    required VoidCallback ask,
  }) => ListTile(
    title: Text(title),
    subtitle: Text(isGiven ? texts.allowed : reason),
    trailing: isGiven
        ? const Icon(Icons.check)
        : TextButton(onPressed: ask, child: Text(texts.allow)),
  );

  /// The rows, given the [status].
  List<Widget> _rows(AppLocalizations texts, _Status status) => [
    SwitchListTile(
      title: Text(texts.automaticCheck),
      subtitle: Text(texts.automaticCheckHelp),
      value: status.isRunning,
      onChanged: _isSwitching ? null : _setAutomatic,
    ),
    ListTile(
      title: Text(texts.interval),
      subtitle: Text(texts.generalIntervalHelp),
      trailing: Text('${status.interval}'),
      onTap: () => _changeInterval(status.interval),
    ),
    SwitchListTile(
      title: Text(texts.neverOpenLinks),
      subtitle: Text(texts.neverOpenLinksHelp),
      value: status.blocksLinks,
      onChanged: _setBlocksLinks,
    ),
    _permission(
      texts,
      title: texts.notifications,
      isGiven: status.canNotify,
      reason: texts.notificationsReason,
      ask: _askNotifications,
    ),
    _permission(
      texts,
      title: texts.battery,
      isGiven: status.isUnrestricted,
      reason: texts.batteryReason,
      ask: _askUnrestricted,
    ),
    ListTile(
      title: Text(switch (status.lastCheck) {
        final time? => texts.lastCheck(formatTime(context, time)),
        null => texts.noCheckYet,
      }),
      subtitle: Text(
        status.isOffline
            ? (status.isRunning ? texts.noNetworkWaiting : texts.noNetwork)
            : status.failing > 0
            ? texts.failingSources(status.failing)
            : texts.noFailingSources,
        style: status.isOffline || status.failing > 0
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(texts.settings)),
      body: switch (_status) {
        null => const Center(child: CircularProgressIndicator()),
        final status => ListView(children: _rows(texts, status)),
      },
    );
  }
}

/// Asks for the general interval, and closes with its seconds.
class _IntervalDialog extends StatefulWidget {
  const _IntervalDialog(this.current);

  /// The interval there is now.
  final int current;

  @override
  State<_IntervalDialog> createState() => _IntervalDialogState();
}

class _IntervalDialogState extends State<_IntervalDialog> {
  final _form = GlobalKey<FormState>();
  late final _interval = TextEditingController(text: '${widget.current}');

  @override
  void dispose() {
    _interval.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(texts.interval),
      content: Form(
        key: _form,
        child: TextFormField(
          controller: _interval,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(7),
          ],
          validator: (value) => (int.tryParse(value!) ?? 0) < minInterval
              ? texts.intervalTooShort(minInterval)
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(texts.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, int.parse(_interval.text));
          },
          child: Text(texts.save),
        ),
      ],
    );
  }
}
