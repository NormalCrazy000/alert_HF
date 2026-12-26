import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'phone.dart';

/// A notification.
class Message {
  /// Creates a notification.
  const Message({
    required this.tag,
    required this.id,
    required this.title,
    required this.body,
    this.alert,
  });

  /// With [id], what tells it apart: another with the same two replaces it.
  final String tag;

  /// See [tag].
  final int id;

  /// The first line.
  final String title;

  /// The text.
  final String body;

  /// The id of the alert to open when the user taps it. Without it, the tap
  /// opens the list.
  final int? alert;
}

/// Where the notifications go.
abstract class Tray {
  /// Whether the user allows notifications.
  Future<bool> isAllowed();

  /// Asks the user to allow them, and returns the answer. After two refusals
  /// Android answers by itself, without asking.
  Future<bool> ask();

  /// Whether [ask] would show the question again after a refusal, rather than
  /// answer by itself.
  Future<bool> canAskAgain();

  /// Opens the settings of the phone about the notifications of the app.
  Future<void> openSettings();

  /// How many notifications of the app are on the screen now.
  Future<int> activeCount();

  /// Shows [message].
  Future<void> show(Message message);
}

/// The notifications of Android.
class PhoneTray implements Tray {
  /// Creates the notifications, in a channel with this [channelName]: the user
  /// sees it in the settings of the phone.
  PhoneTray(this.channelName);

  /// The name of the channel.
  final String channelName;

  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()!;

  /// Must end before anything else. [onTap] gets the alert to open, or null for
  /// the list: at once, if the app was opened from a notification.
  Future<void> init({void Function(int? alert)? onTap}) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (tap) =>
          onTap?.call(int.tryParse(tap.payload ?? '')),
    );
    if (onTap == null) return;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      onTap(int.tryParse(launch!.notificationResponse?.payload ?? ''));
    }
  }

  @override
  Future<bool> isAllowed() async =>
      await _android.areNotificationsEnabled() ?? false;

  @override
  Future<bool> ask() async =>
      await _android.requestNotificationsPermission() ?? false;

  @override
  Future<bool> canAskAgain() => canAskNotifications();

  @override
  Future<void> openSettings() => _android.openAppNotificationSettings();

  @override
  Future<int> activeCount() async =>
      (await _android.getActiveNotifications()).length;

  @override
  Future<void> show(Message message) => _plugin.show(
    id: message.id,
    title: message.title,
    body: message.body,
    payload: '${message.alert ?? ''}',
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        'alerts',
        channelName,
        importance: Importance.high,
        priority: Priority.high,
        tag: message.tag,
        // The whole text, when the user expands it.
        styleInformation: BigTextStyleInformation(message.body),
      ),
    ),
  );
}
