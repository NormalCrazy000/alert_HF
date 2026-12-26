import 'dart:ui';

import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';

/// What answers is `PhoneChannel`, in the Android code.
const _channel = MethodChannel('alert_hf/phone');

/// Whether the phone has a network that leads to the internet.
Future<bool> isPhoneOnline() async =>
    (await _channel.invokeMethod<bool>('isOnline'))!;

/// Whether Android would ask the user about the notifications again, after a
/// refusal. Only for the app: the service has no screen to ask from.
Future<bool> canAskNotifications() async =>
    (await _channel.invokeMethod<bool>('canAskNotifications'))!;

/// The texts in the language of the phone, for the service: it has no screen to
/// take them from.
Future<AppLocalizations> phoneTexts() async =>
    lookupAppLocalizations(appLocale(await _channel.invokeMethod('language')));

/// The language of the app on a phone in this [language]: Italian or English.
Locale appLocale(String? language) => Locale(language == 'it' ? 'it' : 'en');
