import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web disables the browser context menu so canvas holds stay in-app', () {
    final main = File('lib/main.dart').readAsStringSync();
    final guard = main.indexOf('if (kIsWeb)');
    final disable = main.indexOf('BrowserContextMenu.disableContextMenu()');
    expect(guard, greaterThan(0));
    expect(disable, greaterThan(guard));
    expect(disable, lessThan(main.indexOf('runApp(')));
  });
}
