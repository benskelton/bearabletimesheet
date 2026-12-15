import 'dart:async';
import 'dart:io';

import 'package:bearabletimesheet/app_check.dart';
import 'package:bearabletimesheet/boot_images.dart';
import 'package:bearabletimesheet/firebase_boot.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/widgets/app_check_gate.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  tearDown(() {
    finishFirebaseBoot();
    firebaseReady = Future<void>.value();
    firebaseIsReady = true;
    appCheckReady = Future<void>.value();
    appCheckIsReady = true;
  });

  test('auth stays loading until Firebase has booted', () async {
    deferFirebaseBoot();
    final container = ProviderContainer(
      overrides: [firebaseAuthProvider.overrideWithValue(FakeAuth())],
    );
    addTearDown(container.dispose);
    final sub = container.listen(authUserProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(container.read(authUserProvider).isLoading, isTrue);
    finishFirebaseBoot();
    expect(firebaseIsReady, isTrue);
    await expectLater(
      container.read(authUserProvider.future),
      completion(isNull),
    );
  });

  test('a failed boot reaches auth as an error, not a hang', () async {
    deferFirebaseBoot();
    final container = ProviderContainer(
      overrides: [firebaseAuthProvider.overrideWithValue(FakeAuth())],
    );
    addTearDown(container.dispose);
    final sub = container.listen(authUserProvider, (_, _) {});
    addTearDown(sub.close);
    finishFirebaseBoot(StateError('no app'));
    await expectLater(
      container.read(authUserProvider.future),
      throwsStateError,
    );
    expect(firebaseIsReady, isFalse);
  });

  test(
    'App Check stays closed until boot starts it, then needs a token',
    () async {
      holdAppCheckUntilStarted();
      expect(appCheckIsReady, isFalse);
      var opened = false;
      unawaited(appCheckReady.then((_) => opened = true));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(opened, isFalse);
      var activates = 0;
      var tokens = 0;
      startAppCheck(
        activate: () async => activates++,
        getToken: () async => tokens++,
      );
      await appCheckReady;
      await Future<void>.delayed(Duration.zero);
      expect(opened, isTrue);
      expect(activates, 1);
      expect(tokens, 1);
    },
  );

  testWidgets('/app holds the loading scene while Firebase boots', (
    tester,
  ) async {
    holdAppCheckUntilStarted();
    await tester.pumpWidget(
      const MaterialApp(home: AppCheckGate(child: Text('inside'))),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('inside'), findsNothing);
    expect(find.byType(LoadingScene), findsOneWidget);
    startAppCheck(activate: () async {}, getToken: () async {});
    await tester.pump();
    expect(find.text('inside'), findsOneWidget);
  });

  testWidgets('first screen is reported a frame after it paints', (
    tester,
  ) async {
    var shown = false;
    unawaited(firstScreenShown().then((_) => shown = true));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LoadingScene.bare())),
    );
    await tester.pump();
    await tester.pump();
    expect(shown, isTrue);
  });

  test('Firebase, Auth and reCAPTCHA start after the first screen', () {
    final main = File('lib/main.dart').readAsStringSync();
    int at(String s) {
      final i = main.indexOf(s);
      expect(i, greaterThan(0), reason: s);
      return i;
    }

    expect(at('deferFirebaseBoot();'), lessThan(at('runApp(')));
    expect(at('holdAppCheckUntilStarted();'), lessThan(at('runApp(')));
    expect(at('runApp('), lessThan(at('await firstScreenShown();')));
    expect(
      at('await firstScreenShown();'),
      lessThan(
        at('primeFlutterFireAppCheckProvider(appCheckRecaptchaSiteKey)'),
      ),
    );
    // App Check must be active (keys primed) before initializeApp starts
    // Auth, or the saved user's accounts:lookup goes out without a token.
    expect(
      at('primeFlutterFireAppCheckProvider(appCheckRecaptchaSiteKey)'),
      lessThan(at('Firebase.initializeApp')),
    );
    expect(at('Firebase.initializeApp'), lessThan(at('startAppCheck(')));
    // Auth and App Check are released only once boot has started App Check.
    expect(at('await _bootFirebase('), lessThan(at('finishFirebaseBoot();')));
    expect(at('Future<void> _bootFirebase('), lessThan(at('startAppCheck(')));
    final providers = File('lib/providers.dart').readAsStringSync();
    final auth = providers.indexOf('final authUserProvider');
    expect(
      providers.indexOf('if (!firebaseIsReady) await firebaseReady;', auth),
      lessThan(providers.indexOf('ref.watch(firebaseAuthProvider)', auth)),
    );
    final signIn = File('lib/screens/sign_in_screen.dart').readAsStringSync();
    expect(
      'if (!firebaseIsReady) await firebaseReady;'.allMatches(signIn).length,
      4,
    );
  });
}
