import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/screens/workspace_picker_screen.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

Future<void> pickWorkspaceCurrency(WidgetTester tester, String code) async {
  await tester.tap(find.byKey(const ValueKey('workspace-currency')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.text(currencyLabel(currencyFor(code)!)).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() async {
    tzdata.initializeTimeZones();
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    installRecordingApi();
    markFirstSignInDone();
  });

  testWidgets('sign-in shows the Google button and records a failed popup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [firebaseAuthProvider.overrideWithValue(FakeAuth())],
        child: MaterialApp(
          builder: (context, child) => Material(
            type: MaterialType.transparency,
            child: child ?? const SizedBox.shrink(),
          ),
          home: const SignInScreen(),
        ),
      ),
    );
    expect(find.text(Copy.appName), findsOneWidget);
    expect(find.text(Copy.login), findsOneWidget);
    expect(find.text(Copy.signIn), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sign-in-google')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('sign-in-google')), findsOneWidget);
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets('onboarding creates a workspace through FunctionsApi', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    installRecordingApi(recording);

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: testProfile(platformAdmin: false, memberships: const []),
        child: const OnboardingScreen(),
      ),
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('workspace-name')))
          .textInputAction,
      TextInputAction.done,
    );
    await tester.enterText(
      find.byKey(const ValueKey('workspace-name')),
      'Paper',
    );
    await pickWorkspaceCurrency(tester, 'GBP');
    await tester.showKeyboard(find.byKey(const ValueKey('workspace-name')));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(recording.calls['create_workspace'], isNotEmpty);
  });

  testWidgets('onboarding shows an error when create fails', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi(throwsOn: {'create_workspace': 'nope'});
    installRecordingApi(recording);

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: testProfile(platformAdmin: false, memberships: const []),
        child: const OnboardingScreen(),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('workspace-name')),
      'Paper',
    );
    await pickWorkspaceCurrency(tester, 'GBP');
    await tester.tap(find.byKey(const ValueKey('create-workspace')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets(
    'gate shows the workspace picker when several memberships and no selection',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final profile = testProfile(
        platformAdmin: false,
        lastTenantId: null,
        memberships: [
          Membership(
            tenantId: 't1',
            name: 'Paper',
            role: 'admin',
            status: 'active',
            slug: 'paper',
          ),
          Membership(
            tenantId: 't2',
            name: 'Other',
            role: 'worker',
            status: 'active',
            slug: 'other',
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: [
            ...appOverrides(
              db: db,
              auth: auth,
              profile: profile,
              seedTenant: false,
            ),
            workspaceQuerySlugProvider.overrideWithValue(null),
          ],
          child: const BearableApp(),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byType(WorkspacePickerScreen), findsOneWidget);
      expect(find.text(Copy.pickWorkspaceTitle), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pick-workspace-t2')));
      await tester.pump();
      await tester.pump();
      expect(find.byType(WorkspacePickerScreen), findsNothing);
    },
  );

  testWidgets('gate skips the picker when the workspace query slug matches', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile(
      platformAdmin: false,
      memberships: [
        Membership(
          tenantId: 't1',
          name: 'Paper',
          role: 'admin',
          status: 'active',
          slug: 'paper',
        ),
        Membership(
          tenantId: 't2',
          name: 'Other',
          role: 'worker',
          status: 'active',
          slug: 'other',
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(
            db: db,
            auth: auth,
            profile: profile,
            seedTenant: false,
          ),
          workspaceQuerySlugProvider.overrideWithValue('other'),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(WorkspacePickerScreen), findsNothing);
    expect(find.text('Other'), findsWidgets);
  });

  testWidgets('gate reopens the remembered workspace instead of the picker', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile(
      platformAdmin: false,
      lastTenantId: 't2',
      memberships: [
        Membership(
          tenantId: 't1',
          name: 'Paper',
          role: 'admin',
          status: 'active',
          slug: 'paper',
        ),
        Membership(
          tenantId: 't2',
          name: 'Other',
          role: 'worker',
          status: 'active',
          slug: 'other',
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(
            db: db,
            auth: auth,
            profile: profile,
            seedTenant: false,
          ),
          workspaceQuerySlugProvider.overrideWithValue(null),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(WorkspacePickerScreen), findsNothing);
    expect(find.text('Other'), findsWidgets);
  });

  testWidgets('gate shows sign-in when there is no user', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    expect(find.text(Copy.signIn), findsOneWidget);
    expect(find.text('Time tracking, less grizzly than usual.'), findsNothing);
  });

  testWidgets('gate shows onboarding when the profile has no memberships', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          profile: testProfile(platformAdmin: false, memberships: const []),
        ),
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(Copy.waitingInvite), findsOneWidget);
    // The admin email line moved to the consent step; it is gone here.
    expect(find.byKey(const ValueKey('admin-email-note')), findsNothing);
    expect(find.textContaining('odd email'), findsNothing);
  });

  testWidgets('gate shows the shell for a member and for a platform admin', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth),
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.text(Copy.timesheetTab), findsOneWidget);
    expect(find.text(Copy.adminTab), findsOneWidget);
    expect(find.text(Copy.platformTab), findsOneWidget);
    expect(find.byKey(const ValueKey('admin-email-note')), findsNothing);
  });

  testWidgets(
    'an invitee who joined a workspace never sees the admin email note',
    (tester) async {
      ensureWideSurface(tester);
      final db = await seedWorkspace(role: 'worker');
      final auth = FakeAuth(user: FakeUser());
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: appOverrides(
            db: db,
            auth: auth,
            profile: testProfile(admin: false, platformAdmin: false),
          ),
          child: const BearableApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('onboarding')), findsNothing);
      expect(find.byKey(const ValueKey('admin-email-note')), findsNothing);
    },
  );

  testWidgets('gate shows an auth error', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(await seedWorkspace()),
          firebaseAuthProvider.overrideWithValue(FakeAuth()),
          authUserProvider.overrideWith((ref) async* {
            throw Exception('auth-down');
          }),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets('gate shows a session error', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(await seedWorkspace()),
          firebaseAuthProvider.overrideWithValue(FakeAuth(user: FakeUser())),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(FakeUser()),
          ),
          sessionProvider.overrideWith((ref) async* {
            throw Exception('session-down');
          }),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets('gate keeps the shell if the session listen fails after boot', (
    tester,
  ) async {
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: await seedWorkspace(),
          auth: FakeAuth(user: FakeUser()),
          extra: [
            sessionProvider.overrideWith((ref) async* {
              yield testProfile();
              throw Exception('listen-down');
            }),
          ],
        ),
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('shell-u1')), findsOneWidget);
    expect(find.text(Copy.error), findsNothing);
  });

  testWidgets('gate shows the shell for a platform admin with no memberships', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          profile: testProfile(memberships: const []),
        ),
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(Copy.platformTab), findsWidgets);
  });

  testWidgets('first sign-in step shows until the user continues', (
    tester,
  ) async {
    resetFirstSignInGate();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth),
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.firstSignInGateTitle), findsOneWidget);
    expect(find.text('Timesheet'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('first-signin-gate-accept')));
    // The shell keeps animating, so pump past the dialog close instead of settling.
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.pump(Motion.page);
    expect(find.text(Copy.firstSignInGateTitle), findsNothing);
  });
}
