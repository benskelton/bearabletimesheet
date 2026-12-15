import 'dart:async';
import 'dart:io';

import 'package:bearabletimesheet/app_check.dart';
import 'package:bearabletimesheet/widgets/app_check_gate.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() {
    appCheckReady = Future<void>.value();
    appCheckIsReady = true;
  });

  testWidgets('signed-in tree waits for App Check, then appears', (
    tester,
  ) async {
    final done = Completer<void>();
    appCheckReady = done.future;
    appCheckIsReady = false;
    await tester.pumpWidget(
      const MaterialApp(home: AppCheckGate(child: Text('inside'))),
    );
    expect(find.text('inside'), findsNothing);
    expect(find.byType(LoadingScene), findsOneWidget);
    appCheckIsReady = true;
    done.complete();
    await tester.pump();
    expect(find.text('inside'), findsOneWidget);
  });

  testWidgets('ready App Check shows the tree on the first frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: AppCheckGate(child: Text('inside'))),
    );
    expect(find.text('inside'), findsOneWidget);
  });

  test('activate starts immediately; getToken waits for the gate', () async {
    var activates = 0;
    var tokens = 0;
    startAppCheck(
      activate: () async {
        activates++;
      },
      getToken: () async {
        tokens++;
      },
    );
    expect(appCheckIsReady, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(activates, 1);
    expect(tokens, 0);
    final a = appCheckReady;
    final b = appCheckReady;
    await a;
    await b;
    expect(activates, 1);
    expect(tokens, 1);
    expect(appCheckIsReady, isTrue);
  });

  test('a second startAppCheck does not activate again', () async {
    var activates = 0;
    startAppCheck(
      activate: () async {
        activates++;
      },
      getToken: () async {},
    );
    startAppCheck(
      activate: () async {
        activates++;
      },
      getToken: () async {},
    );
    await appCheckReady;
    expect(activates, 1);
  });

  test('a failed token attempt still opens the gate', () async {
    startAppCheck(
      activate: () async {},
      getToken: () async => throw StateError('no token'),
    );
    await expectLater(appCheckReady, throwsStateError);
    expect(appCheckIsReady, isTrue);
  });

  test('callables await App Check; activate starts in boot without awaiting token', () {
    final api = File('lib/data/api.dart').readAsStringSync();
    expect(api, contains('await appCheckReady;'));
    final main = File('lib/main.dart').readAsStringSync();
    // Boot runs after the first screen (firebase_boot_test.dart covers order).
    final start = main.indexOf('startAppCheck(');
    final boot = main.indexOf('Future<void> _bootFirebase(');
    expect(start, greaterThan(boot));
    expect(boot, greaterThan(0));
    expect(main, contains("loadTrace('app-check-activate-start')"));
    expect(main, contains("loadTrace('app-check-token-start')"));
    // App Check must be active before Auth restores the saved user.
    expect(
      main,
      contains('primeFlutterFireAppCheckProvider(appCheckRecaptchaSiteKey)'),
    );
    expect(
      main.indexOf('primeFlutterFireAppCheckProvider('),
      lessThan(main.indexOf('Firebase.initializeApp')),
    );
    expect(main, isNot(contains('clearFlutterFireAppCheckProviderCache')));
    expect(main, contains('getToken(false)'));
    final storage = File('lib/platform/app_check_storage_web.dart')
        .readAsStringSync();
    expect(storage, contains("'FlutterFire-[DEFAULT]-recaptchaType'"));
    expect(storage, contains("'FlutterFire-[DEFAULT]-recaptchaSiteKey'"));
    expect(storage, contains("'enterprise'"));
    expect(
      storage,
      contains(
        'localStorage.setItem(\n      flutterFireAppCheckTypeKey,\n'
        '      flutterFireAppCheckEnterprise,',
      ),
    );
    expect(
      storage,
      contains('localStorage.setItem(flutterFireAppCheckSiteKey, siteKey)'),
    );
    expect(storage, isNot(contains('localStorage.removeItem')));
    // Must not delay first paint on getToken, and must not time out the gate.
    expect(main, isNot(contains('Timer(const Duration(seconds: 2)')));
    expect(main, isNot(contains('.timeout(')));
  });

  test('preload hints match what flutter_bootstrap.js fetches', () {
    final html = File('web/index.html').readAsStringSync();
    expect(
      html,
      contains(
        "hint('preload', base + 'canvaskit.wasm', 'fetch', 'application/wasm', true)",
      ),
    );
    expect(
      html,
      contains(
        "hint('modulepreload', base + 'canvaskit.js', null, null, true)",
      ),
    );
    expect(html, contains("hint('preload', 'main.dart.js', 'script')"));
    expect(
      html.indexOf('canvaskit.wasm'),
      lessThan(html.indexOf('flutter_bootstrap.js')),
    );
    final home = File('web/home.html').readAsStringSync();
    expect(home, contains('saveData'));
    expect(home, contains('requestIdleCallback'));
    final prep = File('tool/prepare_hosting.sh').readAsStringSync();
    expect(prep, contains('__FLUTTER_ENGINE_REVISION__'));
  });

  test('boot placeholder is inert and leaves on the first frame', () {
    final html = File('web/index.html').readAsStringSync();
    final boot = html.substring(
      html.indexOf('<div id="boot"'),
      html.indexOf('</div>', html.indexOf('<div id="boot"')),
    );
    expect(boot, isNot(contains('<button')));
    expect(boot, isNot(contains('<a ')));
    expect(html, contains('pointer-events: none'));
    expect(html, contains("'flutter-first-frame'"));
    expect(
      html.indexOf('id="boot"'),
      lessThan(html.indexOf('flutter_bootstrap.js')),
    );
  });

  testWidgets('bare loading scene is the spinner and its count', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LoadingScene.bare())),
    );
    expect(find.byType(PixelSpinner), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('5'), findsOneWidget);
  });

  test('HTML boot spinner copies PixelSpinner', () {
    final html = File('web/index.html').readAsStringSync();
    expect('<i></i>'.allMatches(html).length, PixelSpinner.ticks);
    expect(
      html,
      contains(
        'animation: boot-turn ${PixelSpinner.turn.inMilliseconds}ms linear infinite',
      ),
    );
    expect(
      html,
      contains(
        'width: ${PixelSpinner.pixel.toInt()}px; height: ${PixelSpinner.pixel.toInt()}px',
      ),
    );
    expect(html, contains('prefers-reduced-motion'));
    expect(html, isNot(contains('At it.')));
  });

  test('placeholder paints the cached workspace scheme before first paint', () {
    final html = File('web/index.html').readAsStringSync();
    final head = html.substring(0, html.indexOf('</head>'));
    final script = head.indexOf("localStorage.getItem('bearable.theme')");
    expect(script, greaterThan(0));
    // The script runs before the placeholder styles are parsed.
    expect(script, lessThan(head.indexOf('#boot {')));
    for (final v in [
      '--bt-canvas',
      '--bt-ink',
      '--bt-chip',
      '--bt-mist',
      '--bt-accent',
      '--bt-header',
    ]) {
      expect(head, contains('var($v'), reason: v);
    }
    expect(head, contains('theme-color'));
  });
}
