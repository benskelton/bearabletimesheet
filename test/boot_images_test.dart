import 'dart:io';

import 'package:bearabletimesheet/boot_images.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('BearMark draws the very image warmBootImages decodes', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: BearMark(size: BearMark.headerSize)),
    );
    final image = tester.widget<Image>(find.byType(Image));
    const config = ImageConfiguration(devicePixelRatio: 1, bundle: null);
    final drawn = await image.image.obtainKey(
      config.copyWith(bundle: rootBundle),
    );
    final warmed = await bearLogoImage().obtainKey(
      config.copyWith(bundle: rootBundle),
    );
    expect(drawn, warmed);
  });

  test('main holds the first frame for the boot images', () {
    final main = File('lib/main.dart').readAsStringSync();
    final hold = main.indexOf('holdFirstFrameForBootImages(');
    expect(hold, greaterThan(0));
    expect(hold, lessThan(main.indexOf('runApp(')));
    final lib = File('lib/boot_images.dart').readAsStringSync();
    expect(lib, contains('binding.deferFirstFrame()'));
    expect(lib, contains('.whenComplete(binding.allowFirstFrame)'));
    expect(lib, contains('.timeout(cap'));
  });

  test('HTML placeholder header copies the Flutter sign-in AppBar', () {
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('<header><img src="assets/$kBearLogoAsset"'));
    expect(html, contains("localStorage.getItem('bearable.workspaceIcon')"));
    expect(html, contains("path !== '/login'"));
    expect(html, contains('bt-custom-mark'));
    expect(
      html,
      contains('html.bt-custom-mark #boot header img { visibility: hidden; }'),
    );
    expect(
      File('lib/platform/theme_cache_web.dart').readAsStringSync(),
      contains("'bearable.workspaceIcon'"),
    );
    expect(html, contains('<span>Bearable Timesheet</span></header>'));
    expect(html, contains('height: 56px'));
    expect(html, contains('left: 8px; top: 4px; width: 48px; height: 48px'));
    expect(html, contains('left: 72px'));
    expect(html, contains('font: 600 16px/23.2px SourceSans3'));
    expect(
      html,
      contains(
        'href="assets/assets/fonts/SourceSans3-SemiBold.ttf" as="font" type="font/ttf" crossorigin',
      ),
    );
  });

  test('placeholder leaves on the first real screen, not the first frame', () {
    final html = File('web/index.html').readAsStringSync();
    final web = File('lib/platform/boot_signal_web.dart').readAsStringSync();
    expect(web, contains("bootReadyEvent = 'bt-first-screen'"));
    expect(html, contains("addEventListener('bt-first-screen', leave"));
    expect(html, contains('setTimeout(leave, 2500)'));
    for (final f in [
      'lib/screens/sign_in_screen.dart',
      'lib/widgets/bear_mark.dart',
    ]) {
      expect(File(f).readAsStringSync(), contains('announceFirstScreen();'));
    }
  });
}
