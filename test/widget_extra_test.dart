import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/duration_field.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:bearabletimesheet/widgets/ranked_combobox.dart';
import 'package:bearabletimesheet/widgets/success_burst.dart';
import 'package:bearabletimesheet/widgets/week_strip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('week strip marks a complete day and expected-zero with hours', (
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
              loggedMinutes: 480,
              expectedMinutes: 480,
              locked: false,
            ),
            WeekDaySummary(
              date: DateTime(2026, 8, 25),
              loggedMinutes: 30,
              expectedMinutes: 0,
              locked: false,
            ),
          ],
        ),
      ),
    );
    expect(find.byTooltip(Copy.weekComplete), findsOneWidget);
    expect(find.byTooltip(Copy.weekIdle), findsOneWidget);
    expect(find.text('8:00'), findsOneWidget);
    expect(find.text('0:30'), findsOneWidget);
  });

  testWidgets('week strip clears celebration when a complete day falls short', (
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
                TextButton(
                  onPressed: () => setState(() => logged = 200),
                  child: const Text('empty'),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('fill'));
    await tester.pump();
    await tester.pump(Motion.hold);
    await tester.tap(find.text('empty'));
    await tester.pump();
    expect(find.byTooltip(Copy.weekShort), findsOneWidget);
  });

  testWidgets('duration field submits on done', (tester) async {
    var submitted = 0;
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
              onSubmitted: () => submitted++,
            );
          },
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('duration')), '2:00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(minutes, 120);
    expect(submitted, 1);
  });

  testWidgets('success burst plays on first frame', (tester) async {
    await tester.pumpWidget(
      wrap(const SuccessBurst(play: true, child: Text('burst'))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('burst'), findsOneWidget);
  });

  testWidgets('tapping a ranked option selects it', (tester) async {
    String? id;
    var submitted = 0;
    await tester.pumpWidget(
      wrap(
        RankedCombobox(
          label: 'Project',
          items: rankPickerItems([
            RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
          ]),
          focusNode: FocusNode(),
          controller: TextEditingController(),
          onSelected: (item) => id = item?.id,
          onSubmitted: () => submitted++,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Bake');
    await tester.pump();
    await tester.tap(find.text('Bake Core').last);
    await tester.pump();
    expect(id, 'core');
    expect(submitted, 1);
  });

  testWidgets('paper toasts cover success, warning, clear, and actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) {
            return Column(
              children: [
                TextButton(
                  onPressed: () => showPaperToast(
                    context,
                    message: 'ok',
                    kind: PaperToastKind.success,
                  ),
                  child: const Text('ok'),
                ),
                TextButton(
                  onPressed: () => showPaperToast(
                    context,
                    message: 'bad',
                    kind: PaperToastKind.warning,
                    clear: true,
                    action: SnackBarAction(label: 'Undo', onPressed: () {}),
                  ),
                  child: const Text('bad'),
                ),
                TextButton(
                  onPressed: () => showPaperToast(context, message: 'plain'),
                  child: const Text('plain'),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('ok'));
    await tester.pump();
    expect(find.text('ok'), findsWidgets);
    await tester.tap(find.text('bad'));
    await tester.pump();
    expect(find.text('bad'), findsWidgets);
    await tester.tap(find.text('plain'));
    await tester.pump();
    expect(find.text('plain'), findsWidgets);
  });

  testWidgets(
    'a success toast still leaves after the host scaffold is swapped',
    (tester) async {
      var page = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: StatefulBuilder(
              builder: (context, setState) {
                return AnimatedSwitcher(
                  duration: Motion.page,
                  layoutBuilder: Motion.stackedSwitcher,
                  child: Scaffold(
                    key: ValueKey(page),
                    body: page == 0
                        ? TextButton(
                            onPressed: () {
                              showPaperToast(
                                context,
                                message: Copy.workspaceExists,
                                kind: PaperToastKind.success,
                              );
                              setState(() => page = 1);
                            },
                            child: const Text('create'),
                          )
                        : const Text('shell'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('create'));
      await tester.pump();
      expect(find.text(Copy.workspaceExists), findsOneWidget);
      await tester.pump(Motion.page);
      expect(find.text('shell'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text(Copy.workspaceExists), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text(Copy.workspaceExists), findsNothing);
    },
  );

  testWidgets('every toast kind hugs its words and sits in the middle', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) {
            return Column(
              children: [
                TextButton(
                  onPressed: () => showPaperToast(
                    context,
                    message: 'Noted.',
                    kind: PaperToastKind.success,
                  ),
                  child: const Text('success'),
                ),
                TextButton(
                  onPressed: () => showPaperToast(
                    context,
                    message: 'That declined to stay.',
                    kind: PaperToastKind.warning,
                  ),
                  child: const Text('warning'),
                ),
                TextButton(
                  onPressed: () => showPaperToast(
                    context,
                    message: 'Noted.',
                    action: SnackBarAction(label: 'Undo', onPressed: () {}),
                  ),
                  child: const Text('undo'),
                ),
              ],
            );
          },
        ),
      ),
    );

    Future<void> expectHug(String label, String message) async {
      await tester.tap(find.text(label));
      await tester.pump();
      final banner = find
          .ancestor(of: find.text(message), matching: find.byType(Material))
          .first;
      final size = tester.getSize(banner);
      final screen = tester.getSize(find.byType(Scaffold));
      expect(size.width, lessThan(screen.width / 2));
      expect(tester.getCenter(banner).dx, closeTo(screen.width / 2, 1));
    }

    await expectHug('success', 'Noted.');
    await expectHug('warning', 'That declined to stay.');
    await expectHug('undo', 'Noted.');
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('a snackbar toast hugs its words when there is no overlay', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Theme(
            data: ThemeData(useMaterial3: true),
            child: Material(
              child: ScaffoldMessenger(
                child: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => showPaperToast(
                        context,
                        message: 'Noted.',
                        kind: PaperToastKind.success,
                      ),
                      child: const Text('go'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));

    expect(find.byType(SnackBar), findsOneWidget);
    final banner = find
        .ancestor(of: find.text('Noted.'), matching: find.byType(Material))
        .first;
    final size = tester.getSize(banner);
    final screen = tester.getSize(find.byType(Scaffold));
    expect(size.width, lessThan(screen.width / 2));
    expect(tester.getCenter(banner).dx, closeTo(screen.width / 2, 1));
  });

  testWidgets('a long toast wraps instead of spanning the page', (
    tester,
  ) async {
    const message =
        'That declined to stay. Unfortunate, but there it is. '
        'The rest keeps going so this must wrap rather than span the page.';
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPaperToast(context, message: message),
            child: const Text('long'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('long'));
    await tester.pump();

    final banner = find
        .ancestor(of: find.text(message), matching: find.byType(Material))
        .first;
    final size = tester.getSize(banner);
    final screen = tester.getSize(find.byType(Scaffold));
    expect(size.width, greaterThan(400));
    expect(size.width, lessThanOrEqualTo(480));
    expect(size.width, lessThan(screen.width - 32));
    expect(tester.getCenter(banner).dx, closeTo(screen.width / 2, 1));
  });

  testWidgets('toasts leave after a second unless they offer an action', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) {
            return Column(
              children: [
                TextButton(
                  onPressed: () => showPaperToast(context, message: 'Noted.'),
                  child: const Text('brief'),
                ),
                TextButton(
                  onPressed: () => showPaperToast(
                    context,
                    message: 'Noted.',
                    clear: true,
                    action: SnackBarAction(label: 'Undo', onPressed: () {}),
                  ),
                  child: const Text('action'),
                ),
              ],
            );
          },
        ),
      ),
    );

    // Paper toasts are Overlay-hosted Material banners.
    await tester.tap(find.text('brief'));
    await tester.pump();
    expect(find.text('Noted.'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Noted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Noted.'), findsNothing);

    await tester.tap(find.text('action'));
    await tester.pump();
    expect(find.text('Noted.'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Noted.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    // Still there to reach the Undo button.
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Noted.'), findsNothing);
  });

  testWidgets('bear mark is still: nothing keeps ticking once settled', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: BearMark(size: BearMark.headerSize)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(
      find.descendant(
        of: find.byType(BearMark),
        matching: find.byType(Transform),
      ),
      findsNothing,
    );
  });

  test('pixel spinner head is brighter than its tail', () {
    expect(PixelSpinner.turn.inMilliseconds, 800);
    expect(PixelSpinner.ticks, 12);
    expect(PixelSpinner.tickOpacity(0, 0), closeTo(1, 0.0001));
    expect(
      PixelSpinner.tickOpacity(0, 0),
      greaterThan(PixelSpinner.tickOpacity(6, 0)),
    );
    expect(
      PixelSpinner.tickOpacity(3, 0.25),
      greaterThan(PixelSpinner.tickOpacity(0, 0.25)),
    );
  });

  test('pixel spinner count is elapsed seconds in a light face', () {
    expect(PixelSpinner.countAt(Duration.zero), 0);
    expect(PixelSpinner.countAt(const Duration(milliseconds: 999)), 0);
    expect(PixelSpinner.countAt(const Duration(seconds: 1)), 1);
    expect(PixelSpinner.showsCount(40), isTrue);
    expect(PixelSpinner.showsCount(24), isFalse);
    final style = PixelSpinner.countStyle(40);
    expect(style.fontFamily, kBodyFontFamily);
    expect(style.fontWeight, FontWeight.w300);
    expect(style.fontSize, 10);
  });

  testWidgets('loading scene uses a pixel spinner, not a clock', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const LoadingScene()));
    expect(find.byType(PixelSpinner), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('pixel spinner rotates the ring', (tester) async {
    await tester.pumpWidget(wrap(const PixelSpinner()));
    await tester.pump();
    Matrix4 spin() => tester
        .widget<Transform>(
          find.descendant(
            of: find.byType(PixelSpinner),
            matching: find.byType(Transform),
          ),
        )
        .transform;
    final before = spin().storage[0];
    await tester.pump(PixelSpinner.turn ~/ 4);
    expect(spin().storage[0], isNot(closeTo(before, 0.001)));
  });

  testWidgets('pixel spinner count increments each second', (tester) async {
    await tester.pumpWidget(wrap(const PixelSpinner()));
    expect(find.text('0'), findsOneWidget);
    await tester.pump(PixelSpinner.countStep);
    expect(find.text('1'), findsOneWidget);
    await tester.pump(PixelSpinner.countStep);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('inline spinner stays a ring', (tester) async {
    await tester.pumpWidget(wrap(const InlineSpinner()));
    expect(find.byType(PixelSpinner), findsOneWidget);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('empty scene can warn', (tester) async {
    await tester.pumpWidget(
      wrap(const EmptyScene(message: 'fail', alert: true)),
    );
    expect(find.text('fail'), findsOneWidget);
  });

  testWidgets('fadeSwitch keeps the incoming child visible', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Motion.fadeSwitch(
          const Text('inside'),
          const AlwaysStoppedAnimation(1),
        ),
      ),
    );
    expect(find.text('inside'), findsOneWidget);
  });

  testWidgets('compact duration has no presets; nudges update the text box', (
    tester,
  ) async {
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
    expect(find.byKey(const ValueKey('duration-presets')), findsNothing);
    expect(find.byKey(const ValueKey('duration-readout')), findsNothing);
    expect(find.byKey(const ValueKey('duration-slider')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pump();
    expect(minutes, 75);
    expect(controller.text, '1:15');
    await tester.tap(find.byIcon(Icons.remove));
    await tester.pump();
    expect(minutes, 60);
    expect(controller.text, '1h');
  });

  test('combo cards are sized for two columns in the form pane', () {
    // Form column minus palette inset and the scrollbar gutter.
    expect(PageWidth.comboCard, 164);
    final inner =
        PageWidth.timesheetForm -
        PageWidth.paletteInset * 2 -
        PageWidth.paletteScrollbar -
        PageWidth.paletteScrollbarClearance;
    final half = ((inner - PageWidth.comboGap) / 2).floorToDouble();
    expect(half, greaterThanOrEqualTo(PageWidth.comboCard));
    expect(
      PageWidth.comboCard * 2 + PageWidth.comboGap,
      lessThanOrEqualTo(inner),
    );
    // Logged cards take that pair, so the day holds one where it held two.
    expect(PageWidth.loggedCard, PageWidth.comboCard * 2 + PageWidth.comboGap);
    expect(PageWidth.loggedCardExtra, lessThan(PageWidth.loggedCard));
    expect(PageWidth.loggedCardColumns(500), 1);
    expect(
      PageWidth.loggedCardColumns(
        PageWidth.loggedCard * 2 + PageWidth.comboGap,
      ),
      2,
    );
    expect(
      PageWidth.loggedCardColumns(
        PageWidth.loggedCard * 2 +
            PageWidth.loggedCardExtra +
            PageWidth.comboGap * 2 -
            1,
      ),
      2,
    );
    expect(
      PageWidth.loggedCardColumns(
        PageWidth.loggedCard * 2 +
            PageWidth.loggedCardExtra +
            PageWidth.comboGap * 2,
      ),
      3,
    );
    expect(PageWidth.auth, 720);
    expect(PageWidth.auth, 720);
    expect(PageWidth.auth, lessThan(PageWidth.timesheetSplit));
  });

  testWidgets('paper theme builds without fetching fonts', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: paperTheme(),
        home: const Scaffold(body: Text('themed')),
      ),
    );
    expect(find.text('themed'), findsOneWidget);
    expect(paperTheme().textTheme.displayMedium?.fontFamily, 'Fraunces');
    expect(paperTheme().textTheme.bodyLarge?.fontFamily, kBodyFontFamily);
    expect(paperTheme().chipTheme.showCheckmark, isFalse);
    expect(
      paperTheme().chipTheme.selectedColor,
      Paper.success.withValues(alpha: 0.35),
    );
  });
}
