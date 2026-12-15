import 'dart:async';

import 'package:bearabletimesheet/domain/duration_scale.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/tz.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/calm_dialog.dart';
import 'package:bearabletimesheet/widgets/duration_field.dart';
import 'package:bearabletimesheet/widgets/success_burst.dart';
import 'package:bearabletimesheet/widgets/week_strip.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('week strip marks overtime when logged over expected', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        WeekStrip(
          selected: DateTime(2026, 8, 24),
          onSelect: (_) {},
          days: [
            WeekDaySummary(
              date: DateTime(2026, 8, 24),
              loggedMinutes: 510,
              expectedMinutes: 480,
              locked: false,
            ),
          ],
        ),
      ),
    );
    expect(find.byTooltip(Copy.overtime), findsOneWidget);
  });

  testWidgets('small week strip uses a one-letter day and drops the hours', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final selected = DateTime(2026, 8, 25);
    await tester.pumpWidget(
      wrap(
        WeekStrip(
          selected: selected,
          onSelect: (_) {},
          days: [
            WeekDaySummary(
              date: DateTime(2026, 8, 24),
              loggedMinutes: 30,
              expectedMinutes: 480,
              locked: false,
            ),
            WeekDaySummary(
              date: selected,
              loggedMinutes: 90,
              expectedMinutes: 480,
              locked: false,
            ),
          ],
        ),
      ),
    );
    expect(find.text('Mon'), findsNothing);
    expect(find.text('Tue'), findsNothing);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('T'), findsOneWidget);
    expect(find.text('0:30'), findsNothing);
    expect(find.text('1:30'), findsNothing);
    expect(tester.widget<Text>(find.text('T')).semanticsLabel, 'Tue');
    expect(
      (tester.getTopLeft(find.text('T')).dy -
              tester.getTopLeft(find.text('25')).dy)
          .abs(),
      lessThan(8),
    );
  });

  testWidgets('week strip strengthens selected day label and hours', (
    tester,
  ) async {
    final selected = DateTime(2026, 8, 25);
    await tester.pumpWidget(
      wrap(
        WeekStrip(
          selected: selected,
          onSelect: (_) {},
          days: [
            WeekDaySummary(
              date: DateTime(2026, 8, 24),
              loggedMinutes: 30,
              expectedMinutes: 480,
              locked: false,
            ),
            WeekDaySummary(
              date: selected,
              loggedMinutes: 90,
              expectedMinutes: 480,
              locked: false,
            ),
          ],
        ),
      ),
    );
    TextStyle? styleOf(String text) =>
        tester.widget<Text>(find.text(text)).style;
    expect(styleOf('Tue')?.fontWeight, FontWeight.w700);
    expect(styleOf('25')?.fontWeight, FontWeight.w700);
    expect(styleOf('1:30')?.fontWeight, FontWeight.w700);
    expect(styleOf('Tue')?.fontFamily, 'SourceSans3Bold');
    expect(styleOf('25')?.fontFamily, 'SourceSans3Bold');
    expect(styleOf('1:30')?.fontFamily, 'SourceSans3Bold');
    expect(styleOf('1:30')?.color, Paper.ink);
    expect(
      styleOf('1:30')?.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(styleOf('Mon')?.fontWeight, isNot(FontWeight.w700));
    expect(styleOf('0:30')?.fontWeight, isNot(FontWeight.w700));
    expect(styleOf('0:30')?.color, Paper.mute);
    expect(styleOf('Mon')?.fontFamily, isNot('SourceSans3Bold'));
    expect(styleOf('24')?.fontFamily, isNot('SourceSans3Bold'));
  });

  testWidgets('week strip rings the calendar today on its date', (
    tester,
  ) async {
    final today = DateTime(2026, 8, 25);
    await tester.pumpWidget(
      wrap(
        WeekStrip(
          selected: today,
          today: today,
          onSelect: (_) {},
          days: [
            WeekDaySummary(
              date: DateTime(2026, 8, 24),
              loggedMinutes: 0,
              expectedMinutes: 480,
              locked: false,
            ),
            WeekDaySummary(
              date: today,
              loggedMinutes: 60,
              expectedMinutes: 480,
              locked: false,
            ),
          ],
        ),
      ),
    );
    expect(find.text(Copy.today), findsNothing);
    final ring = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('today-badge')),
    );
    final ringDeco = ring.decoration as BoxDecoration;
    expect(ringDeco.shape, BoxShape.circle);
    expect(ringDeco.color, isNull);
    expect(ringDeco.border?.top.color, Paper.clay);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('today-badge')),
        matching: find.text('25'),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.text('25')).semanticsLabel,
      '25, ${Copy.today}',
    );
    final todayBox = tester.widget<AnimatedContainer>(
      find
          .descendant(
            of: find.byKey(const ValueKey('2026-08-25')),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    final todayDeco = todayBox.decoration! as BoxDecoration;
    expect(todayDeco.color, Paper.mist);
    expect(todayDeco.boxShadow, isNotEmpty);
    final otherBox = tester.widget<AnimatedContainer>(
      find
          .descendant(
            of: find.byKey(const ValueKey('2026-08-24')),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    final otherDeco = otherBox.decoration! as BoxDecoration;
    expect(otherDeco.color, Colors.transparent);
    expect(otherDeco.boxShadow, isEmpty);
    expect(
      tester.getSize(find.byKey(const ValueKey('2026-08-25'))).height,
      closeTo(
        tester.getSize(find.byKey(const ValueKey('2026-08-24'))).height,
        0.5,
      ),
    );
    final burst = tester.widget<SuccessBurst>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('today-badge')),
            matching: find.byType(SuccessBurst),
          )
          .first,
    );
    expect(burst.play, isFalse);
  });

  testWidgets('selected day is raised and today is only a ring', (
    tester,
  ) async {
    final today = DateTime(2026, 8, 26);
    final selected = DateTime(2026, 8, 24);
    await tester.pumpWidget(
      wrap(
        WeekStrip(
          selected: selected,
          today: today,
          onSelect: (_) {},
          days: [
            WeekDaySummary(
              date: selected,
              loggedMinutes: 0,
              expectedMinutes: 480,
              locked: false,
            ),
            WeekDaySummary(
              date: today,
              loggedMinutes: 0,
              expectedMinutes: 480,
              locked: false,
            ),
          ],
        ),
      ),
    );
    BoxDecoration deco(String ymd) =>
        tester
                .widget<AnimatedContainer>(
                  find
                      .descendant(
                        of: find.byKey(ValueKey(ymd)),
                        matching: find.byType(AnimatedContainer),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;
    final picked = deco('2026-08-24');
    expect(picked.color, Paper.mist);
    expect(picked.boxShadow, isNotEmpty);
    final todayOnly = deco('2026-08-26');
    expect(todayOnly.color, Colors.transparent);
    expect(todayOnly.boxShadow, isEmpty);
    expect(find.text(Copy.today), findsNothing);
    final ring = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('today-badge')),
    );
    expect((ring.decoration as BoxDecoration).shape, BoxShape.circle);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('2026-08-24')),
        matching: find.byKey(const ValueKey('today-badge')),
      ),
      findsNothing,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('2026-08-26'))).height,
      closeTo(
        tester.getSize(find.byKey(const ValueKey('2026-08-24'))).height,
        0.5,
      ),
    );
    expect(
      tester.widget<Text>(find.text('24')).style?.fontWeight,
      FontWeight.w700,
    );
    expect(
      tester.widget<Text>(find.text('26')).style?.fontWeight,
      isNot(FontWeight.w700),
    );
  });

  testWidgets('week strip celebrates when a short day becomes complete', (
    tester,
  ) async {
    var logged = 400;
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            return Column(
              children: [
                WeekStrip(
                  selected: DateTime(2026, 8, 24),
                  onSelect: (_) {},
                  days: [
                    WeekDaySummary(
                      date: DateTime(2026, 8, 24),
                      loggedMinutes: logged,
                      expectedMinutes: 480,
                      locked: false,
                    ),
                  ],
                ),
                TextButton(
                  onPressed: () => setState(() => logged = 480),
                  child: const Text('fill'),
                ),
              ],
            );
          },
        ),
      ),
    );
    expect(find.byTooltip(Copy.overtime), findsNothing);
    await tester.tap(find.text('fill'));
    await tester.pump();
    await tester.pump(Motion.hold);
    expect(find.byType(SuccessBurst), findsOneWidget);
  });

  testWidgets('week strip selects a day and paints a hole', (tester) async {
    DateTime? selected;
    final monday = DateTime(2026, 8, 24);
    await tester.pumpWidget(
      wrap(
        WeekStrip(
          selected: monday,
          onSelect: (d) => selected = d,
          days: [
            WeekDaySummary(
              date: monday,
              loggedMinutes: 60,
              expectedMinutes: 480,
              locked: false,
            ),
            WeekDaySummary(
              date: monday.add(const Duration(days: 1)),
              loggedMinutes: 0,
              expectedMinutes: 0,
              locked: true,
            ),
            WeekDaySummary(
              date: monday.add(const Duration(days: 2)),
              loggedMinutes: 0,
              expectedMinutes: 0,
              locked: false,
            ),
          ],
        ),
      ),
    );
    expect(find.byTooltip(Copy.weekShort), findsOneWidget);
    expect(find.byTooltip(Copy.weekLocked), findsOneWidget);
    expect(find.byTooltip(Copy.weekIdle), findsOneWidget);
    expect(find.text('1:00'), findsOneWidget);
    expect(find.text('0:00'), findsWidgets);
    await tester.tap(find.text('25'));
    expect(selected, DateTime(2026, 8, 25));
  });

  testWidgets('week strip leaves hours blank while they are unknown', (
    tester,
  ) async {
    final monday = DateTime(2026, 8, 24);
    WeekStrip strip({required int? logged, required Key key}) {
      return WeekStrip(
        key: key,
        selected: monday,
        onSelect: (_) {},
        days: [
          WeekDaySummary(
            date: monday,
            loggedMinutes: logged,
            expectedMinutes: 480,
            locked: false,
          ),
        ],
      );
    }

    await tester.pumpWidget(
      wrap(
        Column(
          children: [
            strip(logged: null, key: const ValueKey('loading-strip')),
            strip(logged: 0, key: const ValueKey('empty-strip')),
          ],
        ),
      ),
    );
    expect(find.text('0:00'), findsOneWidget);
    expect(find.byTooltip(Copy.weekShort), findsOneWidget);
    double heightOf(Key stripKey) {
      return tester
          .getSize(
            find.descendant(
              of: find.byKey(stripKey),
              matching: find.byKey(const ValueKey('2026-08-24')),
            ),
          )
          .height;
    }

    expect(
      heightOf(const ValueKey('loading-strip')),
      closeTo(heightOf(const ValueKey('empty-strip')), 0.5),
    );
  });

  testWidgets('duration field parses 1:30 to 90 minutes', (tester) async {
    var minutes = 60;
    final controller = TextEditingController(text: '1:00');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            return DurationField(
              controller: controller,
              focusNode: focus,
              minutes: minutes,
              onMinutes: (v) => setState(() => minutes = v),
            );
          },
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('duration')), '1:30');
    await tester.pump();
    expect(minutes, 90);
    expect(formatDurationMinutes(minutes), '1:30');
    expect(find.byTooltip(Copy.durationMore), findsOneWidget);
    expect(find.byTooltip(Copy.durationLess), findsOneWidget);
    expect(find.byKey(const ValueKey('duration-slider')), findsOneWidget);
    expect(find.byKey(const ValueKey('duration-presets')), findsNothing);
    expect(find.byKey(const ValueKey('duration-readout')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .controller
          ?.text,
      '1:30',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    expect(minutes, 105);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .focusNode
          ?.hasFocus,
      isTrue,
    );
    await tester.tap(find.byIcon(Icons.remove));
    await tester.pump();
    expect(minutes, 90);
  });

  testWidgets('duration typing 1 stays 1 until commit', (tester) async {
    var minutes = 60;
    final controller = TextEditingController(text: '1h');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            return DurationField(
              controller: controller,
              focusNode: focus,
              minutes: minutes,
              onMinutes: (v) => setState(() => minutes = v),
            );
          },
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('duration')), '1');
    await tester.pump();
    expect(controller.text, '1');
    expect(minutes, 60);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('duration')))
          .enableIMEPersonalizedLearning,
      isFalse,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(minutes, 75);
    expect(controller.text, formatDurationMinutes(75));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(minutes, 60);
  });

  testWidgets('duration focus selects the whole value', (tester) async {
    final controller = TextEditingController(text: '1h');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      wrap(
        DurationField(
          controller: controller,
          focusNode: focus,
          minutes: 60,
          onMinutes: (_) {},
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    expect(controller.selection.baseOffset, 0);
    expect(controller.selection.extentOffset, 2);
  });

  testWidgets('duration slider caps at 8h; text and nudges do not', (
    tester,
  ) async {
    var minutes = 540;
    final controller = TextEditingController(text: '9h');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            return DurationField(
              controller: controller,
              focusNode: focus,
              minutes: minutes,
              onMinutes: (v) => setState(() => minutes = v),
            );
          },
        ),
      ),
    );
    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('duration-slider')),
    );
    // Position 0..1 on the piecewise scale; the far end is the 8h cap.
    expect(slider.max, 1);
    expect(slider.value, 1);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    expect(minutes, 555);
    expect(controller.text, formatDurationMinutes(555));
    minutes = 480;
    controller.text = formatDurationMinutes(480);
    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            return DurationField(
              controller: controller,
              focusNode: focus,
              minutes: minutes,
              onMinutes: (v) => setState(() => minutes = v),
            );
          },
        ),
      ),
    );
    await tester.pump();
    expect(
      tester
          .widget<Slider>(find.byKey(const ValueKey('duration-slider')))
          .value,
      minutesToPosition(480),
    );
    await tester.tap(find.byIcon(Icons.remove));
    await tester.pump();
    expect(minutes, 465);
    expect(
      tester
          .widget<Slider>(find.byKey(const ValueKey('duration-slider')))
          .value,
      minutesToPosition(465),
    );
  });

  testWidgets('empty, loading, bear mark, and calm alert render', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        ListView(
          children: const [
            EmptyScene(message: Copy.emptyDay),
            LoadingScene(),
            BearMark(size: 40),
            CalmAlert(
              title: Copy.usualDay,
              body: 'preview',
              actions: [Text('Confirm')],
            ),
          ],
        ),
      ),
    );
    expect(find.text(Copy.emptyDay), findsOneWidget);
    expect(find.byType(PixelSpinner), findsWidgets);
    expect(find.byType(PixelSpinner), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);
  });

  testWidgets('loading scene is the spinner and its count, no copy', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const LoadingScene()));
    expect(find.byType(PixelSpinner), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(find.text('10'), findsOneWidget);
    expect(find.text(Copy.error), findsNothing);
  });

  testWidgets('calm dialog fades in and motion tokens are used', (
    tester,
  ) async {
    expect(Motion.short.inMilliseconds, 220);
    expect(Paper.canvas.toARGB32(), 0xFFF3EEE4);
    expect(Paper.success.toARGB32(), 0xFF4A7C56);
    expect(Paper.warning.toARGB32(), 0xFF9E3F36);
    expect(browserTimeZone(), 'UTC');
    expect(Motion.page.inMilliseconds, 250);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) {
            return TextButton(
              onPressed: () {
                unawaited(
                  showCalmDialog<bool>(
                    context: context,
                    builder: (_) => CalmAlert(
                      title: 'Usual day',
                      body: 'preview',
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Confirm'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('open'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('preview'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pump(const Duration(milliseconds: 600));
  });
}
