// Often logged (wide layout) scrolls on its own: the scrollbar is always on,
// 10px, shares the view's controller, and the cards keep clear of it.
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';
import 'timesheet_screen_test.dart' show pumpTimesheet;

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(markFirstSignInDone);

  testWidgets('Often logged scrollbar is always on, 10px, clear of cards', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final day = harnessToday();
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      surface: const Size(1280, 640),
      history: [
        for (var w = 1; w <= 3; w++)
          for (var i = 0; i < 12; i++)
            testEntry(
              id: 'h$w-$i',
              workDate: formatYmd(day.subtract(Duration(days: 7 * w))),
              description: 'Recurring chore number $i',
            ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));

    final bar = find.byKey(const ValueKey('palette-scrollbar'));
    expect(bar, findsOneWidget);
    final scrollbar = tester.widget<Scrollbar>(bar);
    expect(scrollbar.thumbVisibility, isTrue);
    expect(scrollbar.trackVisibility, isTrue);
    expect(scrollbar.thickness, 10);
    final view = tester.widget<SingleChildScrollView>(
      find.byKey(const ValueKey('palette-scroll')),
    );
    expect(view.controller, same(scrollbar.controller));
    // Enough cards to scroll, so the bar is actually drawn.
    expect(view.controller!.position.maxScrollExtent, greaterThan(0));
    // Only ours: the platform's automatic scrollbar is switched off.
    expect(
      find.descendant(of: bar, matching: find.byType(RawScrollbar)),
      findsNothing,
    );

    final viewRight = tester
        .getRect(find.byKey(const ValueKey('palette-scroll')))
        .right;
    final palette = tester.getRect(
      find
          .ancestor(
            of: find.byKey(const ValueKey('palette')),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(palette.right, lessThanOrEqualTo(viewRight - 10));
  });
}
