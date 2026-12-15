// Calendar-day maths must not drift across clock changes. These pass in any
// zone; run them in a DST zone too:
//   TZ=Europe/London flutter test test/dst_dates_test.dart
// (In Asia/Manila there is no clock change, so the old bugs never showed.)
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/report_csv.dart';
import 'package:bearabletimesheet/domain/reports.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  historyRangeTests();

  test('addDays steps calendar days across both UK clock changes', () {
    expect(formatYmd(addDays(DateTime(2026, 3, 28), 1)), '2026-03-29');
    expect(formatYmd(addDays(DateTime(2026, 3, 29), 1)), '2026-03-30');
    expect(formatYmd(addDays(DateTime(2026, 3, 30), -1)), '2026-03-29');
    expect(formatYmd(addDays(DateTime(2026, 10, 25), 1)), '2026-10-26');
    expect(formatYmd(addDays(DateTime(2026, 10, 26), -1)), '2026-10-25');
    expect(formatYmd(addDays(DateTime(2026, 4, 1), -7)), '2026-03-25');
    expect(addDays(DateTime(2026, 3, 30), -1).hour, 0);
  });

  test('mondayOf and weekDates hold across a clock change', () {
    expect(formatYmd(mondayOf(DateTime(2026, 3, 29))), '2026-03-23');
    expect(formatYmd(mondayOf(DateTime(2026, 11, 1))), '2026-10-26');
    expect(weekDates(DateTime(2026, 10, 28)).map(formatYmd).toList(), [
      for (var d = 26; d <= 31; d++) '2026-10-$d',
      '2026-11-01',
    ]);
  });

  test('last week after the spring change starts on a Monday', () {
    final r = reportPresetRange(ReportPreset.lastWeek, DateTime(2026, 4, 1));
    expect(formatYmd(r.start), '2026-03-23');
    expect(formatYmd(r.end), '2026-03-29');
    final seven = reportPresetRange(
      ReportPreset.last7Days,
      DateTime(2026, 4, 1),
    );
    expect(formatYmd(seven.start), '2026-03-26');
  });

  test('ISO week labels are right all year, 2026 included', () {
    expect(isoWeekLabel(DateTime(2026, 1, 1)), '2026-W01');
    expect(isoWeekLabel(DateTime(2026, 3, 26)), '2026-W13');
    expect(isoWeekLabel(DateTime(2026, 4, 2)), '2026-W14');
    expect(isoWeekLabel(DateTime(2026, 7, 16)), '2026-W29');
    expect(isoWeekLabel(DateTime(2026, 10, 29)), '2026-W44');
    expect(isoWeekLabel(DateTime(2026, 12, 31)), '2026-W53');
    expect(isoWeekLabel(DateTime(2027, 1, 1)), '2026-W53');
    expect(isoWeekLabel(DateTime(2027, 1, 4)), '2027-W01');
    expect(isoWeekLabel(DateTime(2024, 12, 30)), '2025-W01');
  });

  test('weeksInRange gives Mondays across the clock changes', () {
    expect(weeksInRange('2026-03-16', '2026-04-05').map(formatYmd).toList(), [
      '2026-03-16',
      '2026-03-23',
      '2026-03-30',
    ]);
    expect(weeksInRange('2026-10-19', '2026-11-08').map(formatYmd).toList(), [
      '2026-10-19',
      '2026-10-26',
      '2026-11-02',
    ]);
  });

  test('short days list each day once across the autumn change', () {
    final rows = shortDayRows(
      entries: const [],
      members: [
        TenantMember(
          uid: 'u1',
          email: 'ann@paper.test',
          displayName: 'Ann',
          role: 'worker',
          status: 'active',
          assignedProjectIds: const [],
          expectedMinutes: const {
            'mon': 60,
            'tue': 60,
            'wed': 60,
            'thu': 60,
            'fri': 60,
            'sat': 60,
            'sun': 60,
          },
          timezone: 'Europe/London',
        ),
      ],
      start: '2026-10-24',
      end: '2026-10-27',
    );
    expect(rows.map((r) => r.ymd).toList(), [
      '2026-10-24',
      '2026-10-25',
      '2026-10-26',
      '2026-10-27',
    ]);
  });

  test('the daily cap lives in one helper', () {
    expect(exceedsDayCap(1380, 60), isFalse);
    expect(exceedsDayCap(1380, 61), isTrue);
    expect(exceedsDayCap(0, kMaxDurationMinutes), isFalse);
    expect(exceedsDayCap(0, kMaxDurationMinutes + 1), isTrue);
  });
}

class _RangeRepo extends MemoryRepo {
  _RangeRepo({required super.db});
  final ranges = <(String, String)>[];
  @override
  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) {
    ranges.add((start, end));
    return Stream.value(const []);
  }
}

class _FixedDay extends SelectedDay {
  _FixedDay(this.day);
  final DateTime day;
  @override
  DateTime build() => day;
}

void historyRangeTests() {
  test('history looks back exactly 28 calendar days across a clock change', () async {
    final db = FakeFirebaseFirestore();
    final repo = _RangeRepo(db: db);
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
        // Europe/London goes forward an hour on 29 Mar 2026, inside the window.
        selectedDayProvider.overrideWith(
          () => _FixedDay(DateTime(2026, 4, 10)),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(historyProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(authUserProvider.future);
    container.read(historyProvider);
    await Future<void>.delayed(Duration.zero);
    // Friday 10 Apr: query is that week's Monday minus 28 days through Sunday.
    expect(repo.ranges.last, ('2026-03-09', '2026-04-12'));
  });

  test(
    'a day tap in the same week does not start another entries query',
    () async {
      final db = FakeFirebaseFirestore();
      final repo = _RangeRepo(db: db);
      final auth = FakeAuth(user: FakeUser());
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          tenantRepoProvider.overrideWith((ref) => repo),
          selectedDayProvider.overrideWith(
            () => _FixedDay(DateTime(2026, 4, 6)),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subs = [
        container.listen(dayEntriesProvider, (_, _) {}),
        container.listen(weekEntriesProvider, (_, _) {}),
        container.listen(historyProvider, (_, _) {}),
      ];
      addTearDown(() {
        for (final sub in subs) {
          sub.close();
        }
      });
      await container.read(authUserProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(repo.ranges, [('2026-03-09', '2026-04-12')]);
      container
          .read(selectedDayProvider.notifier)
          .select(DateTime(2026, 4, 10));
      await Future<void>.delayed(Duration.zero);
      expect(repo.ranges, [('2026-03-09', '2026-04-12')]);
    },
  );
}
