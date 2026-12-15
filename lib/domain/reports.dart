import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/money.dart';
import 'package:bearabletimesheet/domain/report_csv.dart';

/// Optional person / project / category filter. Null means everyone/all.
class ReportFilter {
  const ReportFilter({this.uid, this.projectId, this.categoryId});

  final String? uid;
  final String? projectId;
  final String? categoryId;

  static const none = ReportFilter();

  bool get isEmpty => uid == null && projectId == null && categoryId == null;

  bool matches(TimeEntry e) =>
      (uid == null || e.uid == uid) &&
      (projectId == null || e.projectId == projectId) &&
      (categoryId == null || e.categoryId == categoryId);

  List<TimeEntry> entries(Iterable<TimeEntry> all) => [
    for (final e in all)
      if (matches(e)) e,
  ];

  /// Person filter narrows the people a report lists; project/category only
  /// narrow which hours count.
  List<TenantMember> members(Iterable<TenantMember> all) => [
    for (final m in all)
      if (uid == null || m.uid == uid) m,
  ];

  ReportFilter copyWith({
    String? Function()? uid,
    String? Function()? projectId,
    String? Function()? categoryId,
  }) => ReportFilter(
    uid: uid == null ? this.uid : uid(),
    projectId: projectId == null ? this.projectId : projectId(),
    categoryId: categoryId == null ? this.categoryId : categoryId(),
  );
}

/// Billing and pay amounts in cents. Null means nothing known to sum.
typedef Amounts = ({int? bill, int? pay});

/// Rates per person and which projects bill. Billing counts only hours on
/// billable projects; a person without a rate adds nothing and, alone, leaves
/// the amount blank. Totals sum only the known values.
class RateBook {
  const RateBook({this.rates = const {}, this.billable = const {}});

  final Map<String, MemberRates> rates;
  final Set<String> billable;

  static const empty = RateBook();

  /// True when any rate is on file; the screen hides money columns otherwise.
  bool get hasRates => rates.values.any((r) => r.hasAny);

  bool isBillable(String projectId) => billable.contains(projectId);

  /// The rate in force for [uid] on [workDate], if any.
  RateEntry? rateOn(String uid, String workDate) => rates[uid]?.on(workDate);

  /// Each entry priced at the rate in force on its own work date. A day with
  /// no rate adds nothing; a total is null only when no entry had a rate.
  Amounts amounts(Iterable<TimeEntry> entries) {
    int? bill;
    int? pay;
    for (final e in entries) {
      final r = rateOn(e.uid, e.workDate);
      if (r == null) continue;
      final b = r.billingRateCents;
      if (b != null) {
        bill =
            (bill ?? 0) +
            (isBillable(e.projectId) ? _cents(e.durationMinutes, b) : 0);
      }
      final p = r.payRateCents;
      if (p != null) pay = (pay ?? 0) + _cents(e.durationMinutes, p);
    }
    return (bill: bill, pay: pay);
  }

  static int _cents(int minutes, int rateCents) =>
      (minutes * rateCents / 60).round();
}

List<String> moneyCells(Amounts a) => [csvMoney(a.bill), csvMoney(a.pay)];

/// billing_amount, pay_amount; with a workspace currency the code joins
/// the header (billing_amount_usd) and the numbers stay plain.
List<String> moneyHeaders([String? currency]) => [
  csvMoneyHeader('billing_amount', currency),
  csvMoneyHeader('pay_amount', currency),
];

/// Entries grouped by key, in first-seen order.
Map<String, List<TimeEntry>> groupEntries(
  Iterable<TimeEntry> entries,
  String Function(TimeEntry) keyOf,
) {
  final out = <String, List<TimeEntry>>{};
  for (final e in entries) {
    (out[keyOf(e)] ??= []).add(e);
  }
  return out;
}

int minutesOf(Iterable<TimeEntry> entries) =>
    entries.fold(0, (s, e) => s + e.durationMinutes);

typedef TotalsRow = ({
  String label,
  int minutes,
  Amounts amounts,
  bool? billable,
});

