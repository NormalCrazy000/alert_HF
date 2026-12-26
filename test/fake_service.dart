import 'package:alert_hf/alerts/checker.dart';
import 'package:alert_hf/background/service.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';

/// Stands in for the service of Android.
class FakeService extends FlutterForegroundTaskPlatform {
  /// Creates it, in place of the real one.
  FakeService() {
    FlutterForegroundTaskPlatform.instance = this;
    // It waits on a real clock, which the widget tests don't move.
    FlutterForegroundTask.skipServiceResponseCheck = true;
  }

  /// Whether the service is on.
  bool isOn = false;

  /// Whether Android lets the service start.
  bool canStart = true;

  /// How many requests to stop get lost.
  int lostStops = 0;

  /// Whether the service is out of the battery saving.
  bool unrestricted = false;

  /// The options of the last start.
  ForegroundTaskOptions? options;

  /// What the app sent to the service.
  final received = <Object>[];

  /// What the service answers to the app, if it does.
  CheckResult? answer;

  @override
  Future<bool> get isRunningService async => isOn;

  @override
  Future<bool> get isIgnoringBatteryOptimizations async => unrestricted;

  @override
  Future<bool> requestIgnoreBatteryOptimization() async => unrestricted = true;

  @override
  Future<void> startService({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
    int? serviceId,
    List<ForegroundServiceTypes>? serviceTypes,
    required String notificationTitle,
    required String notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) async {
    if (!canStart) throw StateError('refused');
    options = foregroundTaskOptions;
    isOn = true;
  }

  @override
  Future<void> stopService() async {
    if (lostStops > 0) {
      lostStops--;
    } else {
      isOn = false;
    }
  }

  @override
  void sendDataToTask(Object data) {
    received.add(data);
    if (answer case final answer?) {
      send(encodeResult(answer, asked: true));
    }
  }

  /// Sends [data] from the service to the app. The real way goes through a port,
  /// which the fake clock of the widget tests doesn't wait for.
  void send(Object data) {
    for (final callback in [...FlutterForegroundTask.dataCallbacks]) {
      callback(data);
    }
  }
}
