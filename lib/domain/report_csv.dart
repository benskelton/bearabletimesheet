import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/models.dart';

/// Formula leads (= + - @ | ` \) and invisible/whitespace/control prefixes get
/// a leading apostrophe so Excel and Sheets keep the cell as text, while benign
/// punctuation such as "(Internal)" or "#1" stays clean.
const _csvLeadStrip =
    ' \t\r\n\ufeff\x0b\x0c\x00'
    '\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a'
    '\u200b\u200c\u200d\u200e\u200f\u2028\u2029\u202a\u202b\u202c\u202d\u202e\u2060'
    '\u202f\u205f\u3000\u00ad'
    '\u2061\u2062\u2063\u2064\u2066\u2067\u2068\u2069'
    '\u061c\u115f\u1160\u3164\uffa0\u034f\u17b4\u17b5\u180e'
    '\u0600\u0601\u0602\u0603\u0604\u0605\u06dd';

const _csvFormulaLeads =
    '=+-@|`\\'
    '\uff1d\uff0b\uff0d\uff20\uff5c\uff3c\uff40'
    '\u2212\u2012\u2013\u2014\u2015\ufe58\ufe63'
    '\u2010\u2011'
    '\u2043\u058a\u1400\u1806'
    '\ufe66\u207c\u2254\u2035'
    '\ufe62\u207a\u208a\u208b\u2795\u2796\u02d6\u02d7\u2213\u2e3a\u2e3b'
    '\u00b1\u2052\u2216'
    '\u29f5\u29f9\u2016\u01c0\u01c1\u2225\u00a6'
    '\u2223\u23d0\u2502\u2503\u2758\u237f'
    '\u2e17\u2e40\u05be\u301c\u3030\u02cb\u02ce\u2032'
    // Small / subscript forms that NFKC-fold to ASCII = @ \\ or a minus lead.
    '\ufe6b\ufe68\u208c\u207b';

const _csvRawPrefixLeads = '\t\r\ufeff\x0b\x0c\x00';

final _invisibleOrControlLead = RegExp(
  r'^[\p{Mn}\p{Me}\p{Cf}\p{Cc}]',
  unicode: true,
);

bool _isLeadNoise(int rune) {
  final ch = String.fromCharCode(rune);
  if (_csvLeadStrip.contains(ch)) return true;
  if (_invisibleOrControlLead.hasMatch(ch)) return true;
  return rune >= 0xE0000 && rune <= 0xE007F;
}

bool _needsFormulaEscape(String text) {
  if (text.isEmpty) return false;
  final first = String.fromCharCode(text.runes.first);
  if (_csvFormulaLeads.contains(first) || _csvRawPrefixLeads.contains(first)) {
    return true;
  }
  for (final rune in text.runes) {
    if (_isLeadNoise(rune)) continue;
    return _csvFormulaLeads.contains(String.fromCharCode(rune));
  }
  return false;
}

final _needsQuotes = RegExp('[,"\n\r]');

/// A number we formatted ourselves. Written as is, so a negative stays a
/// number in Excel and Sheets instead of being escaped as text.
class CsvNumber {
  const CsvNumber(this.text);
  final String text;
}

String csvCell(Object? value) {
  if (value is CsvNumber) return value.text;
  var text = '${value ?? ''}';
  if (_needsFormulaEscape(text)) {
    text = "'$text";
  }
  if (_needsQuotes.hasMatch(text)) {
    return '"${text.replaceAll('"', '""')}"';
  }
  return text;
}

String csvTable(List<String> header, Iterable<List<Object?>> rows) {
  final lines = [
    header.map(csvCell).join(','),
    for (final row in rows) row.map(csvCell).join(','),
  ];
  return '${lines.join('\n')}\n';
}

/// Decimal hours, as the full entries export writes them.
String csvHours(int minutes) => (minutes / 60).toStringAsFixed(2);

/// One summary table (by project, worker or category) as CSV.
String hoursReportCsv(String keyHeader, Map<String, int> minutesByKey) =>
    csvTable(
      [keyHeader, 'hours'],
      [
        for (final e in minutesByKey.entries) [e.key, csvHours(e.value)],
      ],
    );

typedef ShortDay = ({String email, String ymd, int logged, int expected});

/// Active people who logged less than expected, day by day, in [start, end].
List<ShortDay> shortDayRows({
  required List<TimeEntry> entries,
  required List<TenantMember> members,
  required String start,
  required String end,
}) {
  final rows = <ShortDay>[];
  var cursor = parseYmd(start);
  final last = parseYmd(end);
  final active = members.where((m) => m.status == 'active').toList();
  while (!cursor.isAfter(last)) {
    final ymd = formatYmd(cursor);
    for (final m in active) {
      final expected = m.expectedForWeekday(cursor.weekday);
      if (expected <= 0) continue;
      final logged = entries
          .where((e) => e.uid == m.uid && e.workDate == ymd)
          .fold<int>(0, (s, e) => s + e.durationMinutes);
      if (logged < expected) {
        rows.add((
          email: m.email,
          ymd: ymd,
          logged: logged,
          expected: expected,
        ));
      }
    }
    cursor = addDays(cursor, 1);
  }
  return rows;
}

String shortDaysCsv(List<ShortDay> rows) => csvTable(
  ['worker', 'date', 'logged_hours', 'expected_hours'],
  [
    for (final r in rows)
      [r.email, r.ymd, csvHours(r.logged), csvHours(r.expected)],
  ],
);

String reportCsvFilename(String report, String startYmd, String endYmd) =>
    '${report}_${startYmd}_to_$endYmd.csv';
