import 'package:bearabletimesheet/domain/money.dart';
import 'package:bearabletimesheet/domain/report_csv.dart';
import 'package:bearabletimesheet/domain/reports.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  String label(String uid) => '$uid@paper.test';

  // Two projects each with a category called "Build": must not merge.
  final entries = [
    testEntry(id: 'a', uid: 'u1', workDate: '2026-10-05', minutes: 60),
    testEntry(
      id: 'b',
      uid: 'u1',
      workDate: '2026-10-06',
      minutes: 30,
      projectId: 'p2',
      projectName: 'Admin',
      categoryId: 'c9',
    ),
    testEntry(id: 'c', uid: 'u1', workDate: '2026-10-12', minutes: 45),
    testEntry(id: 'd', uid: 'u2', workDate: '2026-10-07', minutes: 120),
  ];

  test('person by project groups categories by id, not name', () {
    final people = personProjectReport(entries, label);
    expect(people.map((p) => p.label), ['u1@paper.test', 'u2@paper.test']);
    final u1 = people.first;
    expect(u1.minutes, 135);
    expect(u1.projects.values.map((p) => p.name), ['Admin', 'Core']);
    expect(u1.projects['p1']!.categories['c1']!.minutes, 105);
    expect(u1.projects['p2']!.categories['c9']!.minutes, 30);
    expect(
      personProjectCsv(people),
      'worker,project,category,hours,billable,billing_amount,pay_amount\n'
      'u1@paper.test,Admin,Build,0.50,no,,\n'
      'u1@paper.test,Admin,,0.50,no,,\n'
      'u1@paper.test,Core,Build,1.75,no,,\n'
      'u1@paper.test,Core,,1.75,no,,\n'
      'u1@paper.test,,,2.25,,,\n'
      'u2@paper.test,Core,Build,2.00,no,,\n'
      'u2@paper.test,Core,,2.00,no,,\n'
      'u2@paper.test,,,2.00,,,\n',
    );
  });

  test('ISO week labels handle year edges', () {
    expect(isoWeekLabel(DateTime(2026, 10, 5)), '2026-W41');
    expect(isoWeekLabel(DateTime(2026, 10, 11)), '2026-W41');
    expect(isoWeekLabel(DateTime(2021, 1, 3)), '2020-W53');
    expect(isoWeekLabel(DateTime(2024, 12, 30)), '2025-W01');
  });

  test('weekly grid has a column per Monday-start week and a total', () {
    final report = weeklyReport(
      entries,
      label,
      start: '2026-10-07',
      end: '2026-10-13',
    );
    expect(report.weeks.length, 2);
    expect(report.rows.first.weeks, [90, 45]);
    expect(report.rows.first.total, 135);
    expect(
      weeklyCsv(report),
      'worker,2026-W41,2026-W42,total,billing_amount,pay_amount\n'
      'u1@paper.test,1.50,0.75,2.25,,\n'
      'u2@paper.test,2.00,0.00,2.00,,\n',
    );
  });

  test('expected against actual: active members only, signed difference', () {
    final rows = expectedVsActual(
      entries: entries,
      members: [
        testMember(uid: 'u1', email: 'u1@paper.test'),
        testMember(uid: 'u2', email: 'u2@paper.test'),
        testMember(uid: 'u3', email: 'u3@paper.test', status: 'deactivated'),
      ],
      // Mon to Wed: 3 x 8h by default.
      start: '2026-10-05',
      end: '2026-10-07',
    );
    expect(rows.map((r) => r.label), ['u1@paper.test', 'u2@paper.test']);
    expect(rows.first.expected, 1440);
    expect(rows.first.actual, 135);
    expect(
      expectedCsv(rows),
      'worker,expected_hours,actual_hours,difference_hours,'
      'billing_amount,pay_amount\n'
      'u1@paper.test,24.00,2.25,-21.75,,\n'
      'u2@paper.test,24.00,2.00,-22.00,,\n',
    );
    expect(csvSignedHours(90).text, '1.50');
    expect(csvCell(csvSignedHours(-30)), '-0.50');
    expect(csvCell('-0.50'), "'-0.50");
  });

  test('filter narrows entries and, for a person, the member list', () {
    const f = ReportFilter(uid: 'u1', projectId: 'p1');
    expect(f.entries(entries).map((e) => e.id), ['a', 'c']);
    expect(f.members([testMember(uid: 'u1'), testMember(uid: 'u2')]).length, 1);
    expect(
      const ReportFilter(categoryId: 'c9').entries(entries).single.id,
      'b',
    );
    expect(ReportFilter.none.isEmpty, isTrue);
    expect(f.copyWith(uid: () => null).uid, isNull);
  });

  group('billing and pay', () {
    // u1: bills 80/h, paid 30/h. u2: paid 20/h, no billing rate.
    // Only Core (p1) is billable.
    final book = RateBook(
      rates: {
        'u1': MemberRates(const [
          RateEntry(
            from: kEarliestRateDate,
            billingRateCents: 8000,
            payRateCents: 3000,
          ),
        ]),
        'u2': MemberRates(const [
          RateEntry(from: kEarliestRateDate, payRateCents: 2000),
        ]),
      },
      billable: {'p1'},
    );

    test('billing counts billable projects only; unknown stays blank', () {
      // u1: 1:45 on Core billable, 0:30 on Admin not.
      final u1 = book.amounts(entries.where((e) => e.uid == 'u1'));
      expect(u1.bill, 14000);
      expect(u1.pay, 6750);
      final u2 = book.amounts(entries.where((e) => e.uid == 'u2'));
      expect(u2.bill, isNull);
      expect(u2.pay, 4000);
      // Totals sum known values only.
      final all = book.amounts(entries);
      expect(all.bill, 14000);
      expect(all.pay, 10750);
      expect(RateBook.empty.amounts(entries), (bill: null, pay: null));
      expect(book.hasRates, isTrue);
      expect(RateBook.empty.hasRates, isFalse);
    });

    test('totals by project carry billable and amounts in the CSV', () {
      final rows = totalsReport(
        entries,
        book,
        keyOf: (e) => e.projectId,
        labelOf: (e) => e.projectName,
        billableOf: (e) => book.isBillable(e.projectId),
      );
      expect(
        totalsCsv('project', rows),
        'project,hours,billable,billing_amount,pay_amount\n'
        'Core,3.75,yes,140.00,92.50\n'
        'Admin,0.50,no,0.00,15.00\n',
      );
      final people = totalsReport(
        entries,
        book,
        keyOf: (e) => e.uid,
        labelOf: (e) => label(e.uid),
      );
      expect(
        totalsCsv('worker', people),
        'worker,hours,billing_amount,pay_amount\n'
        'u1@paper.test,2.25,140.00,67.50\n'
        'u2@paper.test,2.00,,40.00\n',
      );
    });

    test('person by project, weekly and expected carry amounts', () {
      final csv = personProjectCsv(
        personProjectReport(entries, label, book: book),
        book: book,
      );
      expect(csv, contains('u1@paper.test,Core,Build,1.75,yes,140.00,52.50\n'));
      expect(csv, contains('u1@paper.test,Admin,,0.50,no,0.00,15.00\n'));
      expect(csv, contains('u2@paper.test,,,2.00,,,40.00\n'));
      final weekly = weeklyReport(
        entries,
        label,
        start: '2026-10-05',
        end: '2026-10-12',
        book: book,
      );
      expect(
        weeklyCsv(weekly),
        contains('u2@paper.test,2.00,0.00,2.00,,40.00'),
      );
      final expected = expectedVsActual(
        entries: entries,
        members: [testMember(uid: 'u1', email: 'u1@paper.test')],
        start: '2026-10-05',
        end: '2026-10-12',
        book: book,
      );
      expect(expected.single.amounts, (bill: 14000, pay: 6750));
    });

    test('money formatting and rate input', () {
      expect(formatMoney(123450), '1,234.50');
      expect(formatMoney(5), '0.05');
      expect(formatMoney(100000000), '1,000,000.00');
      expect(csvMoney(123450), '1234.50');
      expect(csvMoney(null), '');
      expect(parseRateInput('95').cents, 9500);
      expect(parseRateInput('1,250.5').cents, 125050);
      expect(parseRateInput('').cents, isNull);
      expect(parseRateInput('').error, isNull);
      for (final bad in ['-1', '1.234', 'abc', '100000.01', '1e3']) {
        expect(parseRateInput(bad).error, isNotNull, reason: bad);
      }
      expect(rateFieldText(9500), '95');
      expect(rateFieldText(9550), '95.50');
      expect(rateFieldText(null), '');
    });
  });
}
