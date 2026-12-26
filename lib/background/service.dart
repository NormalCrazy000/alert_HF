import 'dart:async';
import 'dart:developer';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import '../alerts/checker.dart';
import '../data/database.dart';
import '../l10n/app_localizations.dart';
import '../settings/settings_store.dart';
import '../sources/downloader.dart';
import '../sources/network.dart';
import '../sources/source_reader.dart';
import 'notifier.dart';
import 'phone.dart';
import 'tray.dart';

/// What the app sends to the service to have every source checked.
const checkRequest = 'check';

/// Where Android starts the service, on an isolate of its own.
@pragma('vm:entry-point')
void startService() => FlutterForegroundTask.setTaskHandler(CheckTask());

/// Writes [result] in a form that can go from the service to the app. [asked]
/// tells whether it answers a [checkRequest].
Map<String, Object> encodeResult(CheckResult? result, {required bool asked}) =>
    {
      'asked': asked,
      if (result != null) ...{
        'offline': result.offline,
        'checked': result.checked,
        'failed': result.failed,
        'found': result.found,
        'changed': result.changed,
      },
    };

/// Reads what [encodeResult] wrote. The result is null if the check broke.
({bool asked, CheckResult? result}) decodeResult(Object data) {
  final map = data as Map;
  return (
    asked: map['asked'] as bool,
    result: map['checked'] == null
        ? null
        : (
            offline: map['offline'] as bool,
            checked: map['checked'] as int,
            failed: map['failed'] as int,
            found: map['found'] as int,
            changed: map['changed'] as int,
          ),
  );
}

/// The text of the fixed notification of the service.
Future<String> statusText(
  SettingsStore settings,
  AppLocalizations texts,
) async {
  final last = await settings.lastCheck();
  await initializeDateFormatting(texts.localeName);
  final time = last == null
      ? texts.noCheckYet
      : texts.lastCheck(
          DateFormat.yMMMd(texts.localeName).add_Hm().format(last.toLocal()),
        );
  return await settings.isOffline() ? '${texts.noNetworkWaiting} $time' : time;
}

/// What the service works with.
typedef _Tools = ({
  Database db,
  Checker checker,
  Notifier notifier,
  SettingsStore settings,
});

/// What the service does: it checks the sources when their time comes, or when
/// the app asks, and notifies what it finds.
class CheckTask extends TaskHandler {
  /// What the service works with, or null until it is asked for.
  Future<_Tools>? _tools;

  /// The last text of the fixed notification.
  String? _status;

  /// Whether [_watch] is waiting for the database.
  bool _isWatching = false;

  /// Whether what an interrupted service left to tell has been sent.
  bool _hasCaughtUp = false;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // Not awaited: Android waits for this to start the repeated event.
    unawaited(_run());
  }

  /// Opens the database and prepares the notifications.
  Future<_Tools> _open() async {
    try {
      final db = await untilAnswered(
        openAppDatabase(databaseFactory, databaseName),
      );
      final tray = PhoneTray((await phoneTexts()).alerts);
      await tray.init();
      return (
        db: db,
        checker: Checker(
          db,
          reader: SourceReader(Downloader(publicClient())),
          isOnline: isPhoneOnline,
        ),
        notifier: Notifier(db, tray),
        settings: SettingsStore(db),
      );
    } catch (_) {
      // The next event tries again, as when the memory of the phone was full.
      _tools = null;
      rethrow;
    }
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _watch();
    _run();
  }

  /// Makes sure that the database answers. Otherwise a check could wait for it
  /// forever, and all the next ones for that check.
  Future<void> _watch() async {
    if (_isWatching) return;
    _isWatching = true;
    try {
      final (:db, checker: _, notifier: _, settings: _) = await (_tools ??=
          _open());
      await untilAnswered(db.rawQuery('SELECT 1'));
    } catch (e, trace) {
      log('Database not available', error: e, stackTrace: trace);
    } finally {
      _isWatching = false;
    }
  }

  @override
  void onReceiveData(Object data) {
    if (data == checkRequest) _run(asked: true);
  }

  /// Checks the sources whose time has come or, if the app [asked], all of them.
  /// Then tells the user and the app.
  Future<void> _run({bool asked = false}) async {
    CheckResult? result;
    try {
      final (db: _, :checker, :notifier, :settings) = await (_tools ??=
          _open());
      // The schedule can wait for the next event, the user can't.
      if (checker.isBusy && !asked) return;
      result = await checker.check(dueOnly: !asked);
      if (result.checked == 0 && _hasCaughtUp && !asked) return;
      final texts = await phoneTexts();
      await notifier.send(texts);
      _hasCaughtUp = true;
      final status = await statusText(settings, texts);
      if (status != _status) {
        await FlutterForegroundTask.updateService(
          notificationTitle: texts.serviceTitle,
          notificationText: status,
        );
        _status = status;
      }
    } catch (e, trace) {
      // The next event tries again: an error must not stop the service.
      log('Check failed', error: e, stackTrace: trace);
    }
    FlutterForegroundTask.sendDataToMain(encodeResult(result, asked: asked));
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    if (await _tools case final tools?) {
      await untilAnswered(tools.checker.stop());
    }
  }
}
