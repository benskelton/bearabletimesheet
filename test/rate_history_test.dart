import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/rate_history.dart';
import 'package:bearabletimesheet/domain/reports.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

String fmt(String ymd) => ymd;

void main() {
  final rates = MemberRates([
    const RateEntry(
      from: '2026-11-01',
      billingRateCents: 9000,
      payRateCents: 3500,
    ),
    const RateEntry(
      from: '2026-06-01',
      billingRateCents: 8000,
      payRateCents: 3000,
    ),
  ]);

  test('old flat doc migrates to one entry from the earliest date', () {
    final m = MemberRates.fromMap({
      'billingRateCents': 9500,
      'payRateCents': null,
    });
    expect(
      m.history.single,
      const RateEntry(from: kEarliestRateDate, billingRateCents: 9500),
    );
    expect(MemberRates.fromMap({}).isEmpty, isTrue);
    expect(
      MemberRates.fromMap({
        'history': [
          {'from': '2026-06-01', 'payRateCents': 3000},
          {'from': 'nonsense'},
          'junk',
        ],
      }).history.single.payRateCents,
      3000,
    );
  });

  test('entries with impossible or malformed dates are dropped', () {
    for (final bad in [
      '2026-02-30',
      '2026-1-01',
      '2026/10/13',
      'abcd-ef-gh',
      '2026-13-01',
    ]) {
      expect(isValidYmd(bad), isFalse, reason: bad);
      expect(
        MemberRates.fromMap({
          'history': [
            {'from': bad, 'payRateCents': 1},
          ],
        }).isEmpty,
        isTrue,
        reason: bad,
      );
    }
    expect(isValidYmd('2028-02-29'), isTrue);
    expect(isValidYmd(kEarliestRateDate), isTrue);
  });

  test('history sorts oldest first and finds the rate in force', () {
    expect(rates.history.first.from, '2026-06-01');
    expect(rates.on('2026-05-31'), isNull);
    expect(rates.on('2026-06-01')!.billingRateCents, 8000);
    expect(rates.on('2026-10-31')!.billingRateCents, 8000);
    expect(rates.on('2026-11-01')!.billingRateCents, 9000);
    expect(rates.latest!.from, '2026-11-01');
  });

  test('equality is by value, so an identical snapshot changes nothing', () {
    final again = MemberRates.fromMap({
      'history': [
        {'from': '2026-06-01', 'billingRateCents': 8000, 'payRateCents': 3000},
        {'from': '2026-11-01', 'billingRateCents': 9000, 'payRateCents': 3500},
      ],
    });
    expect(again, rates);
    expect(again.hashCode, rates.hashCode);
    expect(again == MemberRates.none, isFalse);
  });

  test('rows read newest first with the stretch each covers', () {
    expect(rateRows(rates, fmt).map((r) => r.label), [
      '2026-11-01 onwards',
      '2026-06-01 to 2026-10-31',
    ]);
    expect(rateGapLabel(rates, fmt), 'Before 2026-06-01');
    final migrated = MemberRates([
      const RateEntry(from: kEarliestRateDate, payRateCents: 1),
      const RateEntry(from: '2026-03-01', payRateCents: 2),
    ]);
    expect(rateRows(migrated, fmt).map((r) => r.label), [
      '2026-03-01 onwards',
      'Up to 2026-02-28',
    ]);
    expect(rateGapLabel(migrated, fmt), isNull);
    expect(
      rateRows(
        MemberRates([const RateEntry(from: kEarliestRateDate)]),
        fmt,
      ).single.label,
      'Always',
    );
  });

  test('each entry is priced by the rate on its own work date', () {
    final book = RateBook(rates: {'u1': rates}, billable: {'p1'});
    final entries = [
      // Before any rate: blank, adds nothing.
      testEntry(id: 'a', uid: 'u1', workDate: '2026-05-20', minutes: 60),
      testEntry(id: 'b', uid: 'u1', workDate: '2026-10-31', minutes: 60),
      testEntry(id: 'c', uid: 'u1', workDate: '2026-11-02', minutes: 60),
    ];
    expect(book.amounts(entries.take(1)), (bill: null, pay: null));
    expect(book.amounts(entries), (bill: 17000, pay: 6500));
    expect(book.hasRates, isTrue);
  });
}
