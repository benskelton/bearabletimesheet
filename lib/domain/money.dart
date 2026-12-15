/// Money in whole cents, one currency, no symbol: the workspace knows what
/// it bills in. Shown as 1,234.50; written to CSV as 1234.50.
library;

const kMaxHourlyRate = 100000;

String formatMoney(int cents) {
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = (abs ~/ 100).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final out = '$grouped.${(abs % 100).toString().padLeft(2, '0')}';
  return negative ? '-$out' : out;
}

/// Blank for unknown, so spreadsheets sum only known values.
String csvMoney(int? cents) =>
    cents == null ? '' : (cents / 100).toStringAsFixed(2);

/// Rate field text to cents. Blank is null (not set). Returns an error
/// message instead when the text is not a sensible hourly rate.
({int? cents, String? error}) parseRateInput(String text) {
  final t = text.trim().replaceAll(',', '');
  if (t.isEmpty) return (cents: null, error: null);
  final m = RegExp(r'^(\d{1,6})(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return (cents: null, error: 'error');
  final cents =
      int.parse(m[1]!) * 100 + int.parse((m[2] ?? '0').padRight(2, '0'));
  if (cents > kMaxHourlyRate * 100) return (cents: null, error: 'error');
  return (cents: cents, error: null);
}

/// Cents back to field text: 95, 95.50.
String rateFieldText(int? cents) {
  if (cents == null) return '';
  if (cents % 100 == 0) return '${cents ~/ 100}';
  return (cents / 100).toStringAsFixed(2);
}
