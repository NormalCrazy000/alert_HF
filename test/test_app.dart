import 'dart:async';

import 'package:alert_hf/alerts/alert_store.dart';
import 'package:alert_hf/alerts/checker.dart';
import 'package:alert_hf/background/background.dart';
import 'package:alert_hf/filters/filter_store.dart';
import 'package:alert_hf/main.dart';
import 'package:alert_hf/settings/settings_store.dart';
import 'package:alert_hf/sources/source_reader.dart';
import 'package:alert_hf/sources/source_store.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'fake_reader.dart';
import 'fake_service.dart';
import 'fake_tray.dart';

/// Returns the app on the data in [db], with stand-ins for the network and for
/// Android where no other is given.
AlertHfApp testApp(
  Database db, {
  Key? key,
  FilterStore? filters,
  SourceReader? reader,
  Background? background,
  FakeTray? tray,
  Stream<int?>? taps,
}) {
  if (background == null) FakeService();
  final used = reader ?? FakeReader();
  return AlertHfApp(
    key: key,
    alerts: AlertStore(db),
    filters: filters ?? FilterStore(db),
    sources: SourceStore(db),
    settings: SettingsStore(db),
    reader: used,
    background: background ?? testBackground(db, reader: used),
    tray: tray ?? FakeTray(),
    taps: taps ?? const Stream.empty(),
  );
}

/// Returns the link with the service, on the data in [db].
Background testBackground(
  Database db, {
  required SourceReader reader,
  bool online = true,
}) => Background(
  Checker(db, reader: reader, isOnline: () async => online),
  SettingsStore(db),
  AlertStore(db),
);