/// Totals grouped by [keyOf], largest first. [billableOf] fills the
/// billable column when the grouping is by project.
List<TotalsRow> totalsReport(
  Iterable<TimeEntry> entries,
  RateBook book, {
  required String Function(TimeEntry) keyOf,
  required String Function(TimeEntry) labelOf,
  bool Function(TimeEntry)? billableOf,
}) {
  final rows = [
    for (final group in groupEntries(entries, keyOf).values)
      (
        label: labelOf(group.first),
        minutes: minutesOf(group),
        amounts: book.amounts(group),
        billable: billableOf?.call(group.first),
      ),
  ]..sort((a, b) => b.minutes.compareTo(a.minutes));
  return rows;
}

String totalsCsv(String keyHeader, List<TotalsRow> rows, {String? currency}) {
  final withBillable = rows.any((r) => r.billable != null);
  return csvTable(
    [
      keyHeader,
      'hours',
      if (withBillable) 'billable',
      ...moneyHeaders(currency),
    ],
    [
      for (final r in rows)
        [
          r.label,
          csvHours(r.minutes),
          if (withBillable) (r.billable ?? false) ? 'yes' : 'no',
          ...moneyCells(r.amounts),
        ],
    ],
  );
}

/// A node in the person / project / category tree.
class HoursNode {
  HoursNode(this.name);
  final String name;
  int minutes = 0;
  final entries = <TimeEntry>[];

  void add(TimeEntry e) {
    minutes += e.durationMinutes;
    entries.add(e);
  }
}

class ProjectHours extends HoursNode {
  ProjectHours(super.name, {this.billable = false});
  final bool billable;

  /// Keyed by category id, so equal names in two projects stay apart.
  final categories = <String, HoursNode>{};
}

class PersonProjectHours extends HoursNode {
  PersonProjectHours(super.label);
  String get label => name;

  /// Keyed by project id.
  final projects = <String, ProjectHours>{};
}

/// Hours per person, split by project, with categories under each project.
/// People sorted by label; projects and categories by name.
List<PersonProjectHours> personProjectReport(
  Iterable<TimeEntry> entries,
  String Function(String uid) labelOf, {
  RateBook book = RateBook.empty,
}) {
  final byUid = <String, PersonProjectHours>{};
  for (final e in entries) {
    final person = byUid.putIfAbsent(
      e.uid,
      () => PersonProjectHours(labelOf(e.uid)),
    )..add(e);
    final project = person.projects.putIfAbsent(
      e.projectId,
      () => ProjectHours(e.projectName, billable: book.isBillable(e.projectId)),
    )..add(e);
    project.categories
        .putIfAbsent(e.categoryId, () => HoursNode(e.categoryName))
        .add(e);
  }
  final people = byUid.values.toList()
    ..sort((a, b) => a.label.compareTo(b.label));
  for (final p in people) {
    final sorted = p.projects.entries.toList()
      ..sort((a, b) => a.value.name.compareTo(b.value.name));
    p.projects
      ..clear()
      ..addEntries(sorted);
    for (final proj in p.projects.values) {
      final cats = proj.categories.entries.toList()
        ..sort((a, b) => a.value.name.compareTo(b.value.name));
      proj.categories
        ..clear()
        ..addEntries(cats);
    }
  }
  return people;
}

/// One row per category, then a project subtotal (blank category), then a
/// person total (blank project and category).
String personProjectCsv(
  List<PersonProjectHours> people, {
  RateBook book = RateBook.empty,
  String? currency,
}) => csvTable(
  [
    'worker',
    'project',
    'category',
    'hours',
    'billable',
    ...moneyHeaders(currency),
  ],
  [
    for (final p in people) ...[
      for (final proj in p.projects.values) ...[
        for (final c in proj.categories.values)
          [
            p.label,
            proj.name,
            c.name,
            csvHours(c.minutes),
            proj.billable ? 'yes' : 'no',
            ...moneyCells(book.amounts(c.entries)),
          ],
        [
          p.label,
          proj.name,
          '',
          csvHours(proj.minutes),
          proj.billable ? 'yes' : 'no',
          ...moneyCells(book.amounts(proj.entries)),
        ],
      ],
      [
        p.label,
        '',
        '',
        csvHours(p.minutes),
        '',
        ...moneyCells(book.amounts(p.entries)),
      ],
    ],
  ],
);

