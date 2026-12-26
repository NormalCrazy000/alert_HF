import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../alerts/alert_store.dart';
import '../alerts/checker.dart';
import '../l10n/app_localizations.dart';
import '../settings/settings_store.dart';
import 'service.dart';

/// How often the service looks for sources to check. Less than the shortest
/// interval, so that each is checked close to its time.
const _tick = Duration(seconds: 10);

/// How long to wait for the service each time, before looking if it is still
/// there.
const _wait = Duration(seconds: 5);

/// How long to wait for the service in all. The first reading of NVD can take
/// minutes; much later than that, the request got lost.
const _longestWait = Duration(minutes: 10);

/// Whether the service is on.
Future<bool> isServiceRunning() => FlutterForegroundTask.isRunningService;

/// The service of the app as seen from its screens: they switch it on and off,
/// and ask for checks.
class Background {
  /// Creates the link with the service. While it is off, the checks are up to
  /// [_checker].
  Background(this._checker, this._settings, this._alerts);

  final Checker _checker;
  final SettingsStore _settings;
  final AlertStore _alerts;

  final _results = StreamController<CheckResult?>.broadcast();
  final _answers = StreamController<CheckResult?>.broadcast();

  /// The result of each check, whoever started it, or null if it broke.
  Stream<CheckResult?> get results => _results.stream;

  /// Starts listening to the service. If the user wants it but the phone
  /// stopped it, starts it again.
  Future<void> init(AppLocalizations texts) async {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.addTaskDataCallback((data) {
      final (:asked, :result) = decodeResult(data);
      if (asked) _answers.add(result);
      _results.add(result);
    });
    if (await _settings.isAutomatic() && !await isRunning()) {
      await _start(texts);
    }
  }

  /// Whether the service is on.
  Future<bool> isRunning() => isServiceRunning();

  /// Switches the service on. Returns whether Android allowed it.
  Future<bool> start(AppLocalizations texts) async {
    await _settings.setAutomatic(true);
    return _start(texts);
  }

  /// Does the work of [start].
  Future<bool> _start(AppLocalizations texts) async {
    // Never two checks at the same time.
    await _checker.idle;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'service',
        channelName: texts.automaticCheck,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(_tick.inMilliseconds),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
      ),
    );
    final result = await FlutterForegroundTask.startService(
      serviceId: 1,
      serviceTypes: [ForegroundServiceTypes.specialUse],
      notificationTitle: texts.serviceTitle,
      notificationText: await statusText(_settings, texts),
      notificationIcon: const NotificationIcon(
        metaDataName: 'it.alerthf.alert_hf.NOTIFICATION_ICON',
      ),
      callback: startService,
    );
    return result is ServiceRequestSuccess;
  }

  /// Switches the service off. Returns whether it is.
  Future<bool> stop() async {
    await _settings.setAutomatic(false);
    // Twice, as the first request is lost if in that instant the service is
    // updating its notification.
    for (var i = 0; i < 2 && await isRunning(); i++) {
      await FlutterForegroundTask.stopService();
    }
    return !await isRunning();
  }

  /// Checks every source now, and returns the result or null if the check broke
  /// or the service doesn't answer.
  Future<CheckResult?> checkNow() async {
    if (await isRunning()) {
      final answer = _answers.stream.first;
      FlutterForegroundTask.sendDataToTask(checkRequest);
      var waited = Duration.zero;
      while (await isRunning()) {
        if (waited >= _longestWait) return null;
        try {
          return await answer.timeout(_wait);
        } on TimeoutException {
          waited += _wait;
        }
      }
    }
    final result = await _checker.check();
    // The user is looking at them: switching the service on later must not
    // notify them all.
    await _alerts.markNotified(await _alerts.pending());
    _results.add(result);
    return result;
  }

  /// Whether Android leaves the service alone when the phone is not in use.
  Future<bool> isUnrestricted() =>
      FlutterForegroundTask.isIgnoringBatteryOptimizations;

  /// Asks the user not to restrict the service.
  Future<void> askUnrestricted() =>
      FlutterForegroundTask.requestIgnoreBatteryOptimization();
}
