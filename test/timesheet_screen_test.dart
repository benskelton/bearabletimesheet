import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:bearabletimesheet/domain/required_fields.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/timesheet_screen.dart';
import 'package:bearabletimesheet/widgets/success_burst.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

List<TimeEntry> usualHistory() {
  final day = harnessToday();
  return [
    testEntry(
      id: 'h1',
      workDate: formatYmd(day.subtract(const Duration(days: 7))),
      minutes: 480,
    ),
    testEntry(
      id: 'h2',
      workDate: formatYmd(day.subtract(const Duration(days: 14))),
      minutes: 480,
    ),
    testEntry(
      id: 'h3',
      workDate: formatYmd(day.subtract(const Duration(days: 1))),
      minutes: 90,
    ),
  ];
}

Future<void> tapCopyDay(WidgetTester tester, String label) async {
  final button = find.widgetWithText(OutlinedButton, label);
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

Future<void> pumpTimesheet(
  WidgetTester tester, {
  required FakeFirebaseFirestore db,
  required FakeAuth auth,
  UserProfile? profile,
  List<Project>? projects,
  List<TimeEntry> dayEntries = const [],
  List<TimeEntry> history = const [],
  TenantMember? member,
  TenantRepo? repo,
  Personalization? personal,
  Size? surface,
  bool openComposeForm = true,
  List<Override> extra = const [],
}) async {
  if (surface == null) {
    ensureWideSurface(tester);
  } else {
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
  }
  installRecordingApi();
  await tester.pumpWidget(
    wrapApp(
      db: db,
      auth: auth,
      profile: profile,
      projects: projects,
      dayEntries: dayEntries,
      history: history,
      member: member,
      repo: repo,
      personal: personal,
      extra: extra,
      child: const Scaffold(body: TimesheetScreen()),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  if (openComposeForm) await openCompose(tester);
}

String? descriptionText(WidgetTester tester) {
  return tester
      .widget<TextField>(find.byKey(const ValueKey('description')))
      .controller
      ?.text;
}

Future<void> openCompose(WidgetTester tester) async {
  // Wide: compose card is always visible. Compact: tap "A new thing".
  if (find.byKey(const ValueKey('save-entry')).evaluate().isNotEmpty) return;
  final open = find.byKey(const ValueKey('compose-open'));
  if (open.evaluate().isEmpty) return;
  await tester.ensureVisible(open);
  await tester.tap(open);
  await tester.pump();
  await tester.pump(Motion.page);
}

Future<void> fillEntry(
  WidgetTester tester, {
  String text = 'Wrote the minutes',
}) async {
  await openCompose(tester);
  await tester.ensureVisible(find.byKey(const ValueKey('project')));
  await tester.enterText(find.byKey(const ValueKey('project')), 'Core');
  await tester.testTextInput.receiveAction(TextInputAction.next);
  await tester.pump();
  await tester.enterText(find.byKey(const ValueKey('category')), 'Build');
  await tester.testTextInput.receiveAction(TextInputAction.next);
  await tester.pump();
  await tester.enterText(find.byKey(const ValueKey('description')), text);
  await tester.pump();
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
}

Future<void> tapSave(WidgetTester tester) async {
  var save = find.byKey(const ValueKey('save-entry'));
  // Edit modal already shows Save; do not tap the disabled compose chip under it.
  if (save.evaluate().isEmpty) {
    await openCompose(tester);
    save = find.byKey(const ValueKey('save-entry'));
  }
  await tester.ensureVisible(save);
  await tester.pump();
  await tester.tap(save);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> tapDialog(WidgetTester tester, String action) async {
  await tester.pump();
  await tester.pump(Motion.page);
  await tester.tap(find.text(action).last);
  await tester.pump();
  await tester.pump(Motion.page);
}

Future<void> settleLogged(WidgetTester tester) async {
  await tester.pump(Motion.hold + Motion.page);
}

Future<void> hoverEntryActions(WidgetTester tester, {String id = 'e1'}) async {
  final row = find.byKey(ValueKey(id), skipOffstage: false);
  await tester.ensureVisible(row);
  final gesture = await tester.createGesture(
    pointer: 42,
    kind: PointerDeviceKind.mouse,
  );
  await gesture.addPointer(location: tester.getCenter(row));
  await tester.pump();
  addTearDown(() async => gesture.removePointer());
}

Finder paletteCard(WidgetTester tester, String description) => find
    .descendant(
      of: find.byKey(const ValueKey('palette')),
      matching: find.text(description),
    )
    .first;

void main() {
  tzdata.initializeTimeZones();

  testWidgets('day heading shows logged time at the date line size', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      member: testMember(
        expectedMinutes: const {
          'mon': 480,
          'tue': 480,
          'wed': 480,
          'thu': 480,
          'fri': 480,
          'sat': 480,
          'sun': 480,
        },
      ),
      dayEntries: [testEntry(minutes: 375)],
    );
    final score = tester.widget<Text>(find.byKey(const ValueKey('day-score')));
    final title = tester.widget<Text>(find.byKey(const ValueKey('day-title')));
    expect(score.data, '6h15m');
    expect(score.style?.fontFamily, CardType.durationFamily);
    expect(score.style?.fontWeight, FontWeight.w700);
    expect(score.style?.color, Paper.ink);
    expect(score.style?.fontSize, title.style?.fontSize);
    expect(score.style?.height, title.style?.height);
    expect(
      score.style?.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    final cardTime = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('e1')),
        matching: find.text('6:15'),
      ),
    );
    expect(cardTime.style?.fontFamily, CardType.durationFamily);
    expect(cardTime.style?.fontWeight, FontWeight.w700);
    expect(cardTime.style?.color, Paper.ink);
    expect(cardTime.style?.fontSize, 13);
    expect(find.textContaining('/ 8:00'), findsNothing);
    // Heading carries no Today chip. The strip rings today's date.
    expect(find.byKey(const ValueKey('today')), findsNothing);
    expect(find.byKey(const ValueKey('today-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('day-title')), findsOneWidget);
  });

  testWidgets('week chevrons leave and return to the current week', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    expect(find.byKey(const ValueKey('today-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('today')), findsNothing);
    await tester.tap(find.byTooltip(Copy.nextWeek));
    await tester.pump();
    expect(find.text(Copy.futureDayLater), findsOneWidget);
    expect(find.byKey(const ValueKey('today-badge')), findsNothing);
    await tester.tap(find.byTooltip(Copy.prevWeek));
    await tester.pump();
    expect(find.text(Copy.futureDayLater), findsNothing);
    expect(find.byKey(const ValueKey('today-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('save-entry')), findsOneWidget);
  });

  testWidgets('timesheet renders the log form', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth, openComposeForm: false);
    // Wide desktop: compose card is open without a chip.
    expect(find.byKey(const ValueKey('compose-chip')), findsNothing);
    expect(find.byKey(const ValueKey('compose-open')), findsNothing);
    expect(find.byKey(const ValueKey('save-entry')), findsOneWidget);
    final compose = tester.getRect(find.byKey(const ValueKey('compose-card')));
    final add = tester.getRect(find.byKey(const ValueKey('save-entry')));
    expect(add.right, closeTo(compose.right - 8, 1));
    expect(find.text(Copy.emptyDay), findsOneWidget);
    expect(find.text(Copy.copyUsualDay), findsOneWidget);
    expect(find.text(Copy.copyLastDayLabel), findsOneWidget);
    expect(find.byType(MenuAnchor), findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('usual-day-hint')))
          .onPressed,
      isNull,
    );
    expect(find.byTooltip(Copy.usualDayEmpty), findsOneWidget);
    expect(find.text(Copy.usualDayEmpty), findsNothing);
    expect(find.text(Copy.copyLastDay), findsNothing);
    expect(find.text(Copy.adding), findsOneWidget);
    expect(find.text(Copy.amending), findsNothing);
    final duration = tester.widget<TextField>(
      find.byKey(const ValueKey('duration')),
    );
    expect(duration.style?.fontFamily, CardType.durationFamily);
    expect(duration.style?.fontWeight, FontWeight.w700);
    expect(duration.style?.color, Paper.ink);
    expect(duration.style?.fontSize, 16);
    expect(
      duration.style?.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(find.byKey(const ValueKey('cancel-edit')), findsNothing);
    expect(find.byTooltip(Copy.privacy), findsOneWidget);
    expect(find.text(Copy.privacy), findsNothing);
  });

  testWidgets('desktop log sits beside the day and keeps fields short', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    // Fields stay short on desktop; exact width follows the card layout.
    expect(
      tester.getSize(find.byKey(const ValueKey('project'))).width,
      inInclusiveRange(300, 360),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('category'))).width,
      inInclusiveRange(300, 360),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('category'))).dy,
      greaterThan(tester.getTopLeft(find.byKey(const ValueKey('project'))).dy),
    );
    // Pulse chrome padding (8+8) insets the description inside the log column.
    expect(
      tester.getSize(find.byKey(const ValueKey('description'))).width,
      inInclusiveRange(300, 360),
    );
    expect(find.textContaining('/500'), findsNothing);
    expect(find.textContaining('/200'), findsNothing);
    // − / text / + hybrid: text box is inset by the nudge buttons.
    expect(
      tester.getSize(find.byKey(const ValueKey('duration'))).width,
      lessThan(280),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('duration'))).width,
      greaterThan(100),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('timesheet-log'))).dx,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('timesheet-day'))).dx,
      ),
    );
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('timesheet-log'))).dy -
              tester.getTopLeft(find.byKey(const ValueKey('timesheet-day'))).dy)
          .abs(),
      lessThan(8),
    );
    final day = tester.getRect(find.byKey(const ValueKey('timesheet-day')));
    final last = tester.getRect(find.byKey(const ValueKey('copy-last-day')));
    final title = tester.getRect(find.byKey(const ValueKey('day-title')));
    expect(day.right - last.right, closeTo(TimesheetPhone.dayInset, 2));
    expect(last.left, greaterThan(title.right));
    // Compact chrome, not the padded Material 48 box, so they sit on the date.
    expect(last.height, lessThan(40));
    expect((last.bottom - title.bottom).abs(), lessThan(8));
  });

  testWidgets('timesheet warns when no projects are assigned', (tester) async {
    final db = await seedWorkspace(
      role: 'worker',
      assignedProjectIds: const [],
    );
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      profile: testProfile(admin: false, platformAdmin: false),
      projects: const [],
      member: testMember(role: 'worker', assignedProjectIds: const []),
    );
    expect(find.text(Copy.noProjects), findsWidgets);
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('project'))).enabled,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-entry')))
          .onPressed,
      isNotNull,
    );
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'entry cards are one height, two lines of description, at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final db = await seedWorkspace(includeTodayEntry: true);
        final auth = FakeAuth(user: FakeUser());
        const long =
            'Reconciling the quarterly figures with the auditors, who remain '
            'unconvinced, then a second pass because the first was optimistic '
            'and a third for luck';
        await pumpTimesheet(
          tester,
          db: db,
          auth: auth,
          dayEntries: [
            testEntry(id: 'short', description: 'Tea'),
            testEntry(id: 'long', description: long),
          ],
        );
        final short = tester.getSize(find.byKey(const ValueKey('short')));
        final tall = tester.getSize(find.byKey(const ValueKey('long')));
        expect(tall.height, short.height);
        final text = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('long')),
            matching: find.text(long),
          ),
        );
        expect(text.maxLines, 2);
        expect(text.overflow, TextOverflow.ellipsis);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('timesheet lists existing rows', (tester) async {
    final db = await seedWorkspace(includeTodayEntry: true);
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth, dayEntries: [testEntry()]);
    expect(find.text('Standup and tickets'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('timesheet-day')),
        matching: find.text('Core · Build'),
      ),
      findsNothing,
    );
    expect(find.text('Core'), findsWidgets);
    expect(find.text('Build'), findsWidgets);
    expect(find.byTooltip(Copy.entryActions), findsNothing);
    expect(find.byTooltip(Copy.duplicate), findsOneWidget);
    expect(find.byTooltip(Copy.delete), findsOneWidget);
    final card = find.byKey(const ValueKey('e1'));
    final category = tester.getTopLeft(
      find.descendant(of: card, matching: find.text('Build')),
    );
    final description = tester.getTopLeft(
      find.descendant(of: card, matching: find.text('Standup and tickets')),
    );
    final duration = tester.getTopLeft(
      find.descendant(of: card, matching: find.text('1h')),
    );
    final duplicate = tester.getTopLeft(
      find.descendant(of: card, matching: find.byTooltip(Copy.duplicate)),
    );
    expect(category.dy, lessThan(description.dy));
    // Column 1: mark, then time. Column 2: category, then description.
    expect(duration.dx, lessThan(category.dx));
    // Duplicate sits to the right of the text.
    expect(duplicate.dx, greaterThan(description.dx));
    expect(duration.dy, greaterThan(category.dy));
    // Duplicate and delete sit together at the bottom right, not in column 1.
    final cardBox = tester.getRect(card);
    final dupBox = tester.getRect(
      find.descendant(of: card, matching: find.byTooltip(Copy.duplicate)),
    );
    final deleteBox = tester.getRect(
      find.descendant(of: card, matching: find.byTooltip(Copy.delete)),
    );
    expect(dupBox.left, greaterThan(duration.dx));
    expect(deleteBox.left, greaterThan(dupBox.left));
    expect(cardBox.right - deleteBox.right, lessThan(20));
    expect(cardBox.bottom - deleteBox.bottom, lessThan(20));
    expect((dupBox.bottom - deleteBox.bottom).abs(), lessThan(2));
  });

  testWidgets('small timesheet shortens captions and the week strip', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: kPhoneSurface,
      openComposeForm: false,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Palette work'],
        },
        frequentByPair: const {},
        globalRecent: const ['Palette work'],
      ),
    );
    expect(find.text(Copy.paletteShort), findsOneWidget);
    expect(find.text(Copy.palette), findsNothing);
    expect(find.text(Copy.copyUsualDayShort), findsOneWidget);
    expect(find.text(Copy.copyLastDayShort), findsOneWidget);
    expect(
      find.text(Copy.copyUsualWeekdayShort(harnessToday().weekday)),
      findsOneWidget,
    );
    expect(find.text(Copy.copyUsualDay), findsNothing);
    expect(find.text(Copy.copyLastDayLabel), findsNothing);
    expect(
      find.text(Copy.copyUsualWeekday(harnessToday().weekday)),
      findsNothing,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('usual-day-hint'))).width,
      lessThan(120),
    );

    final cell = find.byKey(ValueKey(formatYmd(harnessToday())));
    final texts = tester
        .widgetList<Text>(
          find.descendant(of: cell, matching: find.byType(Text)),
        )
        .map((text) => text.data)
        .whereType<String>()
        .toList();
    expect(texts.any((text) => text.length == 3), isFalse);
    expect(texts.any((text) => text.contains(':')), isFalse);
    final letter = find.descendant(
      of: cell,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.semanticsLabel != null &&
            widget.data?.length == 1 &&
            !widget.semanticsLabel!.contains(Copy.today),
      ),
    );
    final date = find.descendant(
      of: cell,
      matching: find.text('${harnessToday().day}'),
    );
    expect(tester.widget<Text>(letter).data?.length, 1);
    expect(
      (tester.getTopLeft(letter).dy - tester.getTopLeft(date).dy).abs(),
      lessThan(8),
    );
    expect(find.byKey(const ValueKey('compose-open')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('adding-label'))).data,
      Copy.addingShort,
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('form'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('palette'))).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('timesheet-day'))).dx,
      greaterThan(
        tester.getTopLeft(find.byKey(const ValueKey('timesheet-log'))).dx,
      ),
    );
    final day = tester.getRect(find.byKey(const ValueKey('timesheet-day')));
    final last = tester.getRect(find.byKey(const ValueKey('copy-last-day')));
    expect(day.right - last.right, closeTo(TimesheetPhone.dayInset, 2));
    expect(last.height, inInclusiveRange(32, 36));
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone puts compose beside the logged day', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      surface: kPhoneSurface,
      dayEntries: [testEntry()],
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('category'))).dy,
      greaterThan(tester.getTopLeft(find.byKey(const ValueKey('project'))).dy),
    );
    final row = find.byKey(const ValueKey('e1'), skipOffstage: false);
    await tester.ensureVisible(row);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('timesheet-day')),
        matching: find.text('Core'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('timesheet-day')),
        matching: find.text('Build'),
      ),
      findsOneWidget,
    );
    expect(find.text('Standup and tickets'), findsWidgets);
    expect(find.byTooltip(Copy.entryActions), findsNothing);
    expect(find.byTooltip(Copy.duplicate), findsOneWidget);
    expect(find.byKey(const ValueKey('compose-open')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('timesheet-day'))).dx,
      greaterThan(
        tester.getTopLeft(find.byKey(const ValueKey('timesheet-log'))).dx,
      ),
    );
    expect(
      (tester.getTopLeft(find.byKey(const ValueKey('timesheet-log'))).dy -
              tester.getTopLeft(find.byKey(const ValueKey('timesheet-day'))).dy)
          .abs(),
      lessThan(8),
    );
  });

  testWidgets('description chips stay on the selected pair', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup', 'Retro'],
          'p2:c9': ['Other project'],
        },
        frequentByPair: const {
          'p1:c1': ['Standup', 'Tickets', 'Planning'],
        },
        globalRecent: const ['Global only'],
      ),
    );
    expect(find.widgetWithText(FilterChip, 'Standup'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Retro'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Tickets'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Planning'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Other project'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'Global only'), findsNothing);
    expect(descriptionText(tester), isEmpty);
    final tickets = find.widgetWithText(FilterChip, 'Tickets');
    await tester.ensureVisible(tickets);
    await tester.tap(tickets);
    await tester.pump();
    expect(descriptionText(tester), 'Tickets');
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Tickets'))
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsNothing);
  });

  testWidgets('small recent chips are three in one column, without a slider', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: kPhoneSurface,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup', 'Retro', 'Tickets', 'Planning', 'Review'],
        },
        frequentByPair: const {},
        globalRecent: const [],
      ),
    );
    expect(find.widgetWithText(FilterChip, 'Standup'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Retro'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Tickets'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Planning'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'Review'), findsNothing);
    expect(find.byKey(const ValueKey('duration-slider')), findsNothing);
    final first = tester.getRect(find.widgetWithText(FilterChip, 'Standup'));
    final second = tester.getRect(find.widgetWithText(FilterChip, 'Retro'));
    final third = tester.getRect(find.widgetWithText(FilterChip, 'Tickets'));
    expect(second.top, greaterThan(first.bottom - 1));
    expect(third.top, greaterThan(second.bottom - 1));
    expect((first.left - second.left).abs(), lessThan(2));
    expect((first.left - third.left).abs(), lessThan(2));
    expect((first.width - second.width).abs(), lessThan(2));
  });

  testWidgets('a new pair offers this user\'s recent chips', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      personal: Personalization(
        projectCounts: const {'p1': 1},
        categoryCounts: const {'p1:c1': 1},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastUsedAt: const {},
        recentByPair: const {
          'p2:c9': ['Other project'],
        },
        globalRecent: const ['Standup', 'Tickets'],
      ),
    );
    expect(find.widgetWithText(FilterChip, 'Standup'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Tickets'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Other project'), findsNothing);
    expect(descriptionText(tester), isEmpty);
    await tester.tap(find.widgetWithText(FilterChip, 'Standup'));
    await tester.pump();
    expect(descriptionText(tester), 'Standup');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsNothing);
  });

  testWidgets('description arrows and enter pick a chip without saving', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final standup = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, 'Standup'),
    );
    expect(standup.selected, isFalse);
    expect(standup.side?.color, Paper.clay);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(descriptionText(tester), 'Standup');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsNothing);
  });

  testWidgets('empty description enter takes the first chip', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    expect(descriptionText(tester), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(descriptionText(tester), 'Standup');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsNothing);
  });

  testWidgets('empty description tab takes the first chip', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    expect(descriptionText(tester), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(descriptionText(tester), 'Standup');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsNothing);
  });

  testWidgets('description tab commits a highlighted chip', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(descriptionText(tester), 'Standup');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsNothing);
  });

  testWidgets('changing day lands on Description', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.tap(find.byKey(const ValueKey('duration')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    final yesterday = formatYmd(
      harnessToday().subtract(const Duration(days: 1)),
    );
    if (find.byKey(ValueKey(yesterday)).evaluate().isEmpty) {
      await tester.tap(find.byTooltip(Copy.prevWeek));
      await tester.pump();
      await tester.pump();
    }
    await tester.tap(find.byKey(ValueKey(yesterday)));
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
  });

  testWidgets('duration remembers the project and category pair', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        categories: [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
          TaskCategory(id: 'c2', projectId: 'p1', name: 'Meet', active: true),
        ],
      ),
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4, 'p1:c2': 2},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastDurationByPair: const {'p1:c1': 15, 'p1:c2': 90},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Tickets'],
          'p1:c2': ['Standup'],
        },
        globalRecent: const ['Tickets'],
      ),
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '15m',
    );
    await tester.enterText(find.byKey(const ValueKey('category')), 'Meet');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '1:30',
    );
  });

  testWidgets('save commits a typed project without Tab', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(
      db: db,
      projects: [
        Project(id: 'p1', name: 'Core', active: true),
        Project(id: 'p2', name: 'Extra', active: true),
      ],
      categories: [
        TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
        TaskCategory(id: 'c2', projectId: 'p2', name: 'Build', active: true),
      ],
    );
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      projects: [
        Project(id: 'p1', name: 'Core', active: true),
        Project(id: 'p2', name: 'Extra', active: true),
      ],
    );
    await tester.enterText(find.byKey(const ValueKey('project')), 'Extra');
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Wrote the minutes',
    );
    await tester.pump();
    await tapSave(tester);
    expect(repo.created, contains('Wrote the minutes'));
    expect(repo.createdProjectIds, ['p2']);
    await settleLogged(tester);
  });

  testWidgets('a project change drops a category that does not exist there', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        projects: [
          Project(id: 'p1', name: 'Core', active: true),
          Project(id: 'p2', name: 'Extra', active: true),
        ],
        categories: [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
          TaskCategory(id: 'c2', projectId: 'p2', name: 'Design', active: true),
          TaskCategory(id: 'c3', projectId: 'p2', name: 'Review', active: true),
        ],
      ),
      projects: [
        Project(id: 'p1', name: 'Core', active: true),
        Project(id: 'p2', name: 'Extra', active: true),
      ],
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('category')))
          .controller
          ?.text,
      'Build',
    );
    await tester.enterText(find.byKey(const ValueKey('project')), 'Extra');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('category')))
          .controller
          ?.text,
      isEmpty,
    );
  });

  testWidgets('prime skips last category when last project is gone', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        projects: [Project(id: 'p2', name: 'Extra', active: true)],
        categories: [
          TaskCategory(id: 'c1', projectId: 'p2', name: 'Design', active: true),
          TaskCategory(id: 'c2', projectId: 'p2', name: 'Review', active: true),
        ],
      ),
      projects: [Project(id: 'p2', name: 'Extra', active: true)],
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 90,
        lastUsedAt: const {},
        recentByPair: const {},
        globalRecent: const [],
      ),
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('project')))
          .controller
          ?.text,
      'Extra',
    );
    // c1 exists on Extra too; must not keep the old project's category id.
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('category')))
          .controller
          ?.text,
      isEmpty,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('category')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
  });

  testWidgets('amending a row keeps duration when the category changes', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(
        db: db,
        categories: [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
          TaskCategory(id: 'c2', projectId: 'p1', name: 'Meet', active: true),
        ],
      ),
      dayEntries: [testEntry(minutes: 60)],
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4, 'p1:c2': 2},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastDurationByPair: const {'p1:c1': 15, 'p1:c2': 90},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Tickets'],
          'p1:c2': ['Standup'],
        },
        globalRecent: const ['Tickets'],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('e1')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.amending), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '1h',
    );
    await tester.enterText(find.byKey(const ValueKey('category')), 'Meet');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '1h',
    );
  });

  testWidgets('add mode leaves the description blank for the chips', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    expect(find.text(Copy.adding), findsOneWidget);
    expect(descriptionText(tester), isEmpty);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Standup'))
          .selected,
      isFalse,
    );
  });

  testWidgets('the only category is selected when none was last used', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      personal: Personalization(
        projectCounts: const {'p1': 1},
        categoryCounts: const {},
        lastProjectId: 'p1',
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup'],
        },
        globalRecent: const ['Standup'],
      ),
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('category')))
          .controller
          ?.text,
      'Build',
    );
    expect(descriptionText(tester), isEmpty);
  });

  testWidgets('a truncated description keeps the rest in a wrapping tooltip', (
    tester,
  ) async {
    const long =
        'The minutes ran rather longer than the meeting, which had already gone on, and then they continued in the same vein.';
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      dayEntries: [
        testEntry(id: 'short', description: 'Yes'),
        testEntry(id: 'long', description: long),
      ],
    );
    expect(find.byTooltip('Yes'), findsNothing);
    final tooltip = tester.widget<Tooltip>(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == long,
      ),
    );
    expect(tooltip.constraints?.maxWidth, 320);
  });

  testWidgets('save writes a new row and undo removes it', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await fillEntry(tester);
    await tapSave(tester);
    expect(repo.created, contains('Wrote the minutes'));
    expect(descriptionText(tester), isEmpty);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(find.text(Copy.logged), findsWidgets);
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    expect(repo.deleted, isNotEmpty);
    await settleLogged(tester);
  });

  testWidgets('undo surfaces a delete error', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await fillEntry(tester);
    await tapSave(tester);
    expect(find.text(Copy.logged), findsWidgets);
    expect(find.text(Copy.undo), findsOneWidget);
    repo.deleteThrows = Exception('offline');
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump(Motion.short);
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.deleted, isNotEmpty);
    expect(find.text(Copy.error), findsWidgets);
    await settleLogged(tester);
  });

  testWidgets('save shows the row immediately while the write is in flight', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..createBlock = Completer<void>();
    addTearDown(() {
      final block = repo.createBlock;
      if (block != null && !block.isCompleted) block.complete();
    });
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await fillEntry(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pump();
    expect(find.text('Wrote the minutes'), findsWidgets);
    expect(find.text(Copy.emptyDay), findsNothing);
    expect(find.text(Copy.logged), findsWidgets);
    expect(find.text(Copy.undo), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-entry')))
          .onPressed,
      isNotNull,
    );
    repo.createBlock!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, contains('Wrote the minutes'));
    await settleLogged(tester);
  });

  testWidgets('a failed save rolls back the optimistic row', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)
      ..createBlock = Completer<void>()
      ..createThrows = Exception('write-failed');
    addTearDown(() {
      final block = repo.createBlock;
      if (block != null && !block.isCompleted) block.complete();
    });
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await fillEntry(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('save-entry')));
    await tester.tap(find.byKey(const ValueKey('save-entry')));
    await tester.pump();
    expect(find.text('Wrote the minutes'), findsWidgets);
    repo.createBlock!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Wrote the minutes'), findsNothing);
    expect(find.text(Copy.emptyDay), findsOneWidget);
    expect(find.text(Copy.error), findsOneWidget);
    await settleLogged(tester);
  });

  testWidgets('duplicate shows a second row immediately while writing', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..createBlock = Completer<void>();
    addTearDown(() {
      final block = repo.createBlock;
      if (block != null && !block.isCompleted) block.complete();
    });
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.duplicate));
    await tester.pump();
    // The copy matches the source field for field. It still has to appear
    // before createEntry returns, as its own card.
    expect(find.byKey(const ValueKey('entry-card-e1')), findsOneWidget);
    expect(find.byKey(const ValueKey('entry-card-pending-1')), findsOneWidget);
    expect(find.text(Copy.undo), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('save-entry')))
          .onPressed,
      isNotNull,
    );
    repo.createBlock!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, contains('Standup and tickets'));
    await settleLogged(tester);
  });

  testWidgets('a loading week does not paint 0:00', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      openComposeForm: false,
      extra: [
        weekEntriesProvider.overrideWith(
          (ref) => const AsyncLoading<List<TimeEntry>>(),
        ),
      ],
    );
    expect(find.text('0:00'), findsNothing);
    expect(find.byTooltip(Copy.weekShort), findsNothing);
    expect(find.byTooltip(Copy.prevWeek), findsOneWidget);
  });

  testWidgets('a failed older edit leaves the newer text on the card', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final block = Completer<void>();
    final repo = MemoryRepo(db: db)
      ..updateBlock = block
      ..updateFailRemaining = 1;
    addTearDown(() {
      if (!block.isCompleted) block.complete();
    });
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Older line',
    );
    await tapSave(tester);
    await tester.pump();
    await tester.tap(find.text('Older line'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Newer line',
    );
    await tapSave(tester);
    await tester.pump();
    block.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Newer line'), findsWidgets);
    expect(find.text('Standup and tickets'), findsNothing);
    expect(find.text('Older line'), findsNothing);
    expect(repo.updated, ['Newer line']);
    await settleLogged(tester);
  });

  testWidgets('a failed undo puts the bumped duration back', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry(description: 'Palette work', minutes: 60)],
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Palette work'],
        },
        frequentByPair: const {},
        globalRecent: const ['Palette work'],
      ),
    );
    final add = paletteCard(tester, 'Palette work');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2h'), findsWidgets);
    repo.updateFailRemaining = 1;
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('2h'), findsWidgets);
    expect(repo.updated, hasLength(1));
    await settleLogged(tester);
  });

  testWidgets('edit does not show the saving caption', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Edited the minutes',
    );
    await tapSave(tester);
    await tester.pump(Motion.page);
    expect(repo.updated, contains('Edited the minutes'));
    expect(find.byKey(const ValueKey('saving-entry')), findsNothing);
    await settleLogged(tester);
  });

  testWidgets('edit after focused compose does not throw', (tester) async {
    // Regression: beginEdit used to mutate shared TextEditingControllers while
    // the page compose TextFields were still mounted, racing Flutter web
    // TextInput.updateConfig (Null check operator used on a null value).
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(db: db),
      dayEntries: [testEntry()],
    );
    await tester.tap(find.byKey(const ValueKey('description')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(find.text(Copy.amending), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .controller
          ?.text,
      'Standup and tickets',
    );
  });

  testWidgets('save warns when the description is missing', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.pump();
    expect(descriptionText(tester), isEmpty);
    await tapSave(tester);
    expect(
      find.text(missingFieldsMessage(const [RequiredField.description])),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
  });

  testWidgets('save warns when the description is too short', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.enterText(find.byKey(const ValueKey('description')), 'ab');
    await tapSave(tester);
    expect(find.text(Copy.shortDescription), findsOneWidget);
    expect(find.text(Copy.missingDescriptionOnly), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
  });

  testWidgets('save warns when the typed project name matches nothing', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await tester.enterText(find.byKey(const ValueKey('project')), 'zzzz');
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Wrote the minutes',
    );
    await tapSave(tester);
    expect(
      find.text(
        missingFieldsMessage(const [
          RequiredField.project,
          RequiredField.category,
        ]),
      ),
      findsOneWidget,
    );
    expect(repo.created, isEmpty);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('project')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
  });

  testWidgets('save warns when the day would exceed twenty-four hours', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      dayEntries: [testEntry(minutes: 1440)],
    );
    await fillEntry(tester);
    await tapSave(tester);
    expect(find.text(Copy.dayTooLong), findsOneWidget);
  });

  testWidgets('duplicate warns when the day would exceed twenty-four hours', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry(minutes: 1440)],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.duplicate));
    await tester.pump();
    expect(find.text(Copy.dayTooLong), findsOneWidget);
    expect(repo.created, isEmpty);
  });

  testWidgets('save surfaces a repo error', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..createThrows = Exception('write-failed');
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await fillEntry(tester);
    await tapSave(tester);
    expect(find.text(Copy.error), findsOneWidget);
    await settleLogged(tester);
  });

  testWidgets('edit updates a row and cancel leaves the form', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(find.text(Copy.amending), findsOneWidget);
    expect(find.byKey(const ValueKey('inline-edit-e1')), findsNothing);
    // Palette stays available behind the modal; no Something else chip.
    expect(find.byKey(const ValueKey('compose-chip')), findsNothing);
    expect(find.byKey(const ValueKey('cancel-edit')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    final descriptionField = tester.widget<TextField>(
      find.byKey(const ValueKey('description')),
    );
    expect(descriptionField.controller?.selection.baseOffset, 0);
    expect(
      descriptionField.controller?.selection.extentOffset,
      'Standup and tickets'.length,
    );
    expect(find.byKey(const ValueKey('editor-card')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Edited the minutes',
    );
    await tapSave(tester);
    await tester.pump(Motion.page);
    expect(repo.updated, contains('Edited the minutes'));
    expect(find.text(Copy.logged), findsWidgets);
    expect(find.text(Copy.amending), findsNothing);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.text(Copy.adding), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .controller
          ?.text,
      isEmpty,
    );
    await settleLogged(tester);

    await tester.tap(find.text('Edited the minutes'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.amending), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.amending), findsNothing);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.text(Copy.adding), findsOneWidget);
    expect(find.byKey(const ValueKey('cancel-edit')), findsNothing);

    await tester.tap(find.text('Edited the minutes'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.tap(find.byKey(const ValueKey('cancel-edit')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.amending), findsNothing);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.text(Copy.adding), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .controller
          ?.text,
      isEmpty,
    );
  });

  testWidgets('delete sits on the logged row without a menu', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    expect(find.byTooltip(Copy.entryActions), findsNothing);
    expect(find.byTooltip(Copy.delete), findsOneWidget);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    expect(repo.deleted, contains('e1'));
    expect(find.text(Copy.deletedLabel), findsOneWidget);
  });

  testWidgets('edit modal Delete soft-deletes the row', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('delete-entry')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delete-entry')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(repo.deleted, contains('e1'));
    // No confirm: the card has folded away and the toast offers it back.
    expect(find.text(Copy.goneUndo), findsOneWidget);
    expect(find.byKey(const ValueKey('e1')), findsNothing);
  });

  testWidgets('cancel edit restores the pair duration', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup'],
        },
        globalRecent: const ['Standup'],
      ),
      dayEntries: [testEntry(minutes: 180)],
    );
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '3h',
    );
    await tester.tap(find.byKey(const ValueKey('cancel-edit')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.text(Copy.adding), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '1h',
    );
  });

  testWidgets('cancel and save on an edit give compose its draft back', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      dayEntries: [testEntry(minutes: 180)],
    );
    String fieldText(String key) =>
        tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Half a thought',
    );
    final draftMinutes = fieldText('duration');
    for (final finish in ['cancel', 'save']) {
      await tester.tap(find.text('Standup and tickets'));
      await tester.pump();
      await tester.pump(Motion.page);
      expect(fieldText('description'), 'Standup and tickets');
      if (finish == 'cancel') {
        await tester.tap(find.byKey(const ValueKey('cancel-edit')));
      } else {
        await tapSave(tester);
      }
      await tester.pump();
      await tester.pump(Motion.page);
      expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
      expect(fieldText('description'), 'Half a thought', reason: finish);
      expect(fieldText('duration'), draftMinutes, reason: finish);
    }
    await settleLogged(tester);
  });

  testWidgets('duplicate and delete act on a listed row', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.duplicate));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, contains('Standup and tickets'));
    expect(find.text(Copy.undo), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('e1')),
        matching: find.byTooltip(Copy.delete),
      ),
    );
    await tester.pump();
    expect(repo.deleted, contains('e1'));
    expect(find.text(Copy.deletedLabel), findsOneWidget);
    expect(find.byTooltip(Copy.undelete), findsOneWidget);
    // Undo only: no countdown spinner on the deleted card.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('e1')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    final shaded = tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const ValueKey('e1')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(shaded.color, Paper.mist);
    expect(find.text(Copy.deleted), findsNothing);
    await tester.tap(find.byTooltip(Copy.undelete));
    await tester.pump();
    expect(find.text(Copy.deletedLabel), findsNothing);
    expect(find.byTooltip(Copy.delete), findsWidgets);
    expect(repo.created.where((d) => d == 'Standup and tickets').length, 1);
    expect(repo.updated, contains('Standup and tickets'));
    await settleLogged(tester);
  });

  testWidgets('undelete waits for delete then writes the row back', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..deleteBlock = Completer<void>();
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    expect(repo.deleted, isEmpty);
    await tester.tap(find.byTooltip(Copy.undelete));
    await tester.pump();
    expect(repo.created, isEmpty);
    expect(repo.updated, isEmpty);
    repo.deleteBlock!.complete();
    await tester.pump();
    await tester.pump();
    expect(repo.deleted, contains('e1'));
    expect(repo.updated, contains('Standup and tickets'));
    expect(repo.created, isEmpty);
  });

  testWidgets('duplicate surfaces a repo error', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..createThrows = Exception('dup-failed');
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.duplicate));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(Copy.error), findsOneWidget);
    await settleLogged(tester);
  });

  testWidgets(
    'Copy Usual Day counts every weekday; Copy Usual weekday does not',
    (tester) async {
      final db = await seedWorkspace();
      final day = harnessToday();
      await pumpTimesheet(
        tester,
        db: db,
        auth: FakeAuth(user: FakeUser()),
        history: [
          testEntry(
            id: 'h1',
            workDate: formatYmd(day.subtract(const Duration(days: 1))),
          ),
          testEntry(
            id: 'h2',
            workDate: formatYmd(day.subtract(const Duration(days: 8))),
          ),
        ],
      );
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('usual-day')))
            .onPressed,
        isNotNull,
      );
      expect(find.text(Copy.copyUsualWeekday(day.weekday)), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('usual-weekday-hint')),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.byTooltip(Copy.usualWeekdayEmpty(day.weekday)),
        findsOneWidget,
      );
      final usual = tester.getTopLeft(find.byKey(const ValueKey('usual-day')));
      final named = tester.getTopLeft(
        find.byKey(const ValueKey('usual-weekday-hint')),
      );
      final last = tester.getTopLeft(
        find.byKey(const ValueKey('copy-last-day')),
      );
      expect(named.dx, greaterThan(usual.dx));
      expect(last.dx, greaterThan(named.dx));
    },
  );

  testWidgets('usual day confirms writes and can replace existing rows', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      history: usualHistory(),
      dayEntries: [testEntry()],
    );

    await tapCopyDay(tester, Copy.copyUsualDay);
    await tapDialog(tester, Copy.cancel);
    expect(repo.created, isEmpty);

    await tapCopyDay(tester, Copy.copyUsualDay);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('deal-add')), findsOneWidget);
    // Every usual row is already on the day, so Add would change nothing.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('deal-add')))
          .onPressed,
      isNull,
    );
    expect(find.textContaining(Copy.nothingToAdd), findsOneWidget);
    expect(find.widgetWithText(TextButton, Copy.replace), findsOneWidget);
    await tapDialog(tester, Copy.cancel);
    expect(repo.created, isEmpty);

    repo.created.clear();
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tapDialog(tester, Copy.replace);
    expect(repo.deleted, contains('e1'));
    expect(repo.created, isNotEmpty);
    await settleLogged(tester);
  });

  testWidgets('usual day writes at once when the day is empty', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      history: usualHistory(),
    );
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('deal-add')), findsNothing);
    expect(find.text(Copy.replace), findsNothing);
    expect(repo.created, isNotEmpty);
    expect(find.text(Copy.logged), findsWidgets);
    await settleLogged(tester);
  });

  testWidgets('usual day shows the rows while the write is in flight', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..createBlock = Completer<void>();
    addTearDown(() {
      final block = repo.createBlock;
      if (block != null && !block.isCompleted) block.complete();
    });
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      history: usualHistory(),
    );
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tester.pump();
    // The rows are on the page, so the copy buttons take another tap
    // while the batch write is still in flight.
    expect(find.text('Standup and tickets'), findsWidgets);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('usual-day')))
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('copy-last-day')))
          .onPressed,
      isNotNull,
    );
    repo.createBlock!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, isNotEmpty);
    await settleLogged(tester);
  });

  testWidgets('usual day does not replace when no matching project remains', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    final day = harnessToday();
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
      history: [
        TimeEntry(
          id: 'h1',
          tenantId: 't1',
          uid: 'u1',
          workDate: formatYmd(day.subtract(const Duration(days: 7))),
          projectId: 'gone',
          categoryId: 'c1',
          projectName: 'Gone',
          categoryName: 'Build',
          description: 'Old work',
          durationMinutes: 480,
          editableUntil: DateTime.utc(2099, 1, 1),
          createdAt: DateTime.utc(2026, 8, 1),
          updatedAt: DateTime.utc(2026, 8, 1),
        ),
        TimeEntry(
          id: 'h2',
          tenantId: 't1',
          uid: 'u1',
          workDate: formatYmd(day.subtract(const Duration(days: 14))),
          projectId: 'gone',
          categoryId: 'c1',
          projectName: 'Gone',
          categoryName: 'Build',
          description: 'Old work',
          durationMinutes: 480,
          editableUntil: DateTime.utc(2099, 1, 1),
          createdAt: DateTime.utc(2026, 8, 1),
          updatedAt: DateTime.utc(2026, 8, 1),
        ),
      ],
    );
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tapDialog(tester, Copy.replace);
    expect(repo.deleted, isEmpty);
    expect(find.text(Copy.noProjects), findsWidgets);
  });

  testWidgets('usual day restore writes when replace create fails', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..createFailRemaining = 1;
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
      history: usualHistory(),
    );
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tapDialog(tester, Copy.replace);
    expect(repo.deleted, contains('e1'));
    expect(repo.restored, contains('e1'));
    expect(repo.created, contains('Standup and tickets'));
    expect(find.text(Copy.error), findsWidgets);
  });

  testWidgets('replace does not restore after a partial write', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..succeedCreates = 1;
    final day = harnessToday();
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry(description: 'Keep me')],
      history: [
        testEntry(
          id: 'y1',
          workDate: formatYmd(day.subtract(const Duration(days: 1))),
          description: 'Alpha work',
        ),
        testEntry(
          id: 'y2',
          workDate: formatYmd(day.subtract(const Duration(days: 1))),
          description: 'Beta work',
        ),
      ],
    );
    await tapCopyDay(tester, Copy.copyLastDayLabel);
    await tapDialog(tester, Copy.replace);
    expect(repo.deleted, contains('e1'));
    expect(repo.created, ['Alpha work']);
    expect(find.text(Copy.error), findsWidgets);
  });

  testWidgets('usual day warns when no matching project remains', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    final day = harnessToday();
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      history: [
        TimeEntry(
          id: 'h1',
          tenantId: 't1',
          uid: 'u1',
          workDate: formatYmd(day.subtract(const Duration(days: 7))),
          projectId: 'gone',
          categoryId: 'c1',
          projectName: 'Gone',
          categoryName: 'Build',
          description: 'Old work',
          durationMinutes: 480,
          editableUntil: DateTime.utc(2099, 1, 1),
          createdAt: DateTime.utc(2026, 8, 1),
          updatedAt: DateTime.utc(2026, 8, 1),
        ),
        TimeEntry(
          id: 'h2',
          tenantId: 't1',
          uid: 'u1',
          workDate: formatYmd(day.subtract(const Duration(days: 14))),
          projectId: 'gone',
          categoryId: 'c1',
          projectName: 'Gone',
          categoryName: 'Build',
          description: 'Old work',
          durationMinutes: 480,
          editableUntil: DateTime.utc(2099, 1, 1),
          createdAt: DateTime.utc(2026, 8, 1),
          updatedAt: DateTime.utc(2026, 8, 1),
        ),
      ],
    );
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.noProjects), findsWidgets);
  });

  testWidgets('copy last working day writes yesterday and empty copy warns', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      history: usualHistory(),
    );
    await tapCopyDay(tester, Copy.copyLastDayLabel);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('deal-add')), findsNothing);
    expect(repo.created, contains('Standup and tickets'));
    await settleLogged(tester);
  });

  testWidgets('copy last working day warns when there is no past day', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tapCopyDay(tester, Copy.copyLastDayLabel);
    await tester.pump();
    expect(find.text(Copy.noCopyDay), findsOneWidget);
  });

  testWidgets('usual day ignores incomplete compose draft and still writes', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)
      ..categoriesByProjectThrows = Exception('batch-unavailable');
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      history: usualHistory(),
    );
    // Primed project, empty description — incomplete "A new thing" draft.
    expect(find.byKey(const ValueKey('description')), findsOneWidget);
    expect(descriptionText(tester), isEmpty);
    await tapCopyDay(tester, Copy.copyUsualDay);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.error), findsNothing);
    expect(repo.created, isNotEmpty);
    expect(find.text(Copy.logged), findsWidgets);
    await settleLogged(tester);
  });

  testWidgets(
    'usual day Add appends without declined toast when draft is complete',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(db: db)
        ..categoriesByProjectThrows = Exception('batch-unavailable');
      await pumpTimesheet(
        tester,
        db: db,
        auth: auth,
        repo: repo,
        history: usualHistory(),
        dayEntries: [testEntry(description: 'Keep me')],
      );
      await fillEntry(tester, text: 'Draft already filled');
      await tapCopyDay(tester, Copy.copyUsualDay);
      await tester.pump();
      await tester.pump(Motion.page);
      expect(find.byKey(const ValueKey('deal-add')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('deal-add')));
      await tester.pump();
      await tester.pump(Motion.page);
      expect(find.text(Copy.error), findsNothing);
      expect(repo.created, isNotEmpty);
      await settleLogged(tester);
    },
  );

  testWidgets('duration keeps a partial 1 while typing', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.tap(find.byKey(const ValueKey('duration')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('duration')), '1');
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '1',
    );
  });

  testWidgets('save refuses a duration that does not parse', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await fillEntry(tester);
    await tester.enterText(find.byKey(const ValueKey('duration')), 'nope');
    await tapSave(tester);
    expect(find.text(Copy.badDuration), findsWidgets);
  });

  testWidgets('control-enter saves the row', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    await fillEntry(tester, text: 'From the keys');
    await tester.tap(find.byKey(const ValueKey('description')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, contains('From the keys'));
    await settleLogged(tester);
  });

  testWidgets('next week is not yet; last week is closed', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.tap(find.byTooltip(Copy.nextWeek));
    await tester.pump();
    expect(find.text(Copy.locked), findsNothing);
    expect(find.text(Copy.futureDayLater), findsOneWidget);
    expect(find.byKey(const ValueKey('save-entry')), findsNothing);

    // Back to this week, then two more: the selected day is 14 days old,
    // past the eight-day lock.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byTooltip(Copy.prevWeek));
      await tester.pump();
    }
    expect(find.text(Copy.locked), findsOneWidget);

    await tester.tap(find.byTooltip(Copy.nextWeek));
    await tester.pump();
    final chip = find.widgetWithText(FilterChip, 'Standup');
    if (chip.evaluate().isNotEmpty) {
      await tester.tap(chip.first, warnIfMissed: false);
      await tester.pump();
    }
  });

  testWidgets('timesheet does not surface timezone', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(tester, db: db, auth: auth, repo: repo);
    expect(find.text('UTC'), findsNothing);
    expect(find.text(Copy.timezoneHint), findsNothing);
    expect(repo.timezoneWrites, 0);
  });

  testWidgets('an incomplete description enter stays on description', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastProjectId: 'p1',
        lastCategoryId: 'c1',
        lastDurationMinutes: 60,
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup', 'Retro'],
        },
        globalRecent: const ['Standup'],
      ),
    );
    final description = tester.widget<TextField>(
      find.byKey(const ValueKey('description')),
    );
    expect(description.maxLines, 1);
    expect(description.textInputAction, TextInputAction.done);
    expect(description.enableIMEPersonalizedLearning, isFalse);
    await tester.enterText(find.byKey(const ValueKey('description')), 'ab');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text(Copy.shortDescription), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('description')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isFalse,
    );
  });

  testWidgets('a finished day does not keep stand-down chrome', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      member: testMember(
        expectedMinutes: const {
          'mon': 480,
          'tue': 480,
          'wed': 480,
          'thu': 480,
          'fri': 480,
          'sat': 480,
          'sun': 480,
        },
      ),
      dayEntries: [testEntry(minutes: 480)],
    );
    // Stand-down is a toast on first cross, not persistent day chrome.
    expect(find.text(Copy.dayComplete), findsNothing);
  });

  testWidgets('timesheet shows loading while entries are pending', (
    tester,
  ) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          extra: [
            dayEntriesProvider.overrideWith(
              (ref) => const AsyncLoading<List<TimeEntry>>(),
            ),
          ],
        ),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    // The shell stays up. Only the day ledger waits.
    expect(find.byTooltip(Copy.prevWeek), findsOneWidget);
    expect(find.byKey(const ValueKey('day-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('day-entries-loading')), findsOneWidget);
    expect(find.text(Copy.emptyDay), findsNothing);
  });

  testWidgets('changing day keeps the week strip and heading', (tester) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final today = harnessToday();
    final todayYmd = formatYmd(today);
    final other = weekDates(today).firstWhere((d) => formatYmd(d) != todayYmd);
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          dayEntries: [testEntry(description: 'Shown today')],
          extra: [
            dayEntriesProvider.overrideWith((ref) {
              final day = formatYmd(ref.watch(selectedDayProvider));
              if (day == todayYmd) {
                return AsyncData([testEntry(description: 'Shown today')]);
              }
              return const AsyncLoading<List<TimeEntry>>();
            }),
          ],
        ),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Shown today'), findsOneWidget);
    expect(find.byTooltip(Copy.prevWeek), findsOneWidget);
    await tester.tap(find.byKey(ValueKey(formatYmd(other))));
    await tester.pump();
    expect(find.byTooltip(Copy.prevWeek), findsOneWidget);
    expect(find.byKey(const ValueKey('day-title')), findsOneWidget);
    expect(find.byKey(ValueKey(formatYmd(other))), findsOneWidget);
    // On Monday every other chip in the open week is a future day, which
    // uses the "not yet" slot instead of the entries spinner.
    if (other.isAfter(today)) {
      expect(find.byKey(const ValueKey('empty')), findsOneWidget);
    } else {
      expect(find.byKey(const ValueKey('day-entries-loading')), findsOneWidget);
    }
    expect(find.text(Copy.emptyDay), findsNothing);
    expect(find.text('Shown today'), findsNothing);
  });

  testWidgets('timesheet shows an entries error', (tester) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          extra: [
            dayEntriesProvider.overrideWith(
              (ref) => AsyncError<List<TimeEntry>>(
                Exception('day-down'),
                StackTrace.empty,
              ),
            ),
          ],
        ),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    expect(find.text(Copy.error), findsWidgets);
  });

  testWidgets('timesheet keeps fetching when projects fail to load', (
    tester,
  ) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          extra: [
            assignedProjectsProvider.overrideWith((ref) async* {
              throw Exception('projects-down');
            }),
          ],
        ),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    expect(find.text(Copy.fetchingProjects), findsOneWidget);
    expect(find.text(Copy.noProjects), findsNothing);
    expect(find.text(Copy.error), findsNothing);
  });

  testWidgets('switching tenant resets the primed form', (tester) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        profile: testProfile(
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
        ),
        child: Consumer(
          builder: (context, ref, _) {
            return Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => ref
                        .read(selectedTenantIdProvider.notifier)
                        .select('t2'),
                    child: const Text('switch-tenant'),
                  ),
                  const Expanded(child: TimesheetScreen()),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await openCompose(tester);
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Draft for the other ledger',
    );
    await tester.pump();
    expect(descriptionText(tester), 'Draft for the other ledger');
    await tester.tap(find.text('switch-tenant'));
    await tester.pump();
    await tester.pump();
    expect(descriptionText(tester), isEmpty);
    expect(find.byKey(const ValueKey('cancel-edit')), findsNothing);
  });

  testWidgets('changing day cancels an in-progress edit', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth, dayEntries: [testEntry()]);
    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('cancel-edit')), findsOneWidget);
    expect(descriptionText(tester), 'Standup and tickets');
    // Escape cancels the amend modal (strip taps are under the barrier).
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('cancel-edit')), findsNothing);
    final yesterday = formatYmd(
      harnessToday().subtract(const Duration(days: 1)),
    );
    if (find.byKey(ValueKey(yesterday)).evaluate().isEmpty) {
      await tester.tap(find.byTooltip(Copy.prevWeek));
      await tester.pump();
      await tester.pump();
    }
    await tester.tap(find.byKey(ValueKey(yesterday)));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('cancel-edit')), findsNothing);
    expect(descriptionText(tester), isEmpty);
  });

  testWidgets('Often Logged card logs a ranked combo in one tap', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Palette work'],
        },
        frequentByPair: const {},
        globalRecent: const ['Palette work'],
      ),
    );
    expect(find.byKey(const ValueKey('palette')), findsOneWidget);
    expect(find.text(Copy.palette), findsOneWidget);
    final add = paletteCard(tester, 'Palette work');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, contains('Palette work'));
    expect(find.text('Palette work'), findsWidgets);
    await settleLogged(tester);
  });
  testWidgets(
    'Often Logged card bumps duration on an exact combo already on the day',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(db: db);
      await pumpTimesheet(
        tester,
        db: db,
        auth: auth,
        repo: repo,
        dayEntries: [testEntry(description: 'Palette work', minutes: 60)],
        personal: Personalization(
          projectCounts: const {'p1': 4},
          categoryCounts: const {'p1:c1': 4},
          lastDurationByPair: const {'p1:c1': 60},
          lastUsedAt: const {},
          recentByPair: const {
            'p1:c1': ['Palette work'],
          },
          frequentByPair: const {},
          globalRecent: const ['Palette work'],
        ),
      );
      final add = paletteCard(tester, 'Palette work');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // One row still; duration bumped 60+60; celebrate lands on the row.
      expect(find.text('Palette work'), findsWidgets);
      expect(repo.updated, contains('Palette work'));
      expect(repo.created, isEmpty);
      expect(find.byType(SuccessBurst), findsWidgets);
      expect(find.text(Copy.undo), findsOneWidget);
      await tester.tap(find.text(Copy.undo));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.updated.length, greaterThanOrEqualTo(2));
      await settleLogged(tester);
    },
  );

  testWidgets(
    'Often Logged card refuses when the day would exceed twenty-four hours',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(db: db);
      await pumpTimesheet(
        tester,
        db: db,
        auth: auth,
        repo: repo,
        dayEntries: [testEntry(description: 'Palette work', minutes: 1400)],
        personal: Personalization(
          projectCounts: const {'p1': 4},
          categoryCounts: const {'p1:c1': 4},
          lastDurationByPair: const {'p1:c1': 60},
          lastUsedAt: const {},
          recentByPair: const {
            'p1:c1': ['Palette work'],
          },
          frequentByPair: const {},
          globalRecent: const ['Palette work'],
        ),
      );
      final add = paletteCard(tester, 'Palette work');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pump();
      expect(find.text(Copy.dayTooLong), findsOneWidget);
      expect(repo.updated, isEmpty);
      expect(repo.created, isEmpty);
    },
  );

  testWidgets(
    'reduced motion still completes Often Logged add without hanging timers',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(db: db);
      await pumpTimesheet(
        tester,
        db: db,
        auth: auth,
        repo: repo,
        personal: Personalization(
          projectCounts: const {'p1': 4},
          categoryCounts: const {'p1:c1': 4},
          lastDurationByPair: const {'p1:c1': 60},
          lastUsedAt: const {},
          recentByPair: const {
            'p1:c1': ['Palette work'],
          },
          frequentByPair: const {},
          globalRecent: const ['Palette work'],
        ),
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      final add = paletteCard(tester, 'Palette work');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(repo.created, contains('Palette work'));
      expect(find.text('Palette work'), findsWidgets);
      await settleLogged(tester);
    },
  );

  testWidgets('small compose keeps the form inline above Often logged', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      surface: kPhoneSurface,
      openComposeForm: false,
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Palette work'],
        },
        frequentByPair: const {},
        globalRecent: const ['Palette work'],
      ),
    );
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('compose-open')), findsNothing);
    expect(find.byKey(const ValueKey('form')), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('form'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('palette'))).dy),
    );
  });

  testWidgets('wide compose keeps the form inline without a sheet', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth, openComposeForm: true);
    expect(find.byKey(const ValueKey('editor-sheet')), findsNothing);
    expect(find.byKey(const ValueKey('form')), findsOneWidget);
  });

  for (final size in const [Size(390, 900), Size(1280, 900)]) {
    testWidgets('A new thing: tapping Description focuses it and typing '
        'saves (${size.width.toInt()}px)', (tester) async {
      final db = await seedWorkspace();
      final repo = MemoryRepo(
        db: db,
        projects: [Project(id: 'p1', name: 'Core', active: true)],
        categories: [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
        ],
      );
      await pumpTimesheet(
        tester,
        db: db,
        auth: FakeAuth(user: FakeUser()),
        repo: repo,
        projects: [Project(id: 'p1', name: 'Core', active: true)],
        surface: size,
        openComposeForm: true,
      );
      await openCompose(tester);
      // Let the compact sheet finish sliding in.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byKey(const ValueKey('project')), 'Core');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('category')), 'Build');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();

      final field = find.byKey(const ValueKey('description'));
      await tester.ensureVisible(field);
      await tester.pump();
      // A real tap, through hit testing, not enterText's shortcut.
      await tester.tap(field, warnIfMissed: true);
      await tester.pump();
      final editable = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(editable.focusNode.hasFocus, isTrue);
      expect(editable.readOnly, isFalse);
      tester.testTextInput.enterText('Wrote the minutes');
      await tester.pump();
      expect(editable.controller.text, 'Wrote the minutes');
      await tapSave(tester);
      expect(repo.created, contains('Wrote the minutes'));
      await settleLogged(tester);
    });
  }

  testWidgets('wide: only Often logged scrolls; compose stays put', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: const Size(1280, 900),
    );
    final scroll = find.byKey(const ValueKey('palette-scroll'));
    expect(scroll, findsOneWidget);
    expect(
      find.descendant(of: scroll, matching: find.byKey(const ValueKey('form'))),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('form')),
        matching: find.byType(Scrollable),
      ),
      findsNothing,
    );
  });

  testWidgets('wide: Often logged fits two cards across the log column', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: const Size(1280, 900),
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup', 'Retro'],
        },
        frequentByPair: const {},
        globalRecent: const ['Standup', 'Retro'],
      ),
    );
    final palette = find.byKey(const ValueKey('palette'));
    final cards = find.descendant(
      of: palette,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey &&
            '${(widget.key! as ValueKey).value}'.startsWith('combo-dashed-'),
      ),
    );
    expect(cards, findsNWidgets(2));
    final oftenTime = tester.widget<Text>(
      find.descendant(of: palette, matching: find.text('1h')).first,
    );
    expect(oftenTime.style?.fontFamily, CardType.durationFamily);
    expect(oftenTime.style?.fontWeight, FontWeight.w700);
    expect(oftenTime.style?.color, Paper.ink);
    expect(oftenTime.style?.fontSize, 13);
    final rects = [tester.getRect(cards.at(0)), tester.getRect(cards.at(1))]
      ..sort((a, b) => a.left.compareTo(b.left));
    expect(rects[0].width, closeTo(PageWidth.comboCard, 1));
    expect(rects[1].width, closeTo(PageWidth.comboCard, 1));
    expect((rects[0].top - rects[1].top).abs(), lessThan(1));
    expect(rects[1].left, greaterThan(rects[0].right));
    final log = tester.getRect(find.byKey(const ValueKey('timesheet-log')));
    expect(log.width, PageWidth.timesheetForm);
    expect(rects[1].right, lessThanOrEqualTo(log.right));
  });

  testWidgets('logged cards share one width, including a short last row', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      dayEntries: [
        testEntry(id: 'e1', description: 'One'),
        testEntry(id: 'e2', description: 'Two'),
        testEntry(id: 'e3', description: 'Three'),
        testEntry(id: 'e4', description: 'Four'),
        testEntry(
          id: 'e5',
          description: 'Alone',
          projectId: 'p2',
          projectName: 'Other',
        ),
      ],
    );
    final group = tester.getSize(
      find.byKey(const ValueKey('project-group-p1')),
    );
    // The group pads 10 on each side. Cards share one width across as many
    // slots as [PageWidth.loggedCardColumns] allows.
    final inner = group.width - 20;
    const gap = PageWidth.comboGap;
    final columns = PageWidth.loggedCardColumns(inner);
    final widths = [
      for (final id in ['e1', 'e2', 'e3', 'e4', 'e5'])
        tester.getSize(find.byKey(ValueKey('entry-card-$id'))).width,
    ];
    expect(widths[0] * columns + gap * (columns - 1), closeTo(inner, 1));
    expect(widths[3], closeTo(widths[0], 1));
    // A project with one card stays at that width. It does not fill the group.
    expect(widths[4], closeTo(widths[0], 1));
  });

  testWidgets('logged section has no panel behind it', (tester) async {
    final db = await seedWorkspace(includeTodayEntry: true);
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
    );
    expect(find.byKey(const ValueKey('timesheet-day')), findsOneWidget);
    expect(find.byKey(const ValueKey('day-drop-surface')), findsNothing);
  });

  testWidgets('compose leaves a double gap before the duration row', (
    tester,
  ) async {
    final db = await seedWorkspace();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      openComposeForm: true,
    );
    final gap = tester.getSize(
      find.byKey(const ValueKey('compose-duration-gap')),
    );
    expect(gap.height, 12);
  });

  testWidgets('narrow edit opens the scale editor modal', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final entry = testEntry();
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      dayEntries: [entry],
      surface: kPhoneSurface,
      openComposeForm: false,
    );
    await tester.tap(find.byKey(ValueKey(entry.id)));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(find.byKey(ValueKey('inline-edit-${entry.id}')), findsNothing);
    expect(find.byKey(const ValueKey('compose-chip')), findsNothing);
    expect(find.text(Copy.amendingShort), findsOneWidget);
  });

  testWidgets('wide edit opens a modal and keeps palette visible', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final entry = testEntry();
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      dayEntries: [entry],
      personal: Personalization(
        projectCounts: const {'p1': 4},
        categoryCounts: const {'p1:c1': 4},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Standup and tickets'],
        },
        frequentByPair: const {},
        globalRecent: const ['Standup and tickets'],
      ),
    );
    await tester.tap(find.byKey(ValueKey(entry.id)));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byKey(const ValueKey('editor-sheet')), findsOneWidget);
    expect(find.byKey(ValueKey('inline-edit-${entry.id}')), findsNothing);
    expect(find.text(Copy.amending), findsOneWidget);
    expect(find.byKey(const ValueKey('palette')), findsOneWidget);
    expect(find.byKey(const ValueKey('compose-chip')), findsNothing);
    // Wide compose card yields to the modal (no duplicate fields).
    expect(find.byKey(const ValueKey('adding-label')), findsNothing);
  });

  testWidgets(
    'compose Add bumps duration on an exact combo already on the day',
    (tester) async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(db: db);
      await pumpTimesheet(
        tester,
        db: db,
        auth: auth,
        repo: repo,
        dayEntries: [testEntry(description: 'Compose twin', minutes: 30)],
      );
      await fillEntry(tester, text: 'Compose twin');
      await tester.enterText(find.byKey(const ValueKey('duration')), '0:30');
      await tester.pump();
      await tapSave(tester);
      expect(repo.created, isEmpty);
      expect(repo.updated, contains('Compose twin'));
      expect(find.text(Copy.undo), findsOneWidget);
      await settleLogged(tester);
    },
  );

  testWidgets('delete folds the card in ~200ms and toasts Gone. Undo?', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    final before = tester.getSize(find.byKey(const ValueKey('e1')));
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    expect(find.text(Copy.goneUndo), findsOneWidget);
    // No countdown spinner on the folding card (19 Oct 2026): delete is too
    // quick for one to read, so the card just folds.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('collapse-e1')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    // A second tap cannot delete twice: the delete button is gone.
    expect(find.byTooltip(Copy.delete), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.getSize(find.byKey(const ValueKey('collapse-e1')));
    expect(mid.height, inExclusiveRange(0, before.height));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byKey(const ValueKey('e1')), findsNothing);
    expect(repo.deleted, ['e1']);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byKey(const ValueKey('e1')), findsNothing);
  });

  testWidgets('a deleted card leaves no gap; Undo puts it back in place', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [
        testEntry(),
        testEntry(id: 'e2', description: 'Second row'),
      ],
    );
    Offset at(String id) => tester.getTopLeft(find.byKey(ValueKey(id)));
    // Delete whichever card comes first; the other must slide into its slot.
    final e1First = at('e1').dx < at('e2').dx || at('e1').dy < at('e2').dy;
    final gone = e1First ? 'e1' : 'e2';
    final kept = e1First ? 'e2' : 'e1';
    final goneAt = at(gone);
    final keptAt = at(kept);
    await hoverEntryActions(tester, id: gone);
    await tester.tap(find.byKey(ValueKey('delete-$gone')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    // Toast still up, yet the kept card already sits in the gone one's slot.
    expect(find.text(Copy.goneUndo), findsOneWidget);
    expect(find.byKey(ValueKey('collapse-$gone')), findsNothing);
    expect(at(kept), goneAt);
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(at(gone), goneAt);
    expect(at(kept), keptAt);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
  });

  testWidgets('Undo in the toast unfolds the card again', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('e1')), findsNothing);
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Reverse animation: on its way back.
    expect(find.byKey(const ValueKey('e1')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byKey(const ValueKey('e1')), findsOneWidget);
    expect(find.byTooltip(Copy.delete), findsWidgets);
  });

  testWidgets('Undo on the last row of a group survives the live echoes', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final deleted = Completer<void>();
    final restored = Completer<void>();
    final repo = MemoryRepo(db: db)
      ..deleteBlock = deleted
      ..updateBlock = restored;
    var live = [testEntry()];
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      extra: [dayEntriesProvider.overrideWith((ref) => AsyncData(live))],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimesheetScreen)),
    );
    Future<void> echo(List<TimeEntry> rows) async {
      live = rows;
      container.invalidate(dayEntriesProvider);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    // In the tree is not enough: a folded row stays there at zero height.
    Future<void> expectShown() async {
      await tester.pump(const Duration(milliseconds: 300));
      final row = find.byKey(const ValueKey('collapse-e1'));
      expect(tester.getSize(row).height, greaterThan(0));
    }

    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('e1')), findsNothing);
    // Undo while the delete is still in flight: back at once.
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expectShown();
    // Delete lands and echoes; the restore has not.
    deleted.complete();
    await tester.pump();
    await echo(const []);
    await expectShown();
    // Restore lands and echoes.
    restored.complete();
    await tester.pump();
    await echo([testEntry()]);
    await expectShown();
    expect(repo.updated, contains('Standup and tickets'));
    await tester.pump(const Duration(seconds: 6));
    await expectShown();
  });

  testWidgets('Gone Undo still restores a click after the 5s grace', (
    tester,
  ) async {
    // Live: Undo clicked ~5s after delete found the toast already gone, so
    // nothing ran (no save_entry, no warning). Undo must outlive the grace.
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    var live = [testEntry()];
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      extra: [dayEntriesProvider.overrideWith((ref) => AsyncData(live))],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimesheetScreen)),
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    // Delete echoes; grace ends and the row leaves the list.
    live = const [];
    container.invalidate(dayEntriesProvider);
    await tester.pump(const Duration(seconds: 7));
    await tester.pump();
    expect(find.byKey(const ValueKey('collapse-e1')), findsNothing);
    expect(find.text(Copy.goneUndo), findsWidgets);
    await tester.tap(find.text(Copy.undo).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final row = find.byKey(const ValueKey('collapse-e1'));
    expect(tester.getSize(row).height, greaterThan(0));
    expect(repo.updated, contains('Standup and tickets'));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Gone Undo still restores after the action toast expires', (
    tester,
  ) async {
    // Pass 9 on 797dfa4: Harbor "Mobile QA pass9-375" (mfjKK2BvGv0yxRBHuPJ1)
    // was saved at 18:17:28 and edited to 75m at 18:17:54 Asia/Manila;
    // delete_entry POST 200 at 18:18:12 wrote deletedAt. No save_entry
    // followed. The 10s toast was the only Undo after the 5s fold grace,
    // so a click at expiry never reached the server and Fri stayed at 0h.
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    var live = [testEntry()];
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      extra: [dayEntriesProvider.overrideWith((ref) => AsyncData(live))],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimesheetScreen)),
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    live = const [];
    container.invalidate(dayEntriesProvider);
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.byKey(const ValueKey('gone-undo')), findsOneWidget);
    expect(find.text(Copy.vanishedBringItBack), findsOneWidget);
    expect(find.byKey(const ValueKey('collapse-e1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('gone-undo-action')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.getSize(find.byKey(const ValueKey('collapse-e1'))).height,
      greaterThan(0),
    );
    expect(repo.updated, contains('Standup and tickets'));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Gone Undo restores before the member snapshot arrives', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    final members = StreamController<TenantMember?>();
    addTearDown(members.close);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      extra: [memberProvider.overrideWith((ref) => members.stream)],
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.getSize(find.byKey(const ValueKey('collapse-e1'))).height,
      greaterThan(0),
    );
    expect(repo.updated, contains('Standup and tickets'));
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Gone Undo keeps the row if save_entry fails', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db)..updateFailRemaining = 1;
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump();
    expect(
      tester.getSize(find.byKey(const ValueKey('collapse-e1'))).height,
      greaterThan(0),
    );
    expect(find.text(Copy.error), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Gone Undo paints the overlay while entries are still loading', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    var live = [testEntry()];
    var loading = false;
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: repo,
      extra: [
        dayEntriesProvider.overrideWith((ref) {
          if (loading) return const AsyncLoading<List<TimeEntry>>();
          return AsyncData(live);
        }),
      ],
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TimesheetScreen)),
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    loading = true;
    container.invalidate(dayEntriesProvider);
    await tester.pump();
    await tester.tap(find.text(Copy.undo));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('day-entries-loading')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('collapse-e1'))).height,
      greaterThan(0),
    );
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('reduced motion: delete is instant', (tester) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      repo: MemoryRepo(db: db),
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    await tester.tap(find.byTooltip(Copy.delete));
    await tester.pump();
    expect(find.byKey(const ValueKey('e1')), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a future day has one label, in the empty-day slot', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    await tester.tap(find.byTooltip(Copy.nextWeek));
    await tester.pump();
    expect(find.text(Copy.futureDayLater), findsOneWidget);
    expect(find.text(Copy.emptyDay), findsNothing);
    final label = tester.widget<Text>(find.byKey(const ValueKey('empty')));
    expect(label.data, Copy.futureDayLater);
  });

  testWidgets('a future day on a large screen keeps the log column empty', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(tester, db: db, auth: auth);
    final title = tester.getTopLeft(find.byKey(const ValueKey('day-title')));
    final score = tester.getTopLeft(find.byKey(const ValueKey('day-score')));
    final empty = tester.getTopLeft(find.byKey(const ValueKey('empty')));
    final log = tester.getRect(find.byKey(const ValueKey('timesheet-log')));
    final day = tester.getTopLeft(find.byKey(const ValueKey('timesheet-day')));

    final tomorrow = addDays(harnessToday(), 1);
    if (find.byKey(ValueKey(formatYmd(tomorrow))).evaluate().isEmpty) {
      await tester.tap(find.byTooltip(Copy.nextWeek));
      await tester.pump();
    }
    await tester.tap(find.byKey(ValueKey(formatYmd(tomorrow))));
    await tester.pump();

    expect(find.text(Copy.futureDay), findsOneWidget);
    expect(find.byKey(const ValueKey('form')), findsNothing);
    expect(find.byKey(const ValueKey('save-entry')), findsNothing);
    final titleAfter = tester.getTopLeft(
      find.byKey(const ValueKey('day-title')),
    );
    expect(titleAfter.dx, closeTo(title.dx, 0.5));
    expect(titleAfter.dy, closeTo(title.dy, 0.5));
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('day-score'))).dx,
      closeTo(score.dx, 0.5),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('empty'))).dx,
      closeTo(empty.dx, 0.5),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('timesheet-day'))).dx,
      closeTo(day.dx, 0.5),
    );
    final reserved = tester.getRect(find.byKey(const ValueKey('timesheet-log')));
    expect(reserved.left, closeTo(log.left, 0.5));
    expect(reserved.width, PageWidth.timesheetForm);
    expect(reserved.width, log.width);
  });

  testWidgets('a future day says not yet while entries are still loading', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      extra: [
        dayEntriesProvider.overrideWith(
          (ref) => const AsyncLoading<List<TimeEntry>>(),
        ),
      ],
    );
    await tester.tap(find.byTooltip(Copy.nextWeek));
    await tester.pump();
    expect(find.text(Copy.futureDayLater), findsOneWidget);
    expect(find.byKey(const ValueKey('day-entries-loading')), findsNothing);
    expect(find.text(Copy.emptyDay), findsNothing);
  });

  testWidgets('a future day says not yet before the member snapshot', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final members = StreamController<TenantMember?>();
    addTearDown(members.close);
    await pumpTimesheet(
      tester,
      db: db,
      auth: auth,
      extra: [memberProvider.overrideWith((ref) => members.stream)],
    );
    await tester.tap(find.byTooltip(Copy.nextWeek));
    await tester.pump();
    expect(find.text(Copy.futureDayLater), findsOneWidget);
    expect(find.byKey(const ValueKey('day-entries-loading')), findsNothing);
  });

  group('Add names the missing required fields', () {
    bool focused(WidgetTester tester, String key) =>
        tester
            .widget<TextField>(find.byKey(ValueKey(key)))
            .focusNode
            ?.hasFocus ??
        false;

    Future<MemoryRepo> fillAndSave(
      WidgetTester tester, {
      required String project,
      required String category,
      required String description,
    }) async {
      final db = await seedWorkspace();
      // Two categories, so a sole one is not auto-picked.
      await db.collection('tenants/t1/projects/p1/categories').doc('c2').set({
        'name': 'Design',
        'active': true,
        'tenantId': 't1',
        'projectId': 'p1',
      });
      final repo = MemoryRepo(
        db: db,
        categories: [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
          TaskCategory(id: 'c2', projectId: 'p1', name: 'Design', active: true),
        ],
      );
      await pumpTimesheet(
        tester,
        db: db,
        auth: FakeAuth(user: FakeUser()),
        repo: repo,
        personal: Personalization.empty(),
      );
      await openCompose(tester);
      await tester.enterText(find.byKey(const ValueKey('project')), project);
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      // Category stays disabled until a project is chosen.
      if (project.isNotEmpty) {
        await tester.enterText(
          find.byKey(const ValueKey('category')),
          category,
        );
        await tester.pump();
      }
      await tester.enterText(
        find.byKey(const ValueKey('description')),
        description,
      );
      await tester.pump();
      await tapSave(tester);
      return repo;
    }

    final cases = <(String, String, String, List<RequiredField>, String)>[
      (
        '',
        '',
        'Wrote the minutes',
        [RequiredField.project, RequiredField.category],
        'project',
      ),
      ('Core', '', 'Wrote the minutes', [RequiredField.category], 'category'),
      ('Core', 'Build', '', [RequiredField.description], 'description'),
      (
        '',
        '',
        '',
        [
          RequiredField.project,
          RequiredField.category,
          RequiredField.description,
        ],
        'project',
      ),
      (
        'Core',
        '',
        '',
        [RequiredField.category, RequiredField.description],
        'category',
      ),
    ];
    for (final (project, category, description, missing, focus) in cases) {
      testWidgets('missing ${missing.map((f) => f.name).join('+')}', (
        tester,
      ) async {
        final repo = await fillAndSave(
          tester,
          project: project,
          category: category,
          description: description,
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('save-entry')))
              .onPressed,
          isNotNull,
        );
        expect(find.text(missingFieldsMessage(missing)), findsOneWidget);
        expect(focused(tester, focus), isTrue);
        expect(repo.created, isEmpty);
        await settleLogged(tester);
      });
    }

    testWidgets('complete input still adds', (tester) async {
      final repo = await fillAndSave(
        tester,
        project: 'Core',
        category: 'Build',
        description: 'Wrote the minutes',
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.created, contains('Wrote the minutes'));
      await settleLogged(tester);
    });
  });
}
