import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final script = File('.github/scripts/build_apk.sh').absolute.path;
  late Directory project;

  const secrets = {
    'KEYSTORE_BASE64': 'a2V5', // "key"
    'KEYSTORE_PASSWORD': r'store\pass',
    'KEY_ALIAS': 'alert-hf',
    'KEY_PASSWORD': 'key=pass',
  };

  /// Writes an executable, in place of a tool of the pipeline.
  void fakeTool(String path, String body) {
    final file = File('${project.path}/$path')..createSync(recursive: true);
    file.writeAsStringSync('#!/bin/bash\n$body\n');
    Process.runSync('chmod', ['+x', file.path]);
  }

  /// Builds version 1.1.0 with [environment] as secrets.
  ProcessResult build(Map<String, String> environment) => Process.runSync(
    'bash',
    [script, '1.1.0'],
    workingDirectory: project.path,
    includeParentEnvironment: false,
    environment: {
      'PATH': '${project.path}/bin:${Platform.environment['PATH']}',
      'ANDROID_HOME': '${project.path}/sdk',
      ...environment,
    },
  );

  bool exists(String path) => File('${project.path}/$path').existsSync();

  /// The key and its passwords must never outlive the build.
  void expectNoKeyLeft() {
    expect(exists('android/key.properties'), isFalse);
    expect(exists('android/alert-hf.jks'), isFalse);
  }

  setUp(() {
    project = Directory.systemTemp.createTempSync('build_apk');
    Directory('${project.path}/android').createSync();
    // Keeps a copy of what Gradle would read, as the script deletes it.
    fakeTool('bin/flutter', '''
cp android/key.properties seen.properties
cp android/alert-hf.jks seen.jks
mkdir -p build/app/outputs/flutter-apk
echo apk > build/app/outputs/flutter-apk/app-release.apk''');
    fakeTool(
      'sdk/build-tools/36.0.0/apksigner',
      'echo "Signer #1 certificate DN: CN=Alert HF"',
    );
  });
  tearDown(() => project.deleteSync(recursive: true));

  test('builds the APK with the key, and its SHA-256', () {
    final result = build(secrets);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(File('${project.path}/seen.jks').readAsStringSync(), 'key');
    // In a .properties file a backslash is written twice.
    expect(
      const LineSplitter().convert(
        File('${project.path}/seen.properties').readAsStringSync(),
      ),
      [
        'storeFile=alert-hf.jks',
        r'storePassword=store\\pass',
        'keyAlias=alert-hf',
        'keyPassword=key=pass',
      ],
    );
    final sum = Process.runSync('sha256sum', [
      '-c',
      'alert-hf-1.1.0.apk.sha256',
    ], workingDirectory: '${project.path}/release');
    expect(sum.exitCode, 0, reason: '${sum.stderr}');
    expectNoKeyLeft();
  });

  for (final name in secrets.keys) {
    // GitHub gives an empty text for a secret that isn't there.
    test('stops before building if $name is missing', () {
      final result = build({...secrets, name: ''});
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains(name));
      expect(exists('seen.properties'), isFalse);
      expectNoKeyLeft();
    });
  }

  test('stops before building if the key is not valid Base64', () {
    final result = build({...secrets, 'KEYSTORE_BASE64': '@@'});
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('KEYSTORE_BASE64'));
    expect(exists('seen.properties'), isFalse);
    expectNoKeyLeft();
  });

  test('refuses an APK signed with the debug key', () {
    fakeTool(
      'sdk/build-tools/36.0.0/apksigner',
      'echo "Signer #1 certificate DN: C=US, O=Android, CN=Android Debug"',
    );
    final result = build(secrets);
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains('debug'));
    expect(exists('release/alert-hf-1.1.0.apk'), isFalse);
  });

  test('refuses an APK whose signature is not valid', () {
    fakeTool('sdk/build-tools/36.0.0/apksigner', 'exit 1');
    expect(build(secrets).exitCode, isNot(0));
    expect(exists('release/alert-hf-1.1.0.apk'), isFalse);
  });

  test('deletes the key even if the build fails', () {
    fakeTool('bin/flutter', 'exit 1');
    expect(build(secrets).exitCode, isNot(0));
    expectNoKeyLeft();
  });

  // On the user's computer the real key is there, and can't be made again.
  for (final path in ['android/key.properties', 'android/alert-hf.jks']) {
    test('never touches a $path already there', () {
      final file = File('${project.path}/$path')..writeAsStringSync('real');
      final result = build(secrets);
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains(path));
      expect(file.readAsStringSync(), 'real');
    });
  }
}
