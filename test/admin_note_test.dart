import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/widgets/admin_note_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  setUpAll(() => tzdata.initializeTimeZones());
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecordingApi recording;

  setUp(() {
    recording = RecordingApi();
    installRecordingApi(recording);
    markFirstSignInDone();
  });

  Future<void> pump(
    WidgetTester tester, {
    required bool admin,
    required bool serverSaysShow,
  }) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace(role: admin ? 'admin' : 'worker');
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(
            db: db,
            auth: auth,
            profile: testProfile(admin: admin, platformAdmin: false),
          ),
          adminNoteProvider.overrideWith((ref, id) async => serverSaysShow),
        ],
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  testWidgets('an invited admin gets it once as a 6s toast', (tester) async {
    await pump(tester, admin: true, serverSaysShow: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(Copy.invitedAdminNote), findsOneWidget);
    expect(kAdminNoteToastDuration, const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 3));
    expect(find.text(Copy.invitedAdminNote), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(Copy.invitedAdminNote), findsNothing);
  });

  testWidgets('asking marks it seen on the server', (tester) async {
    // Real provider: the call itself records the note as seen.
    ensureWideSurface(tester);
    final db = await seedWorkspace(role: 'admin');
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          profile: testProfile(admin: true, platformAdmin: false),
        ),
        child: const BearableApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(recording.calls['admin_note']!.first, {
      'tenantId': 't1',
      'markSeen': true,
    });
    await tester.pump(const Duration(seconds: 7));
  });

  testWidgets('not shown again once seen (server says no)', (tester) async {
    await pump(tester, admin: true, serverSaysShow: false);
    expect(find.text(Copy.invitedAdminNote), findsNothing);
  });

  testWidgets('owners never get it (server says no)', (tester) async {
    await pump(tester, admin: true, serverSaysShow: false);
    expect(find.text(Copy.invitedAdminNote), findsNothing);
  });

  testWidgets('workers never get it, even if the server said yes', (
    tester,
  ) async {
    await pump(tester, admin: false, serverSaysShow: true);
    expect(find.text(Copy.invitedAdminNote), findsNothing);
  });

  testWidgets('switching tenantId re-subscribes for the new workspace', (
    tester,
  ) async {
    var tenantId = 't1';
    late StateSetter rebuild;
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          adminNoteProvider.overrideWith((ref, id) async => id == 't2'),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return AdminNoteToast(
                  tenantId: tenantId,
                  child: const SizedBox.shrink(),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(Copy.invitedAdminNote), findsNothing);

    rebuild(() => tenantId = 't2');
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(Copy.invitedAdminNote), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
  });

  test('copy reads exactly as approved', () {
    expect(
      Copy.invitedAdminNote,
      'Admin, then. Projects, people and reports are under Admin. '
      'Try not to let it go to your head.',
    );
  });
}
