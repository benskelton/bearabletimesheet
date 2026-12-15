import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/duration_field.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<List<int>> _pump(WidgetTester tester, {int start = 60}) async {
  final seen = <int>[];
  var minutes = start;
  final controller = TextEditingController(text: formatDurationMinutes(start));
  final focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: paperTheme(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: StatefulBuilder(
            builder: (context, setState) => DurationField(
              controller: controller,
              focusNode: focus,
              minutes: minutes,
              onMinutes: (v) => setState(() {
                minutes = v;
                seen.add(v);
              }),
            ),
          ),
        ),
      ),
    ),
  );
  return seen;
}

void main() {
  testWidgets('duration is slider and text only, no quick chips', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byKey(const ValueKey('duration')), findsOneWidget);
  });

  testWidgets('arrow keys step 15 minutes; each snap clicks', (tester) async {
    final clicks = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          clicks.add('${call.arguments}');
        }
        return null;
      },
    );
    final seen = await _pump(tester);
    tester.binding.focusManager.rootScope.descendants
        .firstWhere((n) => n.debugLabel == 'duration-slider')
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(seen.last, 75);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(seen.last, 45);
    expect(clicks, isNotEmpty);
    expect(clicks.every((c) => c.contains('selectionClick')), isTrue);
  });

  testWidgets('screen readers hear the duration, ticks are silent', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, start: 90);
    final values = <String>[];
    void walk(SemanticsNode n) {
      final d = n.getSemanticsData();
      if (d.flagsCollection.isSlider) values.add(d.value);
      n.visitChildren((c) {
        walk(c);
        return true;
      });
    }

    walk(tester.getSemantics(find.byType(Slider)));
    expect(values, [formatDurationReadout(90)]);
    handle.dispose();
  });

  testWidgets('minus and plus nudge once; a long-press does not repeat', (
    tester,
  ) async {
    final seen = await _pump(tester);
    await tester.tap(find.byTooltip(Copy.durationLess));
    await tester.pump();
    expect(seen, [45]);
    await tester.tap(find.byTooltip(Copy.durationMore));
    await tester.pump();
    expect(seen, [45, 60]);
    // The stepper has no hold-to-repeat. A long-press must not keep
    // stepping, or the browser menu would be the only thing a hold does.
    await tester.longPress(find.byTooltip(Copy.durationLess));
    await tester.pump();
    expect(seen, [45, 60]);
  });
}
