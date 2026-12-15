// Phone layout check: pumps each screen at iPhone widths and fails on any
// RenderFlex overflow (the test binding fails on any reported layout error). Writes PNGs when SCREENSHOT_DIR is set:
//   SCREENSHOT_DIR=build/mobile flutter test test/mobile_layout_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/profile_screen.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/screens/superadmin_screen.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'entry_card_screenshot_test.dart' show loadTestFonts;
import 'support/harness.dart';
import 'timesheet_screen_test.dart' show pumpTimesheet;

const _widths = [375.0, 320.0, 390.0];

void _surface(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 812);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, String name, double width) async {
  final dir = Platform.environment['SCREENSHOT_DIR'];
  if (dir == null) return;
  // The whole view, so sheets, dialogs and toasts are in the picture.
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final image = await tester.runAsync(
    () => layer.toImage(Offset.zero & view.size, pixelRatio: 2),
  );
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  File('$dir/${name}_${width.toInt()}.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

Future<void> _tapSegment(WidgetTester tester, String label) async {
  final seg = find.text(label);
  await tester.ensureVisible(seg.first);
  await tester.tap(seg.first);
  await _settle(tester);
}

List<TimeEntry> _busyDay() => [
  testEntry(
    description:
        'Fishing discussions with JR Hartley about the whereabouts of the '
        'book, at some length',
    minutes: 90,
  ),
  testEntry(id: 'e2', description: 'Standup', minutes: 15),
  testEntry(
    id: 'e3',
    projectId: 'p2',
    projectName: 'Internal',
    categoryName: 'Kettle governance',
    minutes: 30,
    description: 'Descaling, then a frank exchange about the rota',
  ),
  testEntry(
    id: 'e4',
    projectId: 'p2',
    projectName: 'Internal',
    categoryName: 'Meetings',
    minutes: 60,
    description: 'Meeting about meetings',
  ),
  testEntry(
    id: 'e5',
    categoryName: 'Client calls',
    minutes: 45,
    description: 'Phone calls',
  ),
];

List<TimeEntry> _history() {
  final day = harnessToday();
  return [
    for (var i = 7; i <= 21; i += 7)
      testEntry(
        id: 'h$i',
        workDate: formatYmd(day.subtract(Duration(days: i))),
      ),
  ];
}

Future<void> _pumpDay(
  WidgetTester tester,
  double width, {
  List<TimeEntry> entries = const [],
}) async {
  await tester.runAsync(loadTestFonts);
  final db = await seedWorkspace();
  await pumpTimesheet(
    tester,
    db: db,
    auth: FakeAuth(user: FakeUser()),
    surface: Size(width, 812),
    openComposeForm: false,
    dayEntries: entries,
    history: _history(),
  );
  await _settle(tester);
}

Future<void> _openCompose(WidgetTester tester) async {
  final open = find.byKey(const ValueKey('compose-open'));
  if (open.evaluate().isEmpty) return;
  await tester.ensureVisible(open);
  await tester.tap(open);
  await _settle(tester);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(() {
    markFirstSignInDone();
    // No DEBUG ribbon in the screenshots.
    WidgetsApp.debugAllowBannerOverride = false;
  });
  tearDown(() => WidgetsApp.debugAllowBannerOverride = true);

  for (final width in _widths) {
    testWidgets('${width.toInt()}px: sign-in', (tester) async {
      await tester.runAsync(loadTestFonts);
      _surface(tester, width);
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          child: MaterialApp(theme: paperTheme(), home: const SignInScreen()),
        ),
      );
      await _settle(tester);
      await _shot(tester, 'app_signin', width);
    });

    testWidgets('${width.toInt()}px: timesheet', (tester) async {
      await tester.runAsync(loadTestFonts);
      final db = await seedWorkspace();
      await pumpTimesheet(
        tester,
        db: db,
        auth: FakeAuth(user: FakeUser()),
        surface: Size(width, 812),
        openComposeForm: false,
        dayEntries: [
          testEntry(description: 'Fishing discussions with JR Hartley'),
        ],
      );
      await _settle(tester);
      await _shot(tester, 'app_timesheet', width);
      final open = find.byKey(const ValueKey('compose-open'));
      if (open.evaluate().isNotEmpty) {
        await tester.ensureVisible(open);
        await tester.tap(open);
        await _settle(tester);
        await _shot(tester, 'app_compose', width);
      }
    });

    testWidgets('${width.toInt()}px: timesheet in the app shell', (
      tester,
    ) async {
      await tester.runAsync(loadTestFonts);
      _surface(tester, width);
      final db = await seedWorkspace(role: 'admin');
      installRecordingApi();
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: [
            ...appOverrides(
              db: db,
              auth: FakeAuth(user: FakeUser()),
              profile: testProfile(admin: true, platformAdmin: false),
              dayEntries: _busyDay(),
              history: _history(),
            ),
            ownerSetupProvider.overrideWith((ref, id) async => true),
            adminNoteProvider.overrideWith((ref, id) async => false),
          ],
          child: const BearableApp(),
        ),
      );
      await _settle(tester);
      await _settle(tester);
      await _shot(tester, 'ts_app', width);
    });

    testWidgets('${width.toInt()}px: timesheet empty day', (tester) async {
      await _pumpDay(tester, width);
      await _shot(tester, 'ts_empty', width);
    });

    testWidgets('${width.toInt()}px: timesheet busy day', (tester) async {
      await _pumpDay(tester, width, entries: _busyDay());
      await _shot(tester, 'ts_busy', width);
      final log = find.byKey(const ValueKey('timesheet-log'));
      if (log.evaluate().isNotEmpty) {
        await tester.ensureVisible(find.byKey(const ValueKey('e5')));
        await _settle(tester);
        await _shot(tester, 'ts_busy_scrolled', width);
      }
    });

    testWidgets('${width.toInt()}px: timesheet compose + keyboard', (
      tester,
    ) async {
      await _pumpDay(tester, width, entries: _busyDay().take(2).toList());
      await _openCompose(tester);
      await _shot(tester, 'ts_compose', width);
      final desc = find.byKey(const ValueKey('description'));
      if (desc.evaluate().isNotEmpty) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 336);
        addTearDown(tester.view.resetViewInsets);
        await tester.tap(desc);
        await _settle(tester);
        await _shot(tester, 'ts_keyboard', width);
      }
    });

    testWidgets('${width.toInt()}px: timesheet edit + deleted', (tester) async {
      await _pumpDay(tester, width, entries: _busyDay().take(3).toList());
      await tester.tap(find.byKey(const ValueKey('e2')));
      await _settle(tester);
      await _shot(tester, 'ts_edit', width);
      final cancel = find.byKey(const ValueKey('cancel-edit'));
      if (cancel.evaluate().isNotEmpty) {
        await tester.tap(cancel.first);
        await _settle(tester);
      }
      final del = find.byKey(const ValueKey('delete-e2'));
      if (del.evaluate().isNotEmpty) {
        await tester.ensureVisible(del);
        await tester.tap(del);
        await _settle(tester);
        await _shot(tester, 'ts_deleted', width);
      }
    });

    testWidgets('${width.toInt()}px: admin panes', (tester) async {
      await tester.runAsync(loadTestFonts);
      _surface(tester, width);
      final db = await seedWorkspace();
      installRecordingApi();
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          child: const Scaffold(body: AdminScreen()),
        ),
      );
      await _settle(tester);
      final tabs = {
        'people': Copy.peopleTab,
        'projects': Copy.projectsTab,
        'reports': Copy.reportsTab,
        'unlock': Copy.unlockTab,
        'theme': Copy.themeTab,
      };
      for (final MapEntry(:key, :value) in tabs.entries) {
        await _tapSegment(tester, value);
        await _shot(tester, 'app_admin_$key', width);
      }
    });

    testWidgets('${width.toInt()}px: platform panes', (tester) async {
      await tester.runAsync(loadTestFonts);
      _surface(tester, width);
      final db = await seedWorkspace();
      installRecordingApi();
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          child: const Scaffold(body: SuperadminScreen()),
        ),
      );
      await _settle(tester);
      final tabs = {
        'workspaces': Copy.workspacesTab,
        'themes': Copy.themesTab,
        'affiliates': Copy.affiliatesTab,
        'requests': Copy.reportRequestsTab,
      };
      for (final MapEntry(:key, :value) in tabs.entries) {
        await _tapSegment(tester, value);
        await _shot(tester, 'app_platform_$key', width);
      }
    });

    testWidgets('${width.toInt()}px: profile', (tester) async {
      await tester.runAsync(loadTestFonts);
      _surface(tester, width);
      final db = await seedWorkspace();
      installRecordingApi();
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          child: Scaffold(body: ProfileScreen(profile: testProfile())),
        ),
      );
      await _settle(tester);
      await _shot(tester, 'app_profile', width);
    });
  }

  testWidgets('812x375: sideways iPhone keeps the small layout', (
    tester,
  ) async {
    await tester.runAsync(loadTestFonts);
    tester.view.physicalSize = const Size(812, 375);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final db = await seedWorkspace(role: 'admin');
    installRecordingApi();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(
            db: db,
            auth: FakeAuth(user: FakeUser()),
            profile: testProfile(admin: true, platformAdmin: true),
            dayEntries: _busyDay(),
            history: _history(),
          ),
          ownerSetupProvider.overrideWith((ref, id) async => true),
          adminNoteProvider.overrideWith((ref, id) async => false),
        ],
        child: const BearableApp(),
      ),
    );
    await _settle(tester);
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(Copy.timesheetTab), findsOneWidget);
    expect(find.text(Copy.adminTab), findsOneWidget);
  });
}
