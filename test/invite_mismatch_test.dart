import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

UserProfile _profile({
  required bool mismatch,
  List<Membership> memberships = const [],
}) => UserProfile(
  uid: 'u1',
  email: 'ada@paper.test',
  displayName: 'Ada',
  lastTenantId: memberships.isEmpty ? null : memberships.first.tenantId,
  memberships: memberships,
  platformAdmin: false,
  inviteMismatch: mismatch,
);

final _paper = Membership(
  tenantId: 't1',
  name: 'Paper',
  role: 'worker',
  status: 'active',
  slug: 'paper',
);

void main() {
  setUpAll(() => tzdata.initializeTimeZones());
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    installRecordingApi();
    markFirstSignInDone();
  });

  Future<void> pumpGate(
    WidgetTester tester, {
    required UserProfile profile,
    String? slug,
  }) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace(role: 'worker');
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(db: db, auth: auth, profile: profile),
          workspaceQuerySlugProvider.overrideWithValue(slug),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('invite link with the wrong email shows the mismatch screen', (
    tester,
  ) async {
    await pumpGate(tester, profile: _profile(mismatch: true), slug: 'paper');
    expect(find.byKey(const ValueKey('invite-mismatch')), findsOneWidget);
    expect(find.text(Copy.inviteMismatch), findsOneWidget);
    expect(find.text(Copy.useAnotherAccount), findsOneWidget);
    expect(find.byKey(const ValueKey('create-workspace')), findsNothing);
    // The invited address is never shown, not even masked.
    expect(find.textContaining('@'), findsNothing);
  });

  testWidgets('Start my own workspace instead opens Create workspace', (
    tester,
  ) async {
    await pumpGate(tester, profile: _profile(mismatch: true), slug: 'paper');
    await tester.tap(find.byKey(const ValueKey('invite-mismatch-own')));
    await tester.pump();
    expect(find.byKey(const ValueKey('create-workspace')), findsOneWidget);
  });

  testWidgets('Use another account signs out', (tester) async {
    final db = await seedWorkspace(role: 'worker');
    final auth = FakeAuth(user: FakeUser());
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(
            db: db,
            auth: auth,
            profile: _profile(mismatch: true),
          ),
          workspaceQuerySlugProvider.overrideWithValue('paper'),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byKey(const ValueKey('invite-mismatch-switch')));
    await tester.pump();
    expect(auth.currentUser, isNull);
  });

  testWidgets('a matching invite with a slug goes straight in', (tester) async {
    await pumpGate(
      tester,
      profile: _profile(mismatch: false, memberships: [_paper]),
      slug: 'paper',
    );
    expect(find.byKey(const ValueKey('invite-mismatch')), findsNothing);
    expect(find.byKey(const ValueKey('create-workspace')), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
  });

  testWidgets('no slug and no workspaces still shows Create workspace', (
    tester,
  ) async {
    await pumpGate(tester, profile: _profile(mismatch: false));
    expect(find.byKey(const ValueKey('invite-mismatch')), findsNothing);
    expect(find.byKey(const ValueKey('create-workspace')), findsOneWidget);
  });

  testWidgets('someone with workspaces and a foreign slug is unaffected', (
    tester,
  ) async {
    await pumpGate(
      tester,
      profile: _profile(mismatch: false, memberships: [_paper]),
      slug: 'elsewhere',
    );
    expect(find.byKey(const ValueKey('invite-mismatch')), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
  });

  test('session sends the slug and reads inviteMismatch', () async {
    final recording = RecordingApi(
      startSession: const {
        'uid': 'u1',
        'email': 'bo@else.test',
        'displayName': 'Bo',
        'platformAdmin': false,
        'memberships': <Object?>[],
        'inviteMismatch': true,
      },
    );
    FunctionsApi.instance = recording.api;
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(FakeFirebaseFirestore()),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith((ref) => Stream.value(auth.currentUser)),
        workspaceQuerySlugProvider.overrideWithValue('paper'),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(sessionProvider, (_, _) {});
    addTearDown(sub.close);
    final profile = await container.read(sessionProvider.future);
    expect(profile?.inviteMismatch, isTrue);
    expect(recording.calls['start_session']!.single, {
      'workspaceSlug': 'paper',
    });
  });
}