/// ISO 8601 week label for the week holding [day], e.g. 2026-W41.
String isoWeekLabel(DateTime day) {
  // UTC dates: no clock changes, so day counts are exact.
  final d = DateTime.utc(day.year, day.month, day.day);
  final thursday = DateTime.utc(
    d.year,
    d.month,
    d.day + DateTime.thursday - d.weekday,
  );
  final jan1 = DateTime.utc(thursday.year);
  final week = thursday.difference(jan1).inDays ~/ 7 + 1;
  return '${thursday.year}-W${pad2(week)}';
}

/// Mondays of every week touching [start, end].
List<DateTime> weeksInRange(String start, String end) {
  final last = mondayOf(parseYmd(end));
  return [
    for (var w = mondayOf(parseYmd(start)); !w.isAfter(last); w = addDays(w, 7))
      w,
  ];
}

typedef WeeklyRow = ({
  String label,
  List<int> weeks,
  int total,
  Amounts amounts,
});

/// People as rows, ISO weeks (Monday start) as columns. Work dates are
/// already in the worker's calendar, so no zone maths is needed here.
({List<DateTime> weeks, List<WeeklyRow> rows}) weeklyReport(
  Iterable<TimeEntry> entries,
  String Function(String uid) labelOf, {
  required String start,
  required String end,
  RateBook book = RateBook.empty,
}) {
  final weeks = weeksInRange(start, end);
  final index = {for (var i = 0; i < weeks.length; i++) formatYmd(weeks[i]): i};
  final byUid = <String, List<int>>{};
  final counted = <String, List<TimeEntry>>{};
  for (final e in entries) {
    final i = index[formatYmd(mondayOf(parseYmd(e.workDate)))];
    if (i == null) continue;
    (byUid[e.uid] ??= List.filled(weeks.length, 0))[i] += e.durationMinutes;
    (counted[e.uid] ??= []).add(e);
  }
  final rows = [
    for (final MapEntry(:key, :value) in byUid.entries)
      (
        label: labelOf(key),
        weeks: value,
        total: value.fold<int>(0, (s, m) => s + m),
        amounts: book.amounts(counted[key]!),
      ),
  ]..sort((a, b) => a.label.compareTo(b.label));
  return (weeks: weeks, rows: rows);
}

String weeklyCsv(
  ({List<DateTime> weeks, List<WeeklyRow> rows}) report, {
  String? currency,
}) => csvTable(
  [
    'worker',
    for (final w in report.weeks) isoWeekLabel(w),
    'total',
    ...moneyHeaders(currency),
  ],
  [
    for (final r in report.rows)
      [
        r.label,
        for (final m in r.weeks) csvHours(m),
        csvHours(r.total),
        ...moneyCells(r.amounts),
      ],
  ],
);

typedef ExpectedRow = ({
  String label,
  int expected,
  int actual,
  Amounts amounts,
});

/// Active members: expected minutes from their weekday pattern over
/// [start, end], against what they logged.
List<ExpectedRow> expectedVsActual({
  required Iterable<TimeEntry> entries,
  required Iterable<TenantMember> members,
  required String start,
  required String end,
  RateBook book = RateBook.empty,
}) {
  final first = parseYmd(start);
  final last = parseYmd(end);
  final byUid = groupEntries(entries, (e) => e.uid);
  final rows = <ExpectedRow>[];
  for (final m in members) {
    if (m.status != 'active') continue;
    var expected = 0;
    for (var d = first; !d.isAfter(last); d = addDays(d, 1)) {
      expected += m.expectedForWeekday(d.weekday);
    }
    rows.add((
      label: m.email.isEmpty ? m.uid : m.email,
      expected: expected,
      actual: minutesOf(byUid[m.uid] ?? const []),
      amounts: book.amounts(byUid[m.uid] ?? const []),
    ));
  }
  rows.sort((a, b) => a.label.compareTo(b.label));
  return rows;
}

/// Signed decimal hours: negative is a shortfall, positive is overtime.
CsvNumber csvSignedHours(int minutes) =>
    CsvNumber(minutes < 0 ? '-${csvHours(-minutes)}' : csvHours(minutes));

String expectedCsv(List<ExpectedRow> rows, {String? currency}) => csvTable(
  [
    'worker',
    'expected_hours',
    'actual_hours',
    'difference_hours',
    ...moneyHeaders(currency),
  ],
  [
    for (final r in rows)
      [
        r.label,
        csvHours(r.expected),
        csvHours(r.actual),
        csvSignedHours(r.actual - r.expected),
        ...moneyCells(r.amounts),
      ],
  ],
);
