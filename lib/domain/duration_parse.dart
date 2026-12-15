const int kDurationStepMinutes = 15;
const int kMinDurationMinutes = 15;
const int kMaxDurationMinutes = 24 * 60;

/// True when adding [adding] minutes to [logged] would pass a day's 24 hours.
/// The one place the daily cap is checked on the client; the server checks
/// it again.
bool exceedsDayCap(int logged, int adding) =>
    logged + adding > kMaxDurationMinutes;
const int kSliderMaxDurationMinutes = 8 * 60;

int snapToQuarterHour(int minutes) {
  var snapped =
      ((minutes + kDurationStepMinutes ~/ 2) ~/ kDurationStepMinutes) *
      kDurationStepMinutes;
  if (snapped < kMinDurationMinutes) snapped = kMinDurationMinutes;
  if (snapped > kMaxDurationMinutes) snapped = kMaxDurationMinutes;
  return snapped;
}

/// Fullwidth digits and punctuation from CJK IMEs → ASCII so `８：３０` parses.
String halfwidthAsciiGlyphs(String raw) {
  final out = StringBuffer();
  for (final unit in raw.runes) {
    if (unit >= 0xFF01 && unit <= 0xFF5E) {
      out.writeCharCode(unit - 0xFEE0);
    } else {
      out.writeCharCode(unit);
    }
  }
  return out.toString();
}

/// Parses `8`, `1.5`, `1½`, `1/2`, `1 1/2`, `1,5`, `1:30`, `8 30`, `90`, `90m`, `90min`, `6h`, `1hr` into minutes, then snaps to 15.
///
/// Mid-type forms such as `8:3` / `8 3` (en route to `8:30`) and `2h1` (en route to
/// `2h15`) stay unresolved on blur and save so they never become whole hours.
int? parseDurationInput(String raw) {
  // Halfwidth first; keep spaces until clock forms are recognized.
  var s = halfwidthAsciiGlyphs(raw).trim().toLowerCase();
  if (s.isEmpty) return null;

  // Vulgar fractions (`1½`, `½`) before space/clock so they become decimal hours.
  s = _expandVulgarFractions(s);
  // ASCII fractions (`1 1/2`, `1/2`, `3/4`) → decimals before space collapse
  // would turn `1 1/2` into `11/2`.
  s = _expandAsciiFractions(s);

  // Space-separated clock (`8 30`, `８　３０`) before collapsing whitespace —
  // otherwise `8 30` becomes `830` minutes and mid-type `8 3` becomes `83`.
  if (RegExp(r'^(\d{1,2})\s+(\d{1,2})$').firstMatch(s) case final spaced?) {
    return _clockHoursMinutes(spaced[1], spaced[2]);
  }

  // ASCII and Unicode spaces (incl. ideographic) so `1 : 30` and `2h 15` parse.
  s = s.replaceAll(RegExp(r'\s+'), '');
  // Paste/IME clock separators (ratio colon, Word hyphens, ASCII '-') → `:`.
  s = s.replaceAllMapped(
    RegExp(
      r'(\d)[\u2236\ua789\u02d0\ufe55\u2010\u2011\u2012\u2013\u2014\u2015\ufe58\ufe63-](\d)',
    ),
    (m) => '${m[1]}:${m[2]}',
  );
  // `1,5` is 1.5 hours. Leave `1:30` alone.
  if (!s.contains(':') && ','.allMatches(s).length == 1) {
    s = s.replaceFirst(',', '.');
  }
  // Trailing decimal with no fraction (`15.` / mid-type `1.`) is incomplete —
  // not fifteen hours, and not yet `1.5`.
  if (RegExp(r'^\d+\.$').hasMatch(s)) return null;

  if (RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(s) case final colon?) {
    return _clockHoursMinutes(colon[1], colon[2]);
  }

  if (RegExp(r'^(\d+(?:\.\d+)?)h(?:(\d+)m?)?$').firstMatch(s) case final hm?) {
    final hours = hm[1];
    if (hours == null) return null;
    final minsPart = hm[2];
    // `2h1` while typing `2h15` — complete forms end in `m` (`2h1m`) or two digits.
    if (minsPart != null && minsPart.length == 1 && !s.endsWith('m')) {
      return null;
    }
    return _snapParsed(
      (double.parse(hours) * 60).round() + int.parse(minsPart ?? '0'),
    );
  }

  if (RegExp(r'^(\d+(?:\.\d+)?)(?:hours?|hrs?)$').firstMatch(s)
      case final hoursWord?) {
    final hours = hoursWord[1];
    if (hours == null) return null;
    return _snapParsed((double.parse(hours) * 60).round());
  }

  if (RegExp(r'^(\d+(?:\.\d+)?)(?:minutes?|mins?|m)$').firstMatch(s)
      case final onlyM?) {
    final minutes = onlyM[1];
    if (minutes == null) return null;
    return _snapParsed(double.parse(minutes).round());
  }

  if (s.contains('.')) {
    final hours = double.tryParse(s);
    if (hours == null) return null;
    return _snapParsed((hours * 60).round());
  }

  final whole = int.tryParse(s);
  if (whole == null) return null;
  // 1–9 are hours so `8` matches `8.0` / `8:00`. 10+ is minutes so `15` and
  // `90` stay a quarter-hour and an hour and a half.
  if (whole >= 1 && whole <= 9) {
    return _snapParsed(whole * 60);
  }
  return _snapParsed(whole);
}

