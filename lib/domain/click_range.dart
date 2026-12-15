import 'package:bearabletimesheet/domain/dates.dart';

/// A UTC calendar-day range for affiliate click counts (inclusive).
typedef ClickRange = ({DateTime start, DateTime end});

/// Last 30 UTC days, today included.
ClickRange defaultClickRange(DateTime now) {
  final u = now.toUtc();
  final end = DateTime.utc(u.year, u.month, u.day);
  return (start: end.subtract(const Duration(days: 29)), end: end);
}

/// "2026-09-12 to 2026-10-11".
String clickRangeLabel(ClickRange range) =>
    '${formatYmd(range.start)} to ${formatYmd(range.end)}';
