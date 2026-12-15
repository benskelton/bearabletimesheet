import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/screens/superadmin_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(markFirstSignInDone);

  testWidgets('Clicks and Votes rows sort by votes, then clicks', (
    tester,
  ) async {
    ensureWideSurface(tester);
    Map<String, dynamic> tool(String id, String name, int votes) => {
      'id': id,
      'name': name,
      'count': votes + 40,
      'votes': votes,
      'linkStatus': 'unknown',
    };
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async => switch (name) {
        'list_affiliate_admin' => {
          'tools': [
            tool('deel', 'Deel', 1),
            tool('gusto', 'Gusto', 4),
            tool('remote', 'Remote', 1),
          ],
          'queue': <Object?>[],
        },
        'affiliate_click_counts' => {
          'counts': {'deel': 2, 'remote': 9},
        },
        _ => <String, dynamic>{},
      },
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final db = await seedWorkspace();
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: FakeAuth(user: FakeUser()),
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.tap(find.text(Copy.affiliatesTab));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.pump();
    expect(find.text('Clicks and Votes'), findsOne);
    expect(find.text('4 votes'), findsOne);
    double y(String id) =>
        tester.getTopLeft(find.byKey(ValueKey('affiliate-clicks-$id'))).dy;
    expect(y('gusto'), lessThan(y('remote')));
    expect(y('remote'), lessThan(y('deel')));
  });

  testWidgets(
    'suggestion merge list excludes archived tools when query is empty',
    (tester) async {
      ensureWideSurface(tester);
      FunctionsApi.instance = FunctionsApi(
        invoke: (name, data) async => switch (name) {
          'list_affiliate_admin' => {
            'tools': [
              {
                'id': 'deel',
                'name': 'Deel',
                'count': 10,
                'votes': 2,
                'archived': false,
                'linkStatus': 'unknown',
              },
              {
                'id': 'old-tool',
                'name': 'OldTool',
                'count': 5,
                'votes': 1,
                'archived': true,
                'linkStatus': 'unknown',
              },
            ],
            'queue': [
              {
                'id': 'sug-1',
                'rawName': 'Deel Payroll',
                'rawUrl': '',
                'why': '',
                'status': 'pending',
              },
            ],
          },
          'affiliate_click_counts' => {'counts': <String, int>{}},
          _ => <String, dynamic>{},
        },
      );
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );
      final db = await seedWorkspace();
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          child: const Scaffold(body: SuperadminScreen()),
        ),
      );
      await tester.pump();
      await tester.tap(find.text(Copy.affiliatesTab));
      await tester.pump();
      await tester.pump(Motion.page);
      await tester.pump();
      final queueCard = find.byKey(const ValueKey('affiliate-queue-sug-1'));
      expect(queueCard, findsOneWidget);
      expect(
        find.descendant(of: queueCard, matching: find.text('Deel')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: queueCard, matching: find.text('OldTool')),
        findsNothing,
      );
    },
  );
}
