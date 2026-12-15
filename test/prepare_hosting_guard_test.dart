// Guards tool/prepare_hosting.sh against staging a release build that lacks
// the App Check site key (it throws at startup and breaks /login).
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final keyFile = File('tool/app_check_recaptcha_site_key');

  Future<ProcessResult> run(String mainJs) async {
    final dir = await Directory.systemTemp.createTemp('hosting');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/index.html')
        .writeAsStringSync('<script src="flutter_bootstrap.js"></script>');
    File('${dir.path}/main.dart.js').writeAsStringSync(mainJs);
    File('${dir.path}/flutter_bootstrap.js')
        .writeAsStringSync('{"engineRevision":"${'a' * 40}"}');
    return Process.run('bash', ['tool/prepare_hosting.sh', dir.path]);
  }

  test('refuses a build without the App Check site key', () async {
    final r = await run('var x="no key here"');
    expect(r.exitCode, isNot(0));
    expect(r.stderr, contains('without the App Check site key'));
  }, skip: keyFile.existsSync() ? false : 'no site key file');

  test('stages a build that carries the key', () async {
    final key = keyFile.readAsStringSync().trim();
    final r = await run('var k="$key"');
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }, skip: keyFile.existsSync() ? false : 'no site key file');
}
