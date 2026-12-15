import 'dart:math' as math;

import 'package:bearabletimesheet/domain/project_colour.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/day_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _luminance(int argb) {
  double ch(int v) {
    final c = v / 255;
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * ch((argb >> 16) & 0xFF) +
      0.7152 * ch((argb >> 8) & 0xFF) +
      0.0722 * ch(argb & 0xFF);
}

List<double> _oklab(int argb) {
  double lin(int v) {
    final c = v / 255;
    return c <= 0.04045
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = lin((argb >> 16) & 0xFF);
  final g = lin((argb >> 8) & 0xFF);
  final b = lin(argb & 0xFF);
  double cbrt(double x) => math.pow(x, 1 / 3).toDouble();
  final l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  ];
}

double _dist(List<double> a, List<double> b) => math.sqrt(
  math.pow(a[0] - b[0], 2) +
      math.pow(a[1] - b[1], 2) +
      math.pow(a[2] - b[2], 2),
);

void main() {
  test('projects in a workspace get distinct, stable colours', () {
    final ids = [for (var i = 0; i < 8; i++) (id: 'project-$i', stored: null)];
    final map = projectColours(ids);
    expect(map.values.toSet().length, 8);
    expect(projectColours(ids.reversed), map);
    expect(map['project-0'], kProjectPalette[0]);
    expect(map['project-1'], kProjectPalette[1]);
  });

  test('a stored colour does not use up a palette slot', () {
    final map = projectColours([
      (id: 'a', stored: 0x123456),
      (id: 'b', stored: null),
    ]);
    expect(map['a'], 0xFF123456);
    expect(map['b'], kProjectPalette[0]);
  });

  test('palette entries are far apart (OKLab deltaE)', () {
    final labs = kProjectPalette.map(_oklab).toList();
    var min = double.infinity;
    for (var i = 0; i < labs.length; i++) {
      for (var j = i + 1; j < labs.length; j++) {
        min = math.min(min, _dist(labs[i], labs[j]));
      }
    }
    expect(min, greaterThan(0.06));
    // Consecutive picks are further apart still.
    for (var i = 1; i < labs.length; i++) {
      expect(_dist(labs[i - 1], labs[i]), greaterThan(0.1));
    }
  });

  test('a stored colour wins', () {
    expect(projectColourValue(3, stored: 0x123456), 0xFF123456);
    expect(parseStoredColour('#A0634A'), 0xFFA0634A);
    expect(parseStoredColour('a0634a'), 0xFFA0634A);
    expect(parseStoredColour(0x00FF00), 0xFF00FF00);
    expect(parseStoredColour('red'), isNull);
    expect(parseStoredColour(null), isNull);
  });

  test('palette holds 3:1 against the paper canvas', () {
    final paper = _luminance(0xFFF3EEE3);
    for (final c in kProjectPalette) {
      final ratio = (paper + 0.05) / (_luminance(c) + 0.05);
      expect(ratio, greaterThanOrEqualTo(3), reason: c.toRadixString(16));
    }
  });

  test('bar segments total per project in first-seen order', () {
    final segs = barSegments([
      (projectId: 'b', minutes: 60),
      (projectId: 'a', minutes: 30),
      (projectId: 'b', minutes: 15),
      (projectId: 'c', minutes: 0),
    ]);
    expect([for (final s in segs) s.projectId], ['b', 'a']);
    expect([for (final s in segs) s.minutes], [75, 30]);
  });

  Future<void> pumpBar(
    WidgetTester tester, {
    required List<({Color colour, int minutes})> segments,
    int expected = 480,
    bool reduced = false,
  }) async {
    final logged = segments.fold<int>(0, (s, e) => s + e.minutes);
    await tester.pumpWidget(
      MaterialApp(
        theme: paperTheme(),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Scaffold(
            body: SizedBox(
              width: 400,
              child: DayProgressBar(
                loggedMinutes: logged,
                expectedMinutes: expected,
                segments: segments,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('segments are proportional; the expected tick sits at 8h', (
    tester,
  ) async {
    const a = Color(0xFF5B7F95);
    const b = Color(0xFFA0634A);
    await pumpBar(
      tester,
      segments: [(colour: a, minutes: 240), (colour: b, minutes: 120)],
    );
    await tester.pumpAndSettle();
    final boxes = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((c) => c.color == a || c.color == b);
    final widths = [
      for (final c in boxes) tester.getSize(find.byWidget(c)).width,
    ];
    expect(widths[0], closeTo(200, 0.5));
    expect(widths[1], closeTo(100, 0.5));
    final tick = tester.getRect(find.byKey(const ValueKey('day-bar-expected')));
    expect(tick.right, closeTo(400, 1.5));
  });

  testWidgets('fill takes about 450ms, instant when reduced', (tester) async {
    const a = Color(0xFF5B7F95);
    await pumpBar(tester, segments: [(colour: a, minutes: 240)]);
    double width() => tester
        .getSize(find.byWidgetPredicate((w) => w is ColoredBox && w.color == a))
        .width;
    await tester.pump(const Duration(milliseconds: 250));
    expect(width(), inExclusiveRange(1, 199));
    await tester.pump(const Duration(milliseconds: 250));
    expect(width(), closeTo(200, 0.5));

    await pumpBar(tester, segments: [(colour: a, minutes: 120)], reduced: true);
    await tester.pump();
    expect(width(), closeTo(100, 0.5));
  });
  test('every pickable colour reads as text on every light face', () {
    // Project names are written in these, so each must hold WCAG AA on the
    // light surfaces of every preset. Dark presets (Graphite) are excluded.
    var faces = 0;
    for (final theme in WorkspaceThemes.presets) {
      for (final (name, face) in [
        ('canvas', theme.canvas),
        ('entryFace', theme.entryFace),
        ('chipFace', theme.chipFace),
        ('mist', theme.mist),
      ]) {
        if (face.computeLuminance() < 0.5) continue;
        faces++;
        for (final c in kProjectPalette) {
          expect(
            contrastRatio(c, face.toARGB32() | 0xFF000000),
            greaterThanOrEqualTo(4.5),
            reason: '${c.toRadixString(16)} on ${theme.id} $name',
          );
        }
      }
    }
    expect(faces, greaterThan(20));
  });
}
