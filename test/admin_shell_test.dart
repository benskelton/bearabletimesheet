import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/profile_screen.dart';
import 'package:bearabletimesheet/screens/shell.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/screens/superadmin_screen.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  tzdata.initializeTimeZones();

  Future<void> settleInvite(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(Motion.page);
  }

  Future<void> openAccountMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip(Copy.profileHint));
    await tester.pump();
    await tester.pump(Motion.short);
  }

  Future<void> openProfileScreen(WidgetTester tester) async {
    await openAccountMenu(tester);
    await tester.tap(find.widgetWithText(MenuItemButton, Copy.profile));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(ProfileScreen).evaluate().isNotEmpty) break;
    }
    expect(find.byType(ProfileScreen), findsOneWidget);
  }

  Future<void> pumpAdmin(
    WidgetTester tester, {
    required FakeFirebaseFirestore db,
    required FakeAuth auth,
    MemoryRepo? repo,
  }) async {
    ensureWideSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth, repo: repo),
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Map<String, dynamic> platformTenantsPayload() => {
    'tenants': [
      {
        'id': 't1',
        'name': 'Paper',
        'status': 'active',
        'adminEmails': ['ada@paper.test'],
        'activePeople': 4,
      },
      {
        'id': 't2',
        'name': 'Other',
        'status': 'suspended',
        'adminEmails': ['erin@paper.test'],
        'activePeople': 1,
      },
    ],
  };

  TextButton rowButton(WidgetTester tester, String label, int index) {
    return tester.widget<TextButton>(
      find.widgetWithText(TextButton, label).at(index),
    );
  }

  testWidgets(
    'rates: invite carries them, members save them, bad ones refused',
    (tester) async {
      final db = await seedWorkspace();
      await db.doc('tenants/t1/memberRates/u1').set({
        'billingRateCents': 9500,
        'payRateCents': null,
      });
      final auth = FakeAuth(user: FakeUser());
      final recording = RecordingApi();
      FunctionsApi.instance = recording.api;
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );
      await pumpAdmin(
        tester,
        db: db,
        auth: auth,
        repo: MemoryRepo(db: db, members: [testMember()]),
      );
      await tester.pump();
      // Seeded from the admin-only doc.
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('rates-u1-billing')))
            .controller!
            .text,
        '95',
      );
      await tester.enterText(
        find.byKey(const ValueKey('invite-email')),
        'new@paper.test',
      );
      await tester.enterText(
        find.byKey(const ValueKey('invite-rates-billing')),
        '1.234',
      );
      await tester.tap(find.byKey(const ValueKey('invite-member')));
      await tester.pump();
      expect(find.text(Copy.rateInvalid), findsOneWidget);
      expect(recording.calls['invite_member'], isNull);
      await tester.enterText(
        find.byKey(const ValueKey('invite-rates-billing')),
        '120.50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('invite-rates-pay')),
        '40',
      );
      await tester.tap(find.byKey(const ValueKey('invite-member')));
      await tester.pump();
      await tester.pump();
      final invite = recording.calls['invite_member']!.last!;
      expect(invite['billingRate'], 120.5);
      expect(invite['payRate'], 40);

      await tester.enterText(
        find.byKey(const ValueKey('rates-u1-pay')),
        '35.25',
      );
      await tester.tap(find.byKey(const ValueKey('rates-save-u1')));
      await tester.pump();
      await tester.pump();
      final saved = recording.calls['set_member_rates']!.last!;
      expect(saved['uid'], 'u1');
      expect(saved['billingRate'], 95);
      expect(saved['payRate'], 35.25);
    },
  );

  testWidgets('reports show Billing and Pay once a rate exists', (
    tester,
  ) async {
    final db = await seedWorkspace(includeTodayEntry: true);
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final repo = MemoryRepo(
      db: db,
      projects: [Project(id: 'p1', name: 'Core', active: true, billable: true)],
    );
    repo.tenantRange.add(testEntry(minutes: 90));
    await pumpAdmin(tester, db: db, auth: auth, repo: repo);
    await tester.tap(find.text('Reports'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.reportBilling), findsNothing);
    await db.doc('tenants/t1/memberRates/u1').set({
      'billingRateCents': 8000,
      'payRateCents': 3000,
    });
    await tester.pump();
    await tester.pump();
    expect(find.text(Copy.reportBilling), findsOneWidget);
    expect(find.text(Copy.reportPay), findsOneWidget);
    // 1:30 at 80 and 30.
    expect(find.text('120.00'), findsOneWidget);
    expect(find.text('45.00'), findsOneWidget);
  });

  testWidgets('projects row with Billable fits a 390px phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        projects: [
          Project(
            id: 'p1',
            name: 'A rather long project name for a phone',
            active: true,
            billable: true,
          ),
        ],
      ),
    );
    await tester.tap(find.text('Projects'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('project-billable-p1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin people pane invites, toggles role, and edits hours', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [
          testMember(),
          TenantMember(
            uid: 'u2',
            email: 'bev@paper.test',
            displayName: 'Bev',
            role: 'admin',
            status: 'active',
            assignedProjectIds: const ['p1'],
            expectedMinutes: const {},
            timezone: 'UTC',
          ),
        ],
      ),
    );
    expect(find.text('ada@paper.test'), findsOneWidget);
    expect(find.text(Copy.inviteCaption), findsOneWidget);
    expect(find.text(Copy.assignProjects), findsOneWidget);
    expect(find.text('admin · active · UTC'), findsNothing);
    expect(find.text('admin · active'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'new@paper.test',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('invite-email')))
          .textInputAction,
      TextInputAction.done,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('invite-email')))
          .enableIMEPersonalizedLearning,
      isFalse,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('invite-email')))
          .autocorrect,
      isFalse,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('invite-email')))
          .autofillHints,
      [AutofillHints.email],
    );
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('invite-project-Core')))
          .selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await settleInvite(tester);
    expect(find.text(Copy.inviteSent), findsOneWidget);
    expect(recording.calls['invite_member'], isNotEmpty);
    expect(recording.calls['invite_member']!.first!['role'], 'worker');
    expect(recording.calls['invite_member']!.first!['assignedProjectIds'], [
      'p1',
    ]);
    expect(
      recording.calls['invite_member']!.first!['expectedMinutes'],
      kDefaultExpectedMinutes,
    );

    await tester.tap(find.byKey(const ValueKey('role-u1')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('status-u2')));
    await tester.tap(find.byKey(const ValueKey('status-u2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(recording.calls['set_member_status'], isNotEmpty);

    await tester.tap(find.widgetWithText(FilterChip, 'Core').last);
    await tester.pump();
    expect(recording.calls['set_assignments'], isNotEmpty);

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('invite-role')),
        matching: find.text('Admin'),
      ),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'cai@paper.test',
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await settleInvite(tester);
    expect(recording.calls['invite_member']!.last!['role'], 'admin');

    await tester.tap(find.byKey(const ValueKey('hours-toggle-u1')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('hours-u1-mon')), '7');
    await tester.tap(find.text('Save Hours').first);
    await tester.pump();
    expect(recording.calls['set_expected_hours'], isNotEmpty);

    await tester.tap(find.byKey(const ValueKey('timezone-u1')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.timezoneHint), findsOneWidget);
    expect(find.textContaining('Pacific/'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('member-timezone')),
      'Manila',
    );
    await tester.pumpAndSettle();
    // Enter must take the filtered match, not the prior UTC selection.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(
      (await db
              .collection('tenants')
              .doc('t1')
              .collection('members')
              .doc('u1')
              .get())
          .data()?['timezone'],
      'Asia/Manila',
    );
  });

  testWidgets(
    'last active admin cannot be demoted or deactivated from the people pane',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final recording = RecordingApi();
      FunctionsApi.instance = recording.api;
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );

      await pumpAdmin(tester, db: db, auth: auth);

      expect(find.text(Copy.soleAdmin), findsOneWidget);
      expect(tester.widget(find.byKey(const ValueKey('role-u1'))), isA<Text>());
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('status-u1')))
            .onPressed,
        isNull,
      );
      expect(find.byTooltip(Copy.lastAdminStay), findsOneWidget);

      expect(
        tester
            .widget<SegmentedButton<String>>(
              find.byKey(const ValueKey('role-u2')),
            )
            .onSelectionChanged,
        isNotNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('status-u2')))
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(const ValueKey('role-u1')));
      await tester.tap(find.byKey(const ValueKey('status-u1')));
      await tester.pump();
      expect(recording.calls['set_member_role'], isNull);
      expect(recording.calls['set_member_status'], isNull);

      await tester.tap(find.byKey(const ValueKey('status-u2')));
      await tester.pump();
      expect(recording.calls['set_member_status'], isNotEmpty);
    },
  );

  test('status lock prefers last admin, then self', () {
    expect(
      statusActionHint(lastActiveAdmin: true, isSelf: true),
      Copy.lastAdminStay,
    );
    expect(
      statusActionHint(lastActiveAdmin: false, isSelf: true),
      Copy.selfStay,
    );
    expect(statusActionHint(lastActiveAdmin: false, isSelf: false), isNull);
  });

  testWidgets('cannot deactivate yourself from the people pane', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [
          testMember(),
          TenantMember(
            uid: 'u2',
            email: 'bev@paper.test',
            displayName: 'Bev',
            role: 'admin',
            status: 'active',
            assignedProjectIds: const ['p1'],
            expectedMinutes: const {},
            timezone: 'UTC',
          ),
        ],
      ),
    );

    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('status-u1')))
          .onPressed,
      isNull,
    );
    expect(find.byTooltip(Copy.selfStay), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('status-u2')))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey('status-u1')));
    await tester.pump();
    expect(recording.calls['set_member_status'], isNull);

    await tester.tap(find.byKey(const ValueKey('status-u2')));
    await tester.pump();
    expect(recording.calls['set_member_status'], isNotEmpty);
  });

  testWidgets('desktop admin fields stay shorter than the page', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpAdmin(tester, db: db, auth: auth);
    expect(
      tester.getSize(find.byKey(const ValueKey('invite-email'))).width,
      320,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('people-email-filter'))).width,
      320,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('people-email-filter')))
          .enableIMEPersonalizedLearning,
      isFalse,
    );
    await tester.tap(find.text('Projects'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(
      tester.getSize(find.byKey(const ValueKey('project-name'))).width,
      FieldWidth.adminName,
    );
    await tester.tap(find.text('Reports'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.reportLast7Days), findsOneWidget);
    await tester.tap(find.text(Copy.reportChooseDates));
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('report-start'))).width,
      168,
    );
    await tester.tap(find.byKey(const ValueKey('report-start')));
    await tester.pump();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    expect(find.byType(DatePickerDialog), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(CalendarDatePicker), findsNothing);
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(
      tester.getSize(find.byKey(const ValueKey('unlock-date'))).width,
      168,
    );
    await tester.tap(find.byKey(const ValueKey('unlock-date')));
    await tester.pump();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(CalendarDatePicker), findsNothing);
    await tester.tap(find.byKey(const ValueKey('unlock-date')));
    await tester.pump();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    // Outside click (tap the Unlock caption) closes the picker.
    await tester.tap(find.text(Copy.unlockCaption));
    await tester.pump();
    expect(find.byType(CalendarDatePicker), findsNothing);
  });

  testWidgets(
    'invite form: one label column, fields aligned, actions on their own row',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      await pumpAdmin(tester, db: db, auth: auth);

      final caption = tester.getCenter(find.text(Copy.inviteCaption));
      final email = tester.getCenter(
        find.byKey(const ValueKey('invite-email')),
      );
      final role = tester.getCenter(find.byKey(const ValueKey('invite-role')));
      expect(caption.dx, lessThan(email.dx));
      expect(email.dx, lessThan(role.dx));
      expect((caption.dy - email.dy).abs(), lessThan(24));
      expect((email.dy - role.dy).abs(), lessThan(24));

      final chip = tester.getRect(
        find.byKey(const ValueKey('invite-project-Core')),
      );
      final invite = tester.getRect(
        find.byKey(const ValueKey('invite-member')),
      );
      // Actions: own row below the chips, right of everything.
      expect(invite.top, greaterThan(chip.bottom));
      expect(invite.right, greaterThan(chip.right));
      // Labels share a left edge; fields start at the same x.
      final labels = [
        Copy.inviteCaption,
        Copy.expectedWeekdayHours,
        Copy.inviteRates,
        Copy.assignProjects,
      ].map((t) => tester.getTopLeft(find.text(t)).dx);
      expect(labels.toSet(), hasLength(1));
      final emailLeft = tester
          .getTopLeft(find.byKey(const ValueKey('invite-email')))
          .dx;
      final monLeft = tester
          .getTopLeft(find.byKey(const ValueKey('invite-hours-mon')))
          .dx;
      final billingLeft = tester
          .getTopLeft(find.byKey(const ValueKey('invite-rates-billing')))
          .dx;
      expect((emailLeft - monLeft).abs(), lessThan(1));
      expect((emailLeft - billingLeft).abs(), lessThan(1));
      expect((chip.left - emailLeft).abs(), lessThan(1));
      expect(find.text(Copy.inviteEmail), findsOneWidget);

      final hours = tester.getCenter(
        find.byKey(const ValueKey('invite-hours-mon')),
      );
      expect(hours.dy, greaterThan(email.dy + 8));
      expect(
        tester.getCenter(find.text(Copy.assignProjects)).dy,
        greaterThan(hours.dy),
      );
      expect(find.byKey(const ValueKey('invite-hours-sun')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('invite-hours-mon'))).width,
        40,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('invite-hours-mon')),
          matching: find.text('M'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('invite-hours-wed')),
          matching: find.text('W'),
        ),
        findsOneWidget,
      );
      expect(find.text('Save Hours'), findsNothing);
      expect(find.byKey(const ValueKey('hours-u1-mon')), findsNothing);
    },
  );

  testWidgets('same as last copies the previous person and focuses email', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hours = Map<String, int>.from(kDefaultExpectedMinutes)..['mon'] = 420;
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [
          testMember(assignedProjectIds: const ['p1', 'p2']),
          TenantMember(
            uid: 'u2',
            email: 'bev@paper.test',
            displayName: 'Bev',
            role: 'worker',
            status: 'active',
            assignedProjectIds: const ['p2'],
            expectedMinutes: hours,
            timezone: 'UTC',
          ),
        ],
        projects: [
          Project(id: 'p1', name: 'Core', active: true),
          Project(id: 'p2', name: 'Side', active: true),
        ],
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'draft@paper.test',
    );
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('invite-project-Core')))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('invite-project-Side')))
          .selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('same-as-last')));
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('invite-project-Side')))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('invite-project-Core')))
          .selected,
      isFalse,
    );
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('invite-hours-mon')))
          .initialValue,
      '7',
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('invite-hours-mon')),
              matching: find.byType(TextField),
            ),
          )
          .keyboardType,
      const TextInputType.numberWithOptions(decimal: true),
    );
    final email = tester.widget<TextField>(
      find.byKey(const ValueKey('invite-email')),
    );
    expect(email.controller?.text, isEmpty);
    expect(email.focusNode?.hasFocus, isTrue);
  });

  testWidgets('member hours stay collapsed until shown', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await pumpAdmin(tester, db: db, auth: auth);
    expect(find.byTooltip(Copy.showHours), findsWidgets);
    expect(find.byKey(const ValueKey('hours-u1-mon')), findsNothing);
    expect(find.byKey(const ValueKey('hours-preview-u1')), findsNothing);
    expect(find.text('8 · 8 · 8 · 8 · 8 · 0 · 0'), findsNothing);

    final core = find.descendant(
      of: find.byKey(const ValueKey('u1')),
      matching: find.widgetWithText(FilterChip, 'Core'),
    );
    expect(core, findsOneWidget);
    expect(
      (tester.getCenter(core).dy -
              tester.getCenter(find.text('ada@paper.test')).dy)
          .abs(),
      lessThan(24),
    );

    final email = tester.getCenter(find.text('ada@paper.test'));
    expect(
      (tester.getCenter(find.byKey(const ValueKey('role-u1'))).dy - email.dy)
          .abs(),
      lessThan(24),
    );
    expect(
      (tester.getCenter(find.byKey(const ValueKey('status-u1'))).dy - email.dy)
          .abs(),
      lessThan(24),
    );
    expect(
      (tester.getCenter(find.byKey(const ValueKey('timezone-u1'))).dy -
              email.dy)
          .abs(),
      lessThan(24),
    );
    expect(
      (tester.getCenter(find.byKey(const ValueKey('hours-toggle-u1'))).dy -
              email.dy)
          .abs(),
      lessThan(24),
    );
    expect(
      tester.getCenter(find.byKey(const ValueKey('timezone-u1'))).dx,
      lessThan(
        tester.getCenter(find.byKey(const ValueKey('hours-toggle-u1'))).dx,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('hours-toggle-u1')));
    await tester.pump();
    expect(find.byTooltip(Copy.hideHours), findsOneWidget);
    expect(find.byKey(const ValueKey('hours-u1-mon')), findsOneWidget);
    expect(find.text('Save Hours'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hours-toggle-u1')));
    await tester.pump();
    expect(find.byKey(const ValueKey('hours-u1-mon')), findsNothing);
    expect(recording.calls['set_expected_hours'], isNull);
  });

  testWidgets('invite sends the hours row and does not offer Save hours', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await pumpAdmin(tester, db: db, auth: auth);
    await tester.enterText(find.byKey(const ValueKey('invite-hours-fri')), '6');
    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'new@paper.test',
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await settleInvite(tester);
    expect(recording.calls['set_expected_hours'], isNull);
    final hours =
        recording.calls['invite_member']!.first!['expectedMinutes'] as Map;
    expect(hours['fri'], 360);
    expect(hours['mon'], 480);
    expect(hours['sat'], 0);
  });

  testWidgets('admin people pane shows invite errors', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = RecordingApi(throwsOn: {'invite_member': 'nope'})
        .api;
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    await pumpAdmin(tester, db: db, auth: auth);
    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'new@paper.test',
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await settleInvite(tester);
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets('invite and reactivate do not gate on seat count', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await pumpAdmin(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      repo: MemoryRepo(
        db: db,
        members: [
          testMember(),
          testMember(
            uid: 'u2',
            email: 'bev@paper.test',
            role: 'worker',
            status: 'deactivated',
          ),
        ],
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'new@paper.test',
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await settleInvite(tester);
    expect(find.text('Still free.'), findsNothing);
    expect(find.text('A quiet word.'), findsNothing);
    expect(
      recording.calls['invite_member']!.single!['email'],
      'new@paper.test',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('status-u2')));
    await tester.tap(find.byKey(const ValueKey('status-u2')));
    await settleInvite(tester);
    expect(find.text('A quiet word.'), findsNothing);
    expect(recording.calls['set_member_status']!.single!['status'], 'active');
    expect(recording.calls['set_member_status']!.single!['uid'], 'u2');
  });

  testWidgets('admin projects pane adds a project and category', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpAdmin(tester, db: db, auth: auth, repo: repo);
    await tester.tap(find.text('Projects'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.pump();
    expect(find.text('Add Project'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('project-name')))
          .textInputAction,
      TextInputAction.done,
    );
    await tester.enterText(
      find.byKey(const ValueKey('project-name')),
      'Ledger',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(repo.created, contains('Ledger'));

    await tester.enterText(find.byKey(const ValueKey('project-name')), '  ');
    await tester.tap(find.text('Add Project'));
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey('category-name')).first,
      'Meet',
    );
    // Add lights up once the name is checked, a frame after typing.
    await tester.pump();
    await tester.tap(find.byTooltip(Copy.addCategory).first);
    await tester.pump();
    expect(repo.created, contains('Meet'));

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(repo.created.any((c) => c.startsWith('billable:')), isTrue);
    await tester.tap(find.byType(Switch).at(1));
    await tester.pump();
    expect(repo.created.any((c) => c.startsWith('project:')), isTrue);
    await tester.tap(find.byType(Switch).at(2));
    await tester.pump();
    expect(repo.created.any((c) => c.startsWith('category:')), isTrue);
  });

  test('categories start closed only when the project list is long', () {
    expect(shouldCollapseProjectLists(projectCount: 12), isFalse);
    expect(shouldCollapseProjectLists(projectCount: 13), isTrue);
  });

  testWidgets('admin projects pane refuses similar names in scope', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpAdmin(tester, db: db, auth: auth, repo: repo);
    await tester.tap(find.text('Projects'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.pump();

    final projectField = find.byKey(const ValueKey('project-name'));
    bool addEnabled() =>
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('add-project')))
            .onPressed !=
        null;
    bool focused(Finder f) =>
        tester.widget<TextField>(f).focusNode?.hasFocus ?? false;

    // Respelt with case, spaces and punctuation: still Core.
    await tester.enterText(projectField, '  c-O r e! ');
    await tester.pump();
    expect(find.text(Copy.alreadyGot('Core')), findsOneWidget);
    expect(addEnabled(), isFalse);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(repo.created, isEmpty);
    expect(focused(projectField), isTrue);

    // Archived projects count too.
    await tester.enterText(projectField, 'IDLE');
    await tester.pump();
    expect(find.text(Copy.alreadyGot('Idle')), findsOneWidget);

    // Nothing left after normalising: not a name.
    await tester.enterText(projectField, '!?  --');
    await tester.pump();
    expect(find.text(Copy.nameNeedsLetters), findsOneWidget);
    expect(addEnabled(), isFalse);

    await tester.enterText(projectField, 'Ledger');
    await tester.pump();
    expect(find.text(Copy.alreadyGot('Core')), findsNothing);
    expect(find.text(Copy.nameNeedsLetters), findsNothing);
    expect(addEnabled(), isTrue);
    await tester.tap(find.byKey(const ValueKey('add-project')));
    await tester.pump();
    expect(repo.created, ['Ledger']);

    // Categories: within their own project.
    final categoryField = find.byKey(const ValueKey('category-name')).first;
    await tester.enterText(categoryField, 'BUILD.');
    await tester.pump();
    expect(find.text(Copy.alreadyGot('Build')), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(repo.created, ['Ledger']);
    expect(focused(categoryField), isTrue);
    await tester.enterText(categoryField, 'Review');
    await tester.pump();
    await tester.tap(find.byTooltip(Copy.addCategory).first);
    await tester.pump();
    expect(repo.created, ['Ledger', 'Review']);
  });

  test('people directory matches email fragments', () {
    final people = [
      testMember(),
      TenantMember(
        uid: 'u2',
        email: 'bev@paper.test',
        displayName: 'Bev',
        role: 'worker',
        status: 'active',
        assignedProjectIds: const [],
        expectedMinutes: const {},
        timezone: 'UTC',
      ),
    ];
    expect(membersMatchingEmail(people, '').map((m) => m.uid), ['u1', 'u2']);
    expect(membersMatchingEmail(people, '  BEV  ').single.uid, 'u2');
    expect(membersMatchingEmail(people, '@paper'), hasLength(2));
    expect(membersMatchingEmail(people, 'zzz'), isEmpty);
  });

  test('invite conflict refuses members and pending invites', () {
    final pending = TenantInvite(
      id: 'inv1',
      email: 'new@paper.test',
      role: 'worker',
      status: 'pending',
      assignedProjectIds: const [],
      expectedMinutes: const {},
    );
    expect(
      inviteConflict(
        email: 'ada@paper.test',
        members: [testMember()],
        invites: const [],
      ),
      Copy.alreadyMember,
    );
    expect(
      inviteConflict(
        email: 'gone@paper.test',
        members: [testMember(email: 'gone@paper.test', status: 'deactivated')],
        invites: const [],
      ),
      Copy.reactivateInstead,
    );
    expect(
      inviteConflict(
        email: 'new@paper.test',
        members: const [],
        invites: [pending],
      ),
      Copy.alreadyInvited,
    );
    expect(
      inviteConflict(
        email: 'fresh@paper.test',
        members: [testMember()],
        invites: [pending],
      ),
      isNull,
    );
    expect(
      inviteConflict(
        email: 'old@paper.test',
        members: const [],
        invites: [
          TenantInvite(
            id: 'old',
            email: 'old@paper.test',
            role: 'worker',
            status: 'pending',
            assignedProjectIds: const [],
            expectedMinutes: const {},
            createdAt: DateTime.utc(2020, 1, 1),
          ),
        ],
      ),
      isNull,
    );
    expect(
      inviteConflict(email: '', members: const [], invites: const []),
      Copy.linkEmailNeeded,
    );
    expect(
      inviteConflict(
        email: 'not-an-email',
        members: const [],
        invites: const [],
      ),
      Copy.linkEmailNeeded,
    );
  });

  testWidgets('admin people pane lists pending invites below members', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [testMember()],
        invites: [
          TenantInvite(
            id: 'inv-new',
            email: 'new@paper.test',
            role: 'worker',
            status: 'pending',
            assignedProjectIds: const ['p1'],
            expectedMinutes: const {},
          ),
        ],
      ),
    );
    expect(find.text('ada@paper.test'), findsOneWidget);
    expect(find.text('new@paper.test'), findsOneWidget);
    expect(find.text(Copy.invited), findsOneWidget);
    expect(find.byKey(const ValueKey('invite-status-inv-new')), findsOneWidget);

    final memberY = tester.getTopLeft(find.text('ada@paper.test')).dy;
    final inviteY = tester.getTopLeft(find.text('new@paper.test')).dy;
    expect(inviteY, greaterThan(memberY));
  });

  testWidgets('an invite past 30 days shows Expired and can be resent', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final now = DateTime.now().toUtc();
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [testMember()],
        invites: [
          TenantInvite(
            id: 'inv-old',
            email: 'old@paper.test',
            role: 'worker',
            status: 'pending',
            assignedProjectIds: const [],
            expectedMinutes: const {},
            createdAt: now.subtract(const Duration(days: 31)),
          ),
          TenantInvite(
            id: 'inv-fresh',
            email: 'fresh@paper.test',
            role: 'worker',
            status: 'pending',
            assignedProjectIds: const [],
            expectedMinutes: const {},
            createdAt: now.subtract(const Duration(days: 2)),
          ),
        ],
      ),
    );
    final oldStatus = find.byKey(const ValueKey('invite-status-inv-old'));
    expect(tester.widget<Text>(oldStatus).data, Copy.inviteExpired);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('invite-status-inv-fresh')))
          .data,
      Copy.invited,
    );
    final again = find.byKey(const ValueKey('invite-again-inv-old'));
    expect(again, findsOneWidget);
    await tester.ensureVisible(again);
    await tester.tap(again);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      recording.calls['resend_invite']?.single?['email'],
      'old@paper.test',
    );
  });

  test(
    'invite expiry: 30 days, legacy never lapses, accepted never lapses',
    () {
      final now = DateTime.utc(2026, 10, 11);
      TenantInvite make({String status = 'pending', DateTime? createdAt}) =>
          TenantInvite(
            id: 'i',
            email: 'a@b.c',
            role: 'worker',
            status: status,
            assignedProjectIds: const [],
            expectedMinutes: const {},
            createdAt: createdAt,
          );
      expect(
        make(createdAt: DateTime.utc(2026, 9, 12)).isExpired(now),
        isFalse,
      );
      expect(make(createdAt: DateTime.utc(2026, 9, 10)).isExpired(now), isTrue);
      expect(make().isExpired(now), isFalse);
      expect(
        make(status: 'accepted', createdAt: DateTime.utc(2025)).isExpired(now),
        isFalse,
      );
    },
  );

  testWidgets('invite again resends the pending invite email', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [testMember()],
        invites: [
          TenantInvite(
            id: 'inv-new',
            email: 'new@paper.test',
            role: 'worker',
            status: 'pending',
            assignedProjectIds: const [],
            expectedMinutes: const {},
          ),
        ],
      ),
    );
    expect(find.text(Copy.inviteAgain), findsOneWidget);
    expect(find.byKey(const ValueKey('invite-again-inv-new')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('invite-again-inv-new')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(recording.calls['resend_invite'], isNotNull);
    expect(recording.calls['resend_invite']!.single!['tenantId'], 't1');
    expect(
      recording.calls['resend_invite']!.single!['email'],
      'new@paper.test',
    );
    expect(recording.calls['invite_member'], isNull);
    expect(find.text(Copy.inviteSent), findsOneWidget);
  });

  testWidgets('invite again says when the email did not send', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'resend_invite') return {'emailSent': false};
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        invites: [
          TenantInvite(
            id: 'inv-new',
            email: 'new@paper.test',
            role: 'worker',
            status: 'pending',
            assignedProjectIds: const [],
            expectedMinutes: const {},
          ),
        ],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('invite-again-inv-new')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text(Copy.inviteSavedNoEmail), findsOneWidget);
    expect(find.text(Copy.inviteSent), findsNothing);
  });

  testWidgets(
    'admin people pane refuses inviting an existing or invited address',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final recording = RecordingApi();
      FunctionsApi.instance = recording.api;
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );
      await pumpAdmin(
        tester,
        db: db,
        auth: auth,
        repo: MemoryRepo(
          db: db,
          members: [testMember()],
          invites: [
            TenantInvite(
              id: 'inv-new',
              email: 'new@paper.test',
              role: 'worker',
              status: 'pending',
              assignedProjectIds: const [],
              expectedMinutes: const {},
            ),
          ],
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey('invite-email')),
        'ada@paper.test',
      );
      await tester.tap(find.byKey(const ValueKey('invite-member')));
      await tester.pump();
      expect(find.text(Copy.alreadyMember), findsOneWidget);
      expect(recording.calls['invite_member'], isNull);

      await tester.enterText(
        find.byKey(const ValueKey('invite-email')),
        'new@paper.test',
      );
      await tester.tap(find.byKey(const ValueKey('invite-member')));
      await tester.pump();
      expect(find.text(Copy.alreadyInvited), findsOneWidget);
      expect(recording.calls['invite_member'], isNull);
    },
  );

  test('same as last prefers the session invite, else another member', () {
    final bev = TenantMember(
      uid: 'u2',
      email: 'bev@paper.test',
      displayName: 'Bev',
      role: 'worker',
      status: 'active',
      assignedProjectIds: const ['p2'],
      expectedMinutes: const {'mon': 420},
      timezone: 'UTC',
    );
    expect(
      lastInvitePattern(session: null, members: [testMember()], selfUid: 'u1'),
      isNull,
    );
    final fromBev = lastInvitePattern(
      session: null,
      members: [testMember(), bev],
      selfUid: 'u1',
    );
    expect(fromBev?.assignedProjectIds, ['p2']);
    expect(fromBev?.expectedMinutes['mon'], 420);
    const session = InvitePattern(
      expectedMinutes: {'mon': 60},
      assignedProjectIds: ['p9'],
    );
    expect(
      lastInvitePattern(
        session: session,
        members: [testMember(), bev],
        selfUid: 'u1',
      )?.assignedProjectIds,
      ['p9'],
    );
  });

  testWidgets('admin people pane filters the directory by email', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpAdmin(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        members: [
          testMember(),
          TenantMember(
            uid: 'u2',
            email: 'bev@paper.test',
            displayName: 'Bev',
            role: 'admin',
            status: 'active',
            assignedProjectIds: const ['p1'],
            expectedMinutes: const {},
            timezone: 'UTC',
          ),
        ],
      ),
    );
    expect(find.text('ada@paper.test'), findsOneWidget);
    expect(find.text('bev@paper.test'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('people-email-filter')),
      'bev',
    );
    await tester.pump();
    expect(find.text('ada@paper.test'), findsNothing);
    expect(find.text('bev@paper.test'), findsOneWidget);
    expect(
      tester
          .widget<SegmentedButton<String>>(
            find.byKey(const ValueKey('role-u2')),
          )
          .onSelectionChanged,
      isNotNull,
    );

    await tester.enterText(
      find.byKey(const ValueKey('people-email-filter')),
      'zzz',
    );
    await tester.pump();
    expect(find.text('bev@paper.test'), findsNothing);
    expect(find.text(Copy.noEmailMatch), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('people-email-filter')),
      '',
    );
    await tester.pump();
    expect(find.text('ada@paper.test'), findsOneWidget);
    expect(find.text('bev@paper.test'), findsOneWidget);
  });

  testWidgets(
    'hours editor stays on the member after the directory is filtered',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      await pumpAdmin(
        tester,
        db: db,
        auth: auth,
        repo: MemoryRepo(
          db: db,
          members: [
            testMember(),
            TenantMember(
              uid: 'u2',
              email: 'bev@paper.test',
              displayName: 'Bev',
              role: 'admin',
              status: 'active',
              assignedProjectIds: const ['p1'],
              expectedMinutes: const {},
              timezone: 'UTC',
            ),
          ],
        ),
      );
      await tester.tap(find.byKey(const ValueKey('hours-toggle-u1')));
      await tester.pump();
      expect(find.byKey(const ValueKey('hours-u1-mon')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('people-email-filter')),
        'bev',
      );
      await tester.pump();
      expect(find.text('ada@paper.test'), findsNothing);
      expect(find.byKey(const ValueKey('hours-u2-mon')), findsNothing);
    },
  );

  testWidgets(
    'a long project list starts with categories closed until opened',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      await pumpAdmin(
        tester,
        db: db,
        auth: auth,
        repo: MemoryRepo(
          db: db,
          projects: [
            for (var i = 0; i < 13; i++)
              Project(id: 'p$i', name: 'P$i', active: true),
          ],
          categories: [
            TaskCategory(
              id: 'c1',
              projectId: 'p0',
              name: 'Build',
              active: true,
            ),
          ],
        ),
      );
      await tester.tap(find.text('Projects'));
      await tester.pump();
      await tester.pump(Motion.page);
      await tester.pump(Motion.page);
      await tester.pump();
      expect(find.byKey(const ValueKey('project-row-P0')), findsOneWidget);
      expect(find.byTooltip(Copy.addCategory), findsNothing);
      expect(find.text('Build'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('project-tile-p0')));
      await tester.pump();
      await tester.pump();
      expect(find.byTooltip(Copy.addCategory), findsOneWidget);
      expect(find.text('Build'), findsOneWidget);
    },
  );

  testWidgets('admin reports pane exports csv and lists short days', (
    tester,
  ) async {
    final db = await seedWorkspace(includeTodayEntry: true);
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final repo = MemoryRepo(db: db);
    repo.tenantRange.addAll([
      testEntry(minutes: 60),
      testEntry(
        id: 'ghost',
        uid: 'ghost',
        minutes: 30,
        editableUntil: DateTime.utc(2020, 1, 1),
      ),
    ]);

    await pumpAdmin(tester, db: db, auth: auth, repo: repo);
    await tester.tap(find.text('Reports'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.reportTotals), findsWidgets);
    expect(find.textContaining('Core'), findsWidgets);
    // Filters sit above the report picker, which sits above the report.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('report-filter-person'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('report-pick-totals'))).dy,
      ),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('report-pick-totals'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('report-download'))).dy,
      ),
    );
    // The disclaimer sits after the report, not under its columns.
    expect(find.text(Copy.reportDisclaimer), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('report-disclaimer'))).dy,
      greaterThan(
        tester.getTopLeft(find.byKey(const ValueKey('report-download'))).dy,
      ),
    );
    expect(recording.calls['export_entries_csv'], isNull);
    expect(find.text(Copy.reportThisWeek), findsOneWidget);
    await tester.tap(find.text(Copy.reportThisWeek));
    await tester.pump();
    expect(recording.calls['export_entries_csv'], isNull);
    await tester.tap(find.byKey(const ValueKey('export-csv')));
    await tester.pump();
    expect(recording.calls['export_entries_csv'], isNotEmpty);
    final exported = recording.calls['export_entries_csv']!.last!;
    final week = reportPresetRange(ReportPreset.thisWeek, calendarToday('UTC'));
    expect(exported['startDate'], formatYmd(week.start));
    expect(exported['endDate'], formatYmd(week.end));
    expect(find.text(Copy.csvExported), findsOneWidget);
    expect(find.text('Locked / still open'), findsNothing);
    for (final (pick, body) in [
      ('report-pick-personProject', 'report-person-project'),
      ('report-pick-weekly', 'report-weekly'),
      ('report-pick-expected', 'report-expected'),
    ]) {
      await tester.tap(find.byKey(ValueKey(pick)));
      await tester.pump();
      expect(find.byKey(ValueKey(body)), findsOneWidget, reason: pick);
      // One report on screen at a time.
      expect(find.byKey(const ValueKey('report-totals')), findsNothing);
    }
  });

  testWidgets('report filters narrow every report and the export', (
    tester,
  ) async {
    final db = await seedWorkspace(includeTodayEntry: true);
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final repo = MemoryRepo(db: db);
    repo.tenantRange.addAll([
      testEntry(id: 'ada', uid: 'u1', minutes: 60),
      testEntry(id: 'bev', uid: 'u2', minutes: 150),
    ]);
    await pumpAdmin(tester, db: db, auth: auth, repo: repo);
    await tester.tap(find.text('Reports'));
    await tester.pump();
    await tester.pump(Motion.page);
    // Totals opens by person: both people listed.
    int rows() => tester
        .widget<Table>(find.byKey(const ValueKey('report-totals')))
        .children
        .length;
    expect(rows(), 2);
    await tester.tap(find.byKey(const ValueKey('report-filter-person')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('bev@paper.test').last);
    await tester.pumpAndSettle();
    // Only Bev's 2:30 counts now.
    expect(rows(), 1);
    expect(find.text('2:30'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('export-csv')));
    await tester.pump();
    final exported = recording.calls['export_entries_csv']!.last!;
    expect(exported['workerUid'], 'u2');
    expect(exported.containsKey('projectId'), isFalse);
  });

  testWidgets('admin unlock pane unlocks a day and shows audit', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(tester, db: db, auth: auth);
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.unlockCaption), findsOneWidget);
    expect(find.textContaining('worker ada@paper.test'), findsOneWidget);
    expect(find.textContaining('by bev@paper.test'), findsOneWidget);
    expect(find.textContaining('worker u1'), findsNothing);
    expect(find.widgetWithText(TextField, 'Reason (optional)'), findsNothing);
    expect(find.text(Copy.unlock), findsWidgets);
    await tester.tap(find.byType(DropdownButton<String>).last);
    await tester.pump();
    await tester.tap(find.text('ada@paper.test').last);
    await tester.pump();
    await tester.tap(find.text(Copy.unlock).last);
    await tester.pump();
    expect(find.text(Copy.dayUnlocked), findsOneWidget);
    expect(recording.calls['unlock_day'], isNotEmpty);
    expect(recording.calls['unlock_day']!.last!.containsKey('reason'), isFalse);
  });

  testWidgets('admin unlock pane shows an error', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = RecordingApi(throwsOn: {'unlock_day': 'nope'}).api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    await pumpAdmin(tester, db: db, auth: auth);
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.tap(find.byType(DropdownButton<String>).last);
    await tester.pump();
    await tester.tap(find.text('ada@paper.test').last);
    await tester.pump();
    await tester.tap(find.text(Copy.unlock).last);
    await tester.pump();
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets('admin without a tenant shows the bare spinner', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [tenantRepoProvider.overrideWithValue(null)],
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await tester.pump();
    expect(find.byType(PixelSpinner), findsOneWidget);
  });

  testWidgets('shell header does not overflow on a compact desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: AppShell(
          profile: testProfile(
            memberships: [
              Membership(
                tenantId: 't1',
                name: 'Paper',
                role: 'admin',
                status: 'active',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Paper'), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.byType(BearMark), findsWidgets);
    expect(find.text(Copy.timesheetTab), findsOneWidget);
    await openAccountMenu(tester);
    expect(find.widgetWithText(MenuItemButton, Copy.profile), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, Copy.signOut), findsOneWidget);
    expect(find.text(Copy.leaveWorkspace), findsNothing);
    expect(find.text(Copy.deleteAccount), findsNothing);
    await tester.tap(find.widgetWithText(MenuItemButton, Copy.profile));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(ProfileScreen).evaluate().isNotEmpty) break;
    }
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.text(Copy.leaveWorkspace), findsOneWidget);
    expect(find.text(Copy.deleteAccount), findsOneWidget);
    Color? buttonForeground(String label) {
      return tester
          .widget<TextButton>(find.widgetWithText(TextButton, label))
          .style
          ?.foregroundColor
          ?.resolve({});
    }

    expect(buttonForeground(Copy.leaveWorkspace), Paper.warning);
    expect(buttonForeground(Copy.deleteAccount), Paper.warning);
    expect(buttonForeground(Copy.signOut), isNot(Paper.warning));
  });

  testWidgets('a small window keeps the section switch inside a short bar', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile(admin: true, platformAdmin: true);

    Future<void> pumpAt(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: auth,
          profile: profile,
          child: AppShell(profile: profile),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    await pumpAt(const Size(320, 812));
    expect(tester.takeException(), isNull);
    final narrowBar = find.byType(AppBar);
    for (final label in [Copy.timesheetTab, Copy.adminTab, Copy.platformTab]) {
      expect(
        find.descendant(of: narrowBar, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(
      tester.getSize(narrowBar).height,
      kPhoneToolbarHeight + kPhoneSectionBarHeight,
    );
    expect(
      tester
          .widget<BearMark>(
            find.descendant(of: narrowBar, matching: find.byType(BearMark)),
          )
          .size,
      BearMark.phoneHeaderSize,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: narrowBar,
              matching: find.byIcon(Icons.settings_outlined),
            ),
          )
          .size,
      18,
    );

    await pumpAt(const Size(812, 375));
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(Copy.platformTab),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(AppBar)).height, kPhoneToolbarHeight);

    await pumpAt(const Size(1100, 800));
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight);
    expect(
      tester
          .widget<BearMark>(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.byType(BearMark),
            ),
          )
          .size,
      BearMark.headerSize,
    );
  });

  testWidgets(
    'a worker with one workspace sees a name, not a menu or Timesheet tab',
    (tester) async {
      ensureWideSurface(tester);
      final db = await seedWorkspace(role: 'worker');
      final auth = FakeAuth(user: FakeUser());
      final profile = testProfile(admin: false, platformAdmin: false);
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: auth,
          profile: profile,
          child: AppShell(profile: profile),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Paper'), findsOneWidget);
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text(Copy.timesheetTab), findsNothing);
      expect(find.text(Copy.adminTab), findsNothing);
      expect(find.byType(BearMark), findsWidgets);
    },
  );

  testWidgets('shell Admin tab follows the member doc, not the session array', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace(role: 'worker');
    final auth = FakeAuth(user: FakeUser());
    final profile = testProfile(admin: true, platformAdmin: false);
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: profile,
        member: testMember(role: 'worker'),
        child: AppShell(profile: profile),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(Copy.adminTab), findsNothing);
    expect(find.text(Copy.timesheetTab), findsNothing);
  });

  testWidgets('shell switches tabs, workspaces, and signs out', (tester) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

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
          name: 'Other',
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
        child: AppShell(profile: profile),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text(Copy.timesheetTab), findsOneWidget);
    await tester.tap(find.text(Copy.adminTab));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text('People'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pump();
    await tester.tap(find.text('Other').last);
    await tester.pump();
    expect(
      (await db.collection('users').doc('u1').get()).data()?['lastTenantId'],
      't2',
    );
    await tester.tap(find.text(Copy.platformTab).first);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.platformTab), findsWidgets);
    await openAccountMenu(tester);
    await tester.tap(find.text(Copy.signOut));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.text(Copy.signedOut), findsOneWidget);
    expect(auth.currentUser, isNull);
  });

  testWidgets('a failed workspace persist is shown', (tester) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    await db.collection('users').doc('u1').delete();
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
          name: 'Other',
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
        child: AppShell(profile: profile),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pump();
    await tester.tap(find.text('Other').last);
    await tester.pump();
    expect(find.text(Copy.error), findsOneWidget);
  });

  testWidgets('shell sign-out failure does not claim success', (tester) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(
      user: FakeUser(),
      signOutThrows: Exception('network'),
    );
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: AppShell(profile: testProfile()),
      ),
    );
    await tester.pump();
    await tester.pump();
    await openAccountMenu(tester);
    await tester.tap(find.text(Copy.signOut));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.text(Copy.signedOut), findsNothing);
    expect(find.text(Copy.error), findsOneWidget);
    expect(auth.currentUser, isNotNull);
  });

  testWidgets('shell leave and delete confirm with the callables', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: AppShell(
          profile: testProfile(
            memberships: [
              Membership(
                tenantId: 't1',
                name: 'Paper',
                role: 'worker',
                status: 'active',
              ),
              Membership(
                tenantId: 't2',
                name: 'Other',
                role: 'admin',
                status: 'active',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await openProfileScreen(tester);
    await tester.tap(find.text(Copy.leaveWorkspace));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.text(Copy.leaveConfirm), findsOneWidget);
    await tester.tap(find.text(Copy.cancel));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(recording.calls['leave_workspace'], isNull);

    await tester.tap(find.text(Copy.leaveWorkspace));
    await tester.pump();
    await tester.pump(Motion.short);
    await tester.tap(find.text(Copy.confirm));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(recording.calls['leave_workspace'], isNotEmpty);
    expect(find.text(Copy.leftWorkspace), findsOneWidget);

    // Leave pops Profile; open it again for delete.
    await openProfileScreen(tester);
    await tester.tap(find.text(Copy.deleteAccount));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.text(Copy.deleteConfirm), findsOneWidget);
    await tester.tap(find.text(Copy.confirm));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(recording.calls['delete_account'], isNotEmpty);
    expect(auth.currentUser, isNull);
  });

  testWidgets('shell leave shows a public error, not last-admin copy', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = RecordingApi(
      throwsOn: {'leave_workspace': 'network'},
    ).api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: AppShell(
          profile: testProfile(
            memberships: [
              Membership(
                tenantId: 't1',
                name: 'Paper',
                role: 'worker',
                status: 'active',
              ),
              Membership(
                tenantId: 't2',
                name: 'Other',
                role: 'admin',
                status: 'active',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await openProfileScreen(tester);
    await tester.tap(find.text(Copy.leaveWorkspace));
    await tester.pump();
    await tester.pump(Motion.short);
    await tester.tap(find.text(Copy.confirm));
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.text(Copy.error), findsOneWidget);
    expect(find.text(Copy.lastAdmin), findsNothing);
  });

  testWidgets(
    'superadmin lists tenants, creates, suspends, and support-reads',
    (tester) async {
      ensureWideSurface(tester);
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final recording = RecordingApi();
      FunctionsApi.instance = recording.api;
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );

      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: auth,
          child: const Scaffold(body: SuperadminScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Paper'), findsWidgets);
      expect(find.text(Copy.platformTab), findsNothing);
      expect(find.text('Overages'), findsNothing);
      expect(find.textContaining('ada@paper.test'), findsWidgets);
      expect(find.text('active'), findsOneWidget);
      expect(find.text('4 active people'), findsOneWidget);
      expect(find.text('1 active person'), findsOneWidget);
      expect(
        (tester.getCenter(find.text('Paper').first).dy -
                tester.getCenter(find.text('active')).dy)
            .abs(),
        lessThan(24),
      );
      expect(
        tester.getCenter(find.text('Paper').first).dx,
        lessThan(tester.getCenter(find.textContaining('ada@paper.test')).dx),
      );
      expect(find.textContaining('u1'), findsNothing);
      expect(find.textContaining('u9'), findsNothing);
      expect(recording.calls['platform_stats'], isNull);
      expect(recording.calls['list_tenants'], isNotEmpty);

      await tester.enterText(find.byType(TextField).first, 'NewCo');
      await tester.enterText(find.byType(TextField).at(1), 'boss@paper.test');
      await tester.tap(find.text('Create Tenant'));
      await tester.pump();
      await tester.pump();
      expect(recording.calls['create_tenant'], isNotEmpty);
      expect(find.text(Copy.workspaceExists), findsOneWidget);

      await tester.ensureVisible(find.text(Copy.suspend));
      await tester.tap(find.text(Copy.suspend));
      await tester.pump();
      await tester.pump();
      expect(recording.calls['set_tenant_status'], isNotEmpty);

      await tester.ensureVisible(find.text(Copy.reinstate));
      await tester.tap(find.text(Copy.reinstate));
      await tester.pump();

      await tester.ensureVisible(find.text(Copy.supportRead).first);
      await tester.tap(find.text(Copy.supportRead).first);
      await tester.pump();
      await tester.pump();
      expect(recording.calls['record_support_access'], isNotEmpty);
      expect(find.textContaining('Support read'), findsWidgets);
      if (find.text('Demote to Worker').evaluate().isNotEmpty) {
        await tester.tap(find.text('Demote to Worker').first);
        await tester.pump();
        expect(recording.calls['promote_tenant_admin'], isNotEmpty);
      }
    },
  );

  testWidgets('suspend disables that row until the function returns', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var statusCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'list_tenants') {
          return {
            'tenants': [
              {
                'id': 't1',
                'name': 'Paper',
                'status': 'active',
                'adminEmails': ['ada@paper.test'],
                'activePeople': 4,
              },
              {
                'id': 't2',
                'name': 'Other',
                'status': 'suspended',
                'adminEmails': ['erin@paper.test'],
                'activePeople': 1,
              },
            ],
          };
        }
        if (name == 'set_tenant_status') {
          statusCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    TextButton labeled(String label, int index) {
      return tester.widget<TextButton>(
        find.widgetWithText(TextButton, label).at(index),
      );
    }

    await tester.tap(find.text(Copy.suspend));
    await tester.pump();

    expect(labeled(Copy.suspend, 0).onPressed, isNull);
    expect(labeled(Copy.supportRead, 0).onPressed, isNull);
    expect(labeled(Copy.reinstate, 0).onPressed, isNotNull);
    expect(labeled(Copy.supportRead, 1).onPressed, isNotNull);

    await tester.tap(find.text(Copy.suspend));
    await tester.pump();
    expect(statusCalls, 1);

    hold.complete({});
    await tester.pump();
    await tester.pump();
    expect(labeled(Copy.suspend, 0).onPressed, isNotNull);
    expect(labeled(Copy.supportRead, 0).onPressed, isNotNull);
  });

  testWidgets('support read disables that row until the function returns', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var accessCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'list_tenants') return platformTenantsPayload();
        if (name == 'record_support_access') {
          accessCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text(Copy.supportRead).first);
    await tester.pump();

    expect(rowButton(tester, Copy.suspend, 0).onPressed, isNull);
    expect(rowButton(tester, Copy.supportRead, 0).onPressed, isNull);
    expect(rowButton(tester, Copy.supportRead, 1).onPressed, isNotNull);
    expect(find.textContaining('Support read ·'), findsNothing);

    await tester.tap(find.text(Copy.supportRead).first);
    await tester.pump();
    expect(accessCalls, 1);

    hold.complete({});
    await tester.pump();
    await tester.pump();
    expect(rowButton(tester, Copy.supportRead, 0).onPressed, isNotNull);
    expect(find.text(Copy.supportReadTitle('Paper')), findsOneWidget);
  });

  testWidgets('inspect workspace opens support panel under that tenant', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'list_tenants') return platformTenantsPayload();
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text(Copy.supportRead).first);
    await tester.pump();
    await tester.pump();
    await tester.pump(Motion.short);

    final title = find.text(Copy.supportReadTitle('Paper'));
    expect(title, findsOneWidget);
    final paperY = tester.getBottomLeft(find.text('Paper').first).dy;
    final titleY = tester.getTopLeft(title).dy;
    expect(titleY, greaterThan(paperY));
    final otherY = tester.getTopLeft(find.text('Other').first).dy;
    expect(titleY, lessThan(otherY));
  });

  testWidgets('promote disables that member until the function returns', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var promoteCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'list_tenants') return platformTenantsPayload();
        if (name == 'promote_tenant_admin') {
          promoteCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text(Copy.supportRead).first);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text(Copy.promoteToAdmin), findsOneWidget);
    expect(find.text(Copy.demoteToWorker), findsOneWidget);

    await tester.tap(find.text(Copy.promoteToAdmin));
    await tester.pump();

    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, Copy.promoteToAdmin),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, Copy.demoteToWorker),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.text(Copy.promoteToAdmin));
    await tester.pump();
    expect(promoteCalls, 1);

    hold.complete({});
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, Copy.promoteToAdmin),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'deactivate disables that member card until the function returns',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final hold = Completer<Map<String, dynamic>>();
      var statusCalls = 0;
      FunctionsApi.instance = FunctionsApi(
        invoke: (name, data) async {
          if (name == 'set_member_status') {
            statusCalls += 1;
            return hold.future;
          }
          return {};
        },
      );
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );

      await pumpAdmin(tester, db: db, auth: auth);
      await tester.tap(find.byKey(const ValueKey('hours-toggle-u2')));
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('status-u2')));
      await tester.pump();

      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('status-u2')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<SegmentedButton<String>>(
              find.byKey(const ValueKey('role-u2')),
            )
            .onSelectionChanged,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, Copy.saveHours))
            .onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const ValueKey('status-u2')));
      await tester.pump();
      expect(statusCalls, 1);

      hold.complete({});
      await tester.pump();
      await tester.pump();
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('status-u2')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<SegmentedButton<String>>(
              find.byKey(const ValueKey('role-u2')),
            )
            .onSelectionChanged,
        isNotNull,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, Copy.saveHours))
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets('invite disables until the function returns', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var inviteCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'invite_member') {
          inviteCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(tester, db: db, auth: auth);
    await tester.enterText(
      find.byKey(const ValueKey('invite-email')),
      'new@paper.test',
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await settleInvite(tester);
    expect(inviteCalls, 1);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('invite-member')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('invite-member')));
    await tester.pump();
    expect(inviteCalls, 1);
    hold.complete({});
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('invite-member')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('assignment chips disable until the function returns', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var assignmentCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'set_assignments') {
          assignmentCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(tester, db: db, auth: auth);
    await tester.tap(find.widgetWithText(FilterChip, 'Core').last);
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Core').last)
          .onSelected,
      isNull,
    );
    expect(
      tester
          .widget<SegmentedButton<String>>(
            find.byKey(const ValueKey('role-u2')),
          )
          .onSelectionChanged,
      isNull,
    );
    await tester.tap(find.widgetWithText(FilterChip, 'Core').last);
    await tester.pump();
    expect(assignmentCalls, 1);
    hold.complete({});
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Core').last)
          .onSelected,
      isNotNull,
    );
  });

  testWidgets('unlock disables until the function returns', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var unlockCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'unlock_day') {
          unlockCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(tester, db: db, auth: auth);
    await tester.tap(find.text('Unlock'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.tap(find.byType(DropdownButton<String>).last);
    await tester.pump();
    await tester.tap(find.text('ada@paper.test').last);
    await tester.pump();
    await tester.tap(find.text(Copy.unlock).last);
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, Copy.unlock))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text(Copy.unlock).last);
    await tester.pump();
    expect(unlockCalls, 1);
    hold.complete({});
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, Copy.unlock))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('export disables until the function returns', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var exportCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'export_entries_csv') {
          exportCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await pumpAdmin(tester, db: db, auth: auth);
    await tester.tap(find.text('Reports'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.tap(find.byKey(const ValueKey('export-csv')));
    await tester.pump();
    expect(
      tester
          .widget<ButtonStyleButton>(find.byKey(const ValueKey('export-csv')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('export-csv')));
    await tester.pump();
    expect(exportCalls, 1);
    hold.complete({'csv': 'worker,date\n'});
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<ButtonStyleButton>(find.byKey(const ValueKey('export-csv')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('create tenant disables until the function returns', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var createCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'list_tenants') return platformTenantsPayload();
        if (name == 'create_tenant') {
          createCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(find.byType(TextField).first, 'NewCo');
    await tester.enterText(find.byType(TextField).at(1), 'boss@paper.test');
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('create-tenant-admin-email')),
          )
          .autofillHints,
      [AutofillHints.email],
    );
    await tester.tap(find.text(Copy.createTenant));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, Copy.createTenant),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text(Copy.createTenant));
    await tester.pump();
    expect(createCalls, 1);
    hold.complete({'tenantId': 't-new'});
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, Copy.createTenant),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('leave workspace blocks the shell until the function returns', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final hold = Completer<Map<String, dynamic>>();
    var leaveCalls = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'leave_workspace') {
          leaveCalls += 1;
          return hold.future;
        }
        return {};
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: AppShell(profile: testProfile()),
      ),
    );
    await tester.pump();
    await tester.pump();
    await openProfileScreen(tester);
    await tester.tap(find.text(Copy.leaveWorkspace));
    await tester.pump();
    await tester.pump(Motion.short);
    await tester.tap(find.text(Copy.confirm));
    await tester.pump();
    expect(find.byKey(const ValueKey('blocking-wait')), findsOneWidget);
    expect(find.byType(PixelSpinner), findsWidgets);
    expect(leaveCalls, 1);
    hold.complete({});
    await tester.pump();
    await tester.pump(Motion.short);
    expect(find.byKey(const ValueKey('blocking-wait')), findsNothing);
    expect(find.text(Copy.leftWorkspace), findsOneWidget);
  });

  testWidgets('support read stays closed if the audit write fails', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = RecordingApi(
      throwsOn: {'record_support_access': 'denied'},
    ).api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.ensureVisible(find.text(Copy.supportRead).first);
    await tester.tap(find.text(Copy.supportRead).first);
    await tester.pump();
    expect(find.text(Copy.error), findsOneWidget);
    expect(find.textContaining('Support read ·'), findsNothing);
  });

  testWidgets('superadmin shows create and reload errors', (tester) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    FunctionsApi.instance = RecordingApi(
      throwsOn: {'list_tenants': 'down', 'create_tenant': 'denied'},
    ).api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(Copy.error), findsOneWidget);

    FunctionsApi.instance = RecordingApi(throwsOn: {'create_tenant': 'denied'})
        .api;
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Create Tenant'));
    await tester.pump();
    expect(find.text(Copy.error), findsWidgets);
  });
}
