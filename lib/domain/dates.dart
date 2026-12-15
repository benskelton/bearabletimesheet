String pad2(int n) => n.toString().padLeft(2, '0');

String formatYmd(DateTime date) =>
    '${date.year}-${pad2(date.month)}-${pad2(date.day)}';

DateTime parseYmd(String ymd) {
  final p = ymd.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

/// True for a real calendar date written YYYY-MM-DD (or the earliest-rate
/// sentinel 0001-01-01). Rejects 2026-02-30, 2026-1-1 and the like.
bool isValidYmd(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(ymd);
  if (m == null) return false;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final dt = DateTime.utc(y, mo, d);
  return dt.year == y && dt.month == mo && dt.day == d;
}

/// [date] moved by [days] calendar days, at local midnight.
///
/// Never `add(Duration(days: n))`: across a clock change that lands an hour
/// off and can name the wrong day.
DateTime addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

DateTime mondayOf(DateTime date) => addDays(date, 1 - date.weekday);

List<DateTime> weekDates(DateTime anyDay) {
  final monday = mondayOf(DateTime(anyDay.year, anyDay.month, anyDay.day));
  return [for (var i = 0; i < 7; i++) addDays(monday, i)];
}

/// Work dates strictly before [today] that already have entries, chronological.
List<String> historyDates(Iterable<String> workDates, String today) {
  final dates = workDates.toSet().toList()..sort();
  return dates.where((d) => d.compareTo(today) < 0).toList();
}

DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

enum ReportPreset { thisWeek, lastWeek, last7Days, thisMonth }

/// Inclusive start/end for a report preset, clipped to [today] (no future days).
({DateTime start, DateTime end}) reportPresetRange(
  ReportPreset preset,
  DateTime today,
) {
  final day = dateOnly(today);
  return switch (preset) {
    ReportPreset.thisWeek => (start: mondayOf(day), end: day),
    ReportPreset.lastWeek => (
      start: addDays(mondayOf(day), -7),
      end: addDays(mondayOf(day), -1),
    ),
    ReportPreset.last7Days => (start: addDays(day, -6), end: day),
    ReportPreset.thisMonth => (
      start: DateTime(day.year, day.month, 1),
      end: day,
    ),
  };
}

/// Reports CSV download name: dates joined with `_to_` (not concatenated).
String csvExportFilename(String startYmd, String endYmd) =>
    'timesheet_${startYmd}_to_$endYmd.csv';
