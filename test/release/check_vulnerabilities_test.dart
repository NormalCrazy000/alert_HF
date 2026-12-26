import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final script = File('.github/scripts/check_vulnerabilities.sh').absolute.path;
  late Directory project;

  File file(String name) => File('${project.path}/$name');

  /// Puts in place of [tool] one that notes how it was called and what it could
  /// read, then ends with [exitCode].
  void fakeTool(String tool, {int exitCode = 0}) {
    final fake = file('bin/$tool')..createSync(recursive: true);
    fake.writeAsStringSync('''
#!/bin/bash
echo "\$@" > ${project.path}/$tool.called
for argument in "\$@"; do
  if [[ -d \$argument ]]; then ls "\$argument"; fi
  if [[ -f \$argument ]]; then basename "\$argument"; fi
done > ${project.path}/$tool.read
exit $exitCode
''');
    Process.runSync('chmod', ['+x', fake.path]);
  }

  /// Checks the libraries of [project].
  ProcessResult check() => Process.runSync(
    'bash',
    [script, 'android.lockfile'],
    workingDirectory: project.path,
    environment: {
      'PATH': '${project.path}/bin:${Platform.environment['PATH']}',
    },
  );

  String called(String tool) => file('$tool.called').readAsStringSync();

  setUp(() {
    project = Directory.systemTemp.createTempSync('check_vulnerabilities');
    file('pubspec.lock')
        .writeAsStringSync('packages:\n  http:\n    version: "1.6.0"\n');
    file(
      'android.lockfile',
    ).writeAsStringSync('# Note\na.b:c:1.0=releaseRuntimeClasspath\nempty=\n');
    fakeTool('osv-scanner');
    fakeTool('trivy');
  });
  tearDown(() => project.deleteSync(recursive: true));

  test('both tools read both lists', () {
    final result = check();
    expect(result.exitCode, 0, reason: '${result.stderr}');
    for (final tool in ['osv-scanner', 'trivy']) {
      expect(
        file('$tool.read').readAsLinesSync(),
        containsAll(['pubspec.lock', 'gradle.lockfile']),
      );
    }
  });

  test('Trivy is asked to fail when it finds something', () {
    check();
    // Without it, Trivy ends well whatever it finds.
    expect(called('trivy'), contains('--exit-code 1'));
  });

  for (final (failing, other) in [
    ('osv-scanner', 'trivy'),
    ('trivy', 'osv-scanner'),
  ]) {
    test('fails if only $failing does, after running $other too', () {
      fakeTool(failing, exitCode: 1);
      final result = check();
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains(failing));
      expect(file('$other.called').existsSync(), isTrue);
    });
  }

  // Trivy says that all is well when it finds no libraries.
  for (final (name, content) in [
    ('pubspec.lock', 'packages: {}\n'),
    ('android.lockfile', '# Note\nempty=releaseRuntimeClasspath\n'),
  ]) {
    test('refuses an empty $name', () {
      file(name).writeAsStringSync(content);
      final result = check();
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains(name));
    });

    // Gradle writes no list, without failing, if it can't find a library.
    test('refuses a missing $name', () {
      file(name).deleteSync();
      final result = check();
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains(name));
    });
  }

  // Both tools fail if they are given a file that isn't there.
  test('uses the files of the exceptions only when they are there', () {
    check();
    expect(called('osv-scanner'), isNot(contains('--config')));
    expect(called('trivy'), isNot(contains('--ignorefile')));
    file('osv-scanner.toml').createSync();
    file('.trivyignore.yaml').createSync();
    check();
    expect(called('osv-scanner'), contains('--config osv-scanner.toml'));
    expect(called('trivy'), contains('--ignorefile .trivyignore.yaml'));
  });
}
