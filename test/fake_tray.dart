import 'package:alert_hf/background/tray.dart';

/// Stands in for the notifications of Android.
class FakeTray implements Tray {
  /// The notifications sent, in order.
  final sent = <Message>[];

  /// Whether the user allows notifications.
  bool allowed = true;

  /// Whether the user allows them when asked.
  bool allowsWhenAsked = true;

  /// Whether Android would show the question once more.
  bool asksAgain = false;

  /// How many notifications are already on the screen.
  int active = 0;

  /// After how many notifications the service dies, if it does.
  int? diesAfter;

  /// What happens while a notification is being sent, if anything.
  Future<void> Function()? meanwhile;

  /// How many times the settings of the phone were opened.
  int openedSettings = 0;

  @override
  Future<bool> isAllowed() async => allowed;

  @override
  Future<bool> ask() async => allowed = allowsWhenAsked;

  @override
  Future<bool> canAskAgain() async => asksAgain;

  @override
  Future<void> openSettings() async => openedSettings++;

  @override
  Future<int> activeCount() async => active;

  @override
  Future<void> show(Message message) async {
    if (sent.length == diesAfter) throw StateError('dead');
    sent.add(message);
    await meanwhile?.call();
  }
}
