import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  test('forced emulators expose query seeds and poll auth', () async {
    expect(useFirebaseEmulators, isTrue);
    expect(emulatorQuery('missing'), isNull);
    expect(emulatorQuery('  '), isNull);
    expect(emulatorQuery('d'), isNull);

    final auth = FakeAuth();
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [firebaseAuthProvider.overrideWithValue(auth)],
    );
    addTearDown(container.dispose);
    listenAlive(container, authUserProvider);
    expect(await container.read(authUserProvider.future), isNull);
    auth.emit(FakeUser());
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(container.read(authUserProvider).value?.uid, 'u1');
  }, skip: !useFirebaseEmulators);

  testWidgets(
    'emulator sign-in shows the email field and rejects a bare name',
    (tester) async {
      ensureWideSurface(tester);
      await tester.pumpWidget(
        const ProviderScope(
          retry: neverRetry,
          child: MaterialApp(home: SignInScreen()),
        ),
      );
      expect(find.byKey(const ValueKey('google-email')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('google-email')))
            .enableIMEPersonalizedLearning,
        isFalse,
      );
      expect(find.text(Copy.emulatorHint), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sign-in-google')));
      await tester.pump();
      expect(
        find.text('Enter the Google email the Auth emulator should use.'),
        findsOneWidget,
      );
    },
    skip: !useFirebaseEmulators,
  );

  testWidgets('emulator onboarding mounts without a workspace seed', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: testProfile(platformAdmin: false, memberships: const []),
        child: const OnboardingScreen(),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('workspace-name')), findsOneWidget);
  }, skip: !useFirebaseEmulators);
}
