import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Future<void> _seedSeat(
  FakeFirebaseFirestore db, {
  required String tenantId,
  required String timezone,
}) {
  return db
      .collection('tenants')
      .doc(tenantId)
      .collection('members')
      .doc('u1')
      .set({
        'email': 'ada@paper.test',
        'displayName': 'Ada',
        'role': 'admin',
        'status': 'active',
        'assignedProjectIds': <String>[],
        'expectedMinutes': <String, int>{},
        'timezone': timezone,
      });
}

void main() {
  test('profile seat line is role, then timezone when known', () {
    expect(Copy.profileSeat(role: 'admin'), 'Admin');
    expect(
      Copy.profileSeat(role: 'worker', timezone: 'Australia/Sydney'),
      'Worker  ·  Australia/Sydney',
    );
  });

  testWidgets('profile is the account page', (tester) async {
    ensureWideSurface(tester);
    final db = FakeFirebaseFirestore();
    await _seedSeat(db, tenantId: 't1', timezone: 'UTC');
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile();
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: profile,
        child: ProfileScreen(profile: profile),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text(Copy.workspaces), findsOneWidget);
    expect(find.text('Paper'), findsOneWidget);
    expect(find.text('Admin  ·  UTC'), findsOneWidget);
    expect(find.text(Copy.signOut), findsOneWidget);
    expect(find.text(Copy.createAnotherWorkspace), findsOneWidget);
    expect(find.text(Copy.leaveWorkspace), findsOneWidget);
    expect(find.text(Copy.deleteAccount), findsOneWidget);
    expect(find.text('Badges'), findsNothing);
    expect(find.text('Show badges'), findsNothing);
  });

  testWidgets('profile keeps workspace names if seat reads fail', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = FakeFirebaseFirestore();
    await _seedSeat(db, tenantId: 't1', timezone: 'UTC');
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile();
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: profile,
        extra: [
          profileWorkspaceSeatsProvider.overrideWith(
            (ref) =>
                Future<List<ProfileWorkspaceSeat>>.error(Exception('offline')),
          ),
        ],
        child: ProfileScreen(profile: profile),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paper'), findsOneWidget);
    expect(find.text(Copy.error), findsNothing);
  });

  testWidgets('profile lists each workspace with its role and timezone', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = FakeFirebaseFirestore();
    await _seedSeat(db, tenantId: 't1', timezone: 'UTC');
    await _seedSeat(db, tenantId: 't2', timezone: 'Australia/Sydney');
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile(
      memberships: [
        Membership(
          tenantId: 't1',
          name: 'Paper',
          role: 'admin',
          status: 'active',
        ),
        Membership(
          tenantId: 't2',
          name: 'Ink',
          role: 'worker',
          status: 'active',
        ),
      ],
    );
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: profile,
        child: ProfileScreen(profile: profile),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paper'), findsOneWidget);
    expect(find.text('Admin  ·  UTC'), findsOneWidget);
    expect(find.text('Ink'), findsOneWidget);
    expect(find.text('Worker  ·  Australia/Sydney'), findsOneWidget);
  });

  testWidgets('profile with no seats says none as yet', (tester) async {
    ensureWideSurface(tester);
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile(memberships: const []);
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: profile,
        child: ProfileScreen(profile: profile),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(Copy.workspaces), findsOneWidget);
    expect(find.text(Copy.noneYet), findsOneWidget);
  });
}