/// `1½` → `1.5`, lone `½`/`¼`/`¾` → `0.5`/`0.25`/`0.75`.
String _expandVulgarFractions(String raw) {
  var s = raw;
  s = s.replaceAllMapped(RegExp(r'(\d)½'), (m) => '${m[1]}.5');
  s = s.replaceAllMapped(RegExp(r'(\d)¼'), (m) => '${m[1]}.25');
  s = s.replaceAllMapped(RegExp(r'(\d)¾'), (m) => '${m[1]}.75');
  s = s.replaceAll('½', '0.5');
  s = s.replaceAll('¼', '0.25');
  s = s.replaceAll('¾', '0.75');
  return s;
}

/// Typed halves/quarters (`1 1/2`, `1/2`, `3/4`) → decimals. Only /2 and /4
/// so `8/30` stays unresolved rather than a surprise 0.27h.
String _expandAsciiFractions(String raw) {
  var s = raw;
  s = s.replaceAllMapped(RegExp(r'(\d+)\s+(\d+)\s*/\s*([24])(?![\d/])'), (m) {
    final whole = int.parse(m[1]!);
    final num = int.parse(m[2]!);
    final den = int.parse(m[3]!);
    final hours = whole + (num / den);
    return _fractionDecimal(hours);
  });
  s = s.replaceAllMapped(RegExp(r'(?<![\d.])(\d+)\s*/\s*([24])(?![\d/])'), (m) {
    final num = int.parse(m[1]!);
    final den = int.parse(m[2]!);
    return _fractionDecimal(num / den);
  });
  return s;
}

String _fractionDecimal(double hours) {
  if (hours == hours.roundToDouble()) return '${hours.round()}';
  var text = hours.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  return text.replaceFirst(RegExp(r'\.$'), '');
}

/// `H:MM` / spaced clock. One-digit minutes stay incomplete (`8:3`, `8 3`).
int? _clockHoursMinutes(String? hours, String? minutes) {
  if (hours == null || minutes == null) return null;
  // One-digit minutes (`8:3` en route to `8:30`) is incomplete — not 8:03,
  // and not eight hours on blur/save either.
  if (minutes.length == 1) return null;
  final h = int.parse(hours);
  final m = int.parse(minutes);
  if (m > 59) return null;
  return _snapParsed(h * 60 + m);
}

/// Quarter-hour snap, or null when empty/negative or already over 24 hours.
int? _snapParsed(int minutes) {
  if (minutes <= 0 || minutes > kMaxDurationMinutes) return null;
  return snapToQuarterHour(minutes);
}

String formatDurationMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  if (m == 0) return '${h}h';
  return '$h:${m.toString().padLeft(2, '0')}';
}

/// Live hybrid-control readout: `15m`, `1h`, `1h 15m`.
String formatDurationReadout(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  if (m == 0) return '${h}h';
  return '${h}h ${m}m';
}

/// Clock hours for a day score: `0:00`, `6:15`, `8:00`.
String formatHoursMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return '$h:${m.toString().padLeft(2, '0')}';
}

/// Compact project-total style: `0h`, `4h`, `5h30m`.
String formatHoursSoFar(int minutes) {
  if (minutes <= 0) return '0h';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  if (m == 0) return '${h}h';
  return '${h}h${m}m';
}

/// Expected-day hours for admin fields and previews: `8`, `7.5`, `0.5`.
String formatExpectedHours(int minutes) {
  if (minutes <= 0) return '0';
  if (minutes % 60 == 0) return '${minutes ~/ 60}';
  final whole = minutes ~/ 60;
  final frac = minutes % 60;
  if (frac == 15) return '$whole.25';
  if (frac == 30) return '$whole.5';
  if (frac == 45) return '$whole.75';
  final raw = (minutes / 60).toStringAsFixed(2);
  return raw.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// Admin expected-hours field: `8`, `7.5`, `7,5`, `7½`, fullwidth. Empty → 0.
/// Incomplete (`7.` / `7,`) and garbage stay unresolved so mid-type does not wipe.
int? parseExpectedHoursInput(String raw) {
  var s = halfwidthAsciiGlyphs(raw).trim().toLowerCase();
  if (s.isEmpty) return 0;
  s = _expandVulgarFractions(s);
  s = _expandAsciiFractions(s);
  if (!s.contains(':') && ','.allMatches(s).length == 1) {
    s = s.replaceFirst(',', '.');
  }
  if (RegExp(r'^\d+\.$').hasMatch(s)) return null;
  final hours = double.tryParse(s);
  if (hours == null) return null;
  if (hours < 0) return null;
  final rawMinutes = (hours * 60).round();
  if (rawMinutes <= 0) return 0;
  return snapToQuarterHour(rawMinutes).clamp(0, kMaxDurationMinutes);
}
