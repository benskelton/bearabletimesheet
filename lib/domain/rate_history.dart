import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/models.dart';

/// One line of the Earlier rates list.
typedef RateRow = ({RateEntry entry, String label});

/// Rate history newest first, each with the stretch it covers, e.g.
/// "1 Nov 2026 onwards", "1 Jun 2026 to 31 Oct 2026", "Up to 31 May 2026".
List<RateRow> rateRows(MemberRates rates, String Function(String ymd) fmt) {
  final h = rates.history;
  return [
    for (var i = h.length - 1; i >= 0; i--)
      (
        entry: h[i],
        label: _label(h[i], i + 1 < h.length ? h[i + 1] : null, fmt),
      ),
  ];
}

String _label(RateEntry e, RateEntry? next, String Function(String) fmt) {
  if (next == null) {
    return e.isEarliest ? Copy.rateAlways : Copy.rateOnwards(fmt(e.from));
  }
  final to = fmt(formatYmd(addDays(parseYmd(next.from), -1)));
  return e.isEarliest ? Copy.rateUpTo(to) : Copy.rateBetween(fmt(e.from), to);
}

/// "Before 1 Jun 2026" when the oldest entry has a start, else null.
String? rateGapLabel(MemberRates rates, String Function(String ymd) fmt) {
  final first = rates.history.isEmpty ? null : rates.history.first;
  if (first == null || first.isEarliest) return null;
  return Copy.rateBefore(fmt(first.from));
}
