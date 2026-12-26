import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final script = File('.github/scripts/check_version.sh').absolute.path;
  late Directory repository;

  /// Runs git in [repository], away from the settings of this computer.
  void git(List<String> arguments) {
    final result = Process.runSync(
      'git',
      arguments,
      workingDirectory: repository.path,
      environment: {
        'GIT_CONFIG_GLOBAL': '/dev/null',
        'GIT_CONFIG_SYSTEM': '/dev/null',
        for (final who in ['AUTHOR', 'COMMITTER']) ...{
          'GIT_${who}_NAME': 'test',
          'GIT_${who}_EMAIL': 'test@example.org',
        },
      },
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  /// Commits a pubspec with [version].
  void commit(String version) {
    File('${repository.path}/pubspec.yaml')
        .writeAsStringSync('name: app\nversion: $version\n');
    git(['add', '.']);
    git(['commit', '--allow-empty', '-m', version]);
  }

  /// Says that the current commit is the last one of main on GitHub.
  void push() => git(['update-ref', 'refs/remotes/origin/main', 'HEAD']);

  /// Checks [tag], after putting it on the current commit as GitHub does.
  ProcessResult check(String tag) {
    git(['tag', tag]);
    return Process.runSync('bash', [
      script,
      tag,
    ], workingDirectory: repository.path);
  }

  /// Expects that [tag] is refused with an error that contains [message].
  void expectRefused(String tag, String message) {
    final result = check(tag);
    expect(result.exitCode, isNot(0));
    expect(result.stderr, contains(message));
  }

  setUp(() {
    repository = Directory.systemTemp.createTempSync('check_version');
    git(['init', '-b', 'main']);
  });
  tearDown(() => repository.deleteSync(recursive: true));

  test('the first tag has no previous one to pass', () {
    commit('1.0.0+1');
    push();
    final result = check('v1.0.0');
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  test('a tag different from the version is refused', () {
    commit('1.1.0+2');
    push();
    expectRefused('v1.2.0', 'v1.2.0');
  });

  test('a version without the number after the + is refused', () {
    commit('1.1.0');
    push();
    expectRefused('v1.1.0', '1.1.0');
  });

  test('the number must pass the one of the previous tag', () {
    commit('1.0.0+9');
    git(['tag', 'v1.0.0']);
    commit('1.1.0+9');
    push();
    expectRefused('v1.1.0', 'v1.0.0');
    // 10 comes before 9 as text, but not as a number.
    commit('1.2.0+10');
    push();
    final result = check('v1.2.0');
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  test('a mistaken tag does not stop the right one', () {
    commit('1.1.0+2');
    push();
    expectRefused('v1.1', 'v1.1');
    final result = check('v1.1.0');
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });

  for (final refused in ['1.1.0', '1.1.0+x']) {
    test('the refused version $refused does not stop the next one', () {
      commit(refused);
      git(['tag', 'v1.1.0']);
      commit('1.1.1+2');
      push();
      final result = check('v1.1.1');
      expect(result.exitCode, 0, reason: '${result.stderr}');
    });
  }

  test('a commit that is not on main is refused', () {
    commit('1.0.0+1');
    push();
    commit('1.1.0+2');
    expectRefused('v1.1.0', 'main');
  });
}
