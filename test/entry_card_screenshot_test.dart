// Screenshot check for the logged entry cards at 390px wide.
// Always checks the geometry; writes PNGs when SCREENSHOT_DIR is set:
//   SCREENSHOT_DIR=build/screens flutter test test/entry_card_screenshot_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/widgets/card_edge.dart';
import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:bearabletimesheet/widgets/day_progress.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';
import 'timesheet_screen_test.dart' show pumpTimesheet;

Future<void> loadTestFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(rootBundle.load(f));
    }
    await loader.load();
  }

  const regular = 'assets/fonts/SourceSans3-Regular.ttf';
  const semi = 'assets/fonts/SourceSans3-SemiBold.ttf';
  const bold = 'assets/fonts/SourceSans3-Bold.ttf';
  // Same families as pubspec: the body face is registered as Roboto.
  await family(kBodyFontFamily, [regular, semi]);
  await family('SourceSans3Bold', [bold]);
  await family('Fraunces', ['assets/fonts/Fraunces-Medium.ttf']);
  await family(CardType.projectFamily, [
    'assets/fonts/AlegreyaSansSC-Bold.ttf',
    'assets/fonts/AlegreyaSansSC-Black.ttf',
  ]);
  // Material Icons: the app ships a tree-shaken copy; tests load the full
  // SDK font so copy/delete/undo glyphs paint in screenshots.
  // Prefer the Flutter SDK copy so we do not ship a 1.6 MB font in git.
  var flutterBin = Process.runSync('which', [
    'flutter',
  ]).stdout.toString().trim();
  // which may return a shim; resolve symlinks to the real SDK.
  flutterBin = File(flutterBin).resolveSymbolicLinksSync();
  final flutterRoot = File(flutterBin).parent.parent.path;
  final iconPath =
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  assert(File(iconPath).existsSync(), 'MaterialIcons missing at $iconPath');
  final icons = FontLoader('MaterialIcons');
  icons.addFont(
    File(iconPath).readAsBytes().then((b) => ByteData.view(b.buffer)),
  );
  await icons.load();
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('390px: logged card full width, icons on line 2', (tester) async {
    await tester.runAsync(loadTestFonts);
    final db = await seedWorkspace();
    final day = harnessToday();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: const Size(390, 1400),
      openComposeForm: false,
      dayEntries: [
        testEntry(
          description:
              'Fishing discussions with JR Hartley about the whereabouts of '
              'the book, at some length',
        ),
        testEntry(
          id: 'e2',
          projectId: 'p2',
          projectName: 'Internal',
          categoryName: 'Kettle governance',
          minutes: 120,
          description: 'Descaling',
        ),
      ],
      history: [
        for (var i = 7; i <= 21; i += 7)
          testEntry(
            id: 'h$i',
            workDate: formatYmd(day.subtract(Duration(days: i))),
          ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));

    final logged = find.byKey(const ValueKey('entry-card-e1'));
    final often = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          (w.properties.label?.startsWith('Core, Build') ?? false),
    );
    expect(logged, findsOneWidget);
    expect(often, findsWidgets);
    final loggedBox = tester.getRect(logged);
    final oftenBox = tester.getRect(often.first);
    final dup = tester.getRect(find.byKey(const ValueKey('duplicate-e1')));
    final del = tester.getRect(find.byKey(const ValueKey('delete-e1')));
    // Short and long descriptions pin the icons at the same offset from the
    // card's right edge (both cards share one width).
    final shortBox = tester.getRect(
      find.byKey(const ValueKey('entry-card-e2')),
    );
    expect(shortBox.width, loggedBox.width);
    final dup2 = tester.getRect(find.byKey(const ValueKey('duplicate-e2')));
    final del2 = tester.getRect(find.byKey(const ValueKey('delete-e2')));
    expect(
      loggedBox.right - dup.left,
      closeTo(shortBox.right - dup2.left, 0.01),
    );
    expect(
      loggedBox.right - del.left,
      closeTo(shortBox.right - del2.left, 0.01),
    );
    // ignore: avoid_print
    print('logged ${loggedBox.size}  often ${oftenBox.size}  icons $dup');

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
    final dpr = 2.0;
    final ix = (dup.left * dpr).round();
    final iy = (dup.top * dpr).round();
    final iw = (dup.width * dpr).round().clamp(4, 64);
    final ih = (dup.height * dpr).round().clamp(4, 64);
    final rgba = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    );
    final full = rgba!;
    final stride = image!.width * 4;
    var dark = 0;
    for (var y = iy; y < iy + ih && y < image.height; y++) {
      for (var x = ix; x < ix + iw && x < image.width; x++) {
        final o = y * stride + x * 4;
        final r = full.getUint8(o);
        final g = full.getUint8(o + 1);
        final b = full.getUint8(o + 2);
        final a = full.getUint8(o + 3);
        if (a > 200 && r + g + b < 420) dark++;
      }
    }
    expect(
      dark,
      greaterThan(12),
      reason: 'copy icon should paint Material glyphs, not an empty box',
    );
    final dir = Platform.environment['SCREENSHOT_DIR'];
    if (dir != null) {
      final bytes = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      );
      final name = Platform.environment['SCREENSHOT_NAME'] ?? 'entries390';
      File('$dir/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
    }

    // Project colour all round on both kinds: solid 2px on logged cards,
    // dashed 2px and faded on suggestions. No left stripe.
    final card = tester.widget<Material>(
      find.byKey(const ValueKey('entry-card-e1')),
    );
    final side = (card.shape! as RoundedRectangleBorder).side;
    expect(side.width, 2);
    expect(side.style, BorderStyle.solid);
    expect(side.color.a, 1);
    expect(side.color, isNot(Paper.rule));
    final dashed = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey &&
          '${(w.key! as ValueKey).value}'.startsWith('combo-dashed-'),
    );
    expect(dashed, findsWidgets);
    final painter =
        tester.widget<CustomPaint>(dashed.first).foregroundPainter!
            as DashedRRectPainter;
    expect(painter.strokeWidth, 2);
    expect(painter.colour.a, closeTo(0.55, 0.01));
    expect(
      find.descendant(
        of: logged,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is DashedRRectPainter,
        ),
      ),
      findsNothing,
    );
    // Day bar: one segment per project.
    expect(find.byKey(const ValueKey('day-bar')), findsOneWidget);
    // The expected-hours tick only draws on days with expected hours, so a
    // weekend run (no expected hours) has none.
    final expectsHours =
        tester
            .widget<DayProgressBar>(find.byType(DayProgressBar))
            .expectedMinutes >
        0;
    expect(
      find.byKey(const ValueKey('day-bar-expected')),
      expectsHours ? findsOneWidget : findsNothing,
    );
    // Two description lines: allow a little more height than Often logged.
    expect(loggedBox.height, greaterThanOrEqualTo(oftenBox.height - 2));
    expect(loggedBox.height, lessThanOrEqualTo(oftenBox.height + 24));
    // Small window: two equal columns, and each card fills its own column.
    expect(loggedBox.width, closeTo(oftenBox.width, 12));
    // Icons sit right-aligned on the second description line.
    expect(dup.top, greaterThan(loggedBox.center.dy - 4));
    expect(del.right, closeTo(loggedBox.right - 4, 2));
    expect(dup.top, closeTo(del.top, 0.5));
    // Icons are Material glyphs, not empty boxes.
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const ValueKey('duplicate-e1')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.content_copy,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const ValueKey('delete-e1')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.delete_outline,
    );
    // Description is two lines.
    final desc = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('e1')),
        matching: find.textContaining('Fishing discussions'),
      ),
    );
    expect(desc.maxLines, 2);
  });

  testWidgets('desktop screenshot of the day (SCREENSHOT_DIR only)', (
    tester,
  ) async {
    final dir = Platform.environment['SCREENSHOT_DIR'];
    await tester.runAsync(loadTestFonts);
    final db = await seedWorkspace();
    final day = harnessToday();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: const Size(1280, 900),
      dayEntries: [
        testEntry(description: 'Fishing discussions with JR Hartley'),
        testEntry(
          id: 'e2',
          projectId: 'p2',
          projectName: 'Internal',
          categoryName: 'Kettle governance',
          minutes: 120,
          description: 'Descaling',
        ),
      ],
      history: [
        for (var i = 7; i <= 21; i += 7)
          testEntry(
            id: 'h$i',
            workDate: formatYmd(day.subtract(Duration(days: i))),
          ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    // The preset text lands after a frame; the label floats on the next.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('compose-card')), findsOneWidget);
    for (final key in ['project', 'category']) {
      final field = find.byKey(ValueKey(key));
      final text = tester.widget<TextField>(field).controller!.text;
      if (text.isEmpty) continue;
      final label = find.descendant(
        of: field,
        matching: find.text(key == 'project' ? 'Project' : 'Category'),
      );
      expect(
        tester.getRect(label).top,
        lessThan(tester.getRect(field).top + 4),
        reason: '$key label floats above "$text"',
      );
    }
    // Project names in the small-caps face: (a) the compose Project
    // field's own value, (b) Often logged cards, (c) group headers.
    final projectField = tester.widget<TextField>(
      find.byKey(const ValueKey('project')),
    );
    expect(projectField.controller!.text, 'Core');
    expect(projectField.style?.fontFamily, CardType.projectFamily);
    String? familyOf(Finder f) =>
        tester.widget<RichText>(f).text.style?.fontFamily ??
        (tester.widget<RichText>(f).text as TextSpan).children
            ?.whereType<TextSpan>()
            .firstOrNull
            ?.style
            ?.fontFamily;
    Finder named(String name, {required Finder within}) => find.descendant(
      of: within,
      matching: find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == name,
      ),
    );
    final often = find.byKey(const ValueKey('palette'));
    expect(often, findsOneWidget);
    expect(named('Core', within: often), findsWidgets);
    for (final e in named('Core', within: often).evaluate()) {
      expect(
        (e.widget as RichText).text.style?.fontFamily,
        CardType.projectFamily,
        reason: 'Often logged project name',
      );
    }
    for (final group in ['p1', 'p2']) {
      final header = find
          .ancestor(
            of: find.byKey(ValueKey('project-total-$group')),
            matching: find.byType(Row),
          )
          .first;
      final name = named(group == 'p1' ? 'Core' : 'Internal', within: header);
      expect(name, findsOneWidget, reason: 'group header $group');
      expect(familyOf(name), CardType.projectFamily, reason: 'header $group');
    }
    if (dir == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
    final bytes = await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.png),
    );
    File('$dir/timesheet_desktop.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}
