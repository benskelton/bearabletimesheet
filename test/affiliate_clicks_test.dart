import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/analytics.dart';
import 'package:bearabletimesheet/domain/click_range.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/superadmin_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

class _FakeAnalytics implements AnalyticsCollection {
  final clicks = <String>[];
  @override
  Future<void> setEnabled(bool enabled) async {}
  @override
  Future<void> logAffiliateClick(String toolId) async => clicks.add(toolId);
}

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(markFirstSignInDone);

  group('click range', () {
    test('defaults to the last 30 UTC days, today included', () {
      final r = defaultClickRange(DateTime.utc(2026, 10, 11, 23, 59));
      expect(formatYmd(r.start), '2026-09-12');
      expect(formatYmd(r.end), '2026-10-11');
      expect(r.end.difference(r.start).inDays, 29);
      expect(clickRangeLabel(r), '2026-09-12 to 2026-10-11');
    });

    test('uses the UTC date, not local', () {
      final r = defaultClickRange(DateTime.parse('2026-10-11T07:00:00+08:00'));
      expect(formatYmd(r.end), '2026-10-10');
    });
  });

  test('api parses click counts and sends the range', () async {
    Map<String, dynamic>? sent;
    final api = FunctionsApi(
      invoke: (name, data) async {
        expect(name, 'affiliate_click_counts');
        sent = data;
        return {
          'counts': {'deel': 3, 'gusto': 0.0, 'odd': 'x'},
        };
      },
    );
    final counts = await api.affiliateClickCounts(
      start: '2026-09-12',
      end: '2026-10-11',
    );
    expect(sent, {'start': '2026-09-12', 'end': '2026-10-11'});
    expect(counts, {'deel': 3, 'gusto': 0, 'odd': 0});
  });

  testWidgets('tapping a live strip chip logs and counts the click', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    installRecordingApi(recording);
    final analytics = _FakeAnalytics();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [
          ...appOverrides(
            db: db,
            auth: auth,
            repo: MemoryRepo(db: db),
          ),
          analyticsCollectionProvider.overrideWithValue(analytics),
        ],
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final chip = find.byKey(const ValueKey('favourite-strip-deel'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    expect(analytics.clicks, ['deel']);
    expect(recording.calls['record_affiliate_click'], [
      {'toolId': 'deel'},
    ]);
  });

  testWidgets('platform Affiliates tab shows clicks for the last 30 days', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    installRecordingApi(recording);
    await tester.pumpWidget(
      wrapApp(
        db: db,
        auth: auth,
        child: const Scaffold(body: SuperadminScreen()),
      ),
    );
    await tester.pump();
    await tester.tap(find.text(Copy.affiliatesTab));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.pump();
    final range = defaultClickRange(DateTime.now());
    expect(recording.calls['affiliate_click_counts']?.first, {
      'start': formatYmd(range.start),
      'end': formatYmd(range.end),
    });
    expect(find.text(clickRangeLabel(range)), findsOneWidget);
    final row = find.byKey(const ValueKey('affiliate-clicks-deel'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text(Copy.affiliatesClicks(7))),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('affiliate-clicks-pick')));
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
  });

  test('click count copy', () {
    expect(Copy.affiliatesClicks(1), '1 click');
    expect(Copy.affiliatesClicks(0), '0 clicks');
  });
}
