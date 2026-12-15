import 'package:timezone/timezone.dart' as tz;

/// How long an admin unlock keeps that worker's day open.
const unlockWindow = Duration(hours: 24);

/// The `timezone` package has `Etc/UTC`, not `UTC`. Browsers report `UTC`.
tz.Location locationFor(String ianaTimeZone) {
  final raw = ianaTimeZone.trim();
  final name = (raw.isEmpty || raw == 'UTC' || raw == 'GMT') ? 'Etc/UTC' : raw;
  try {
    return tz.getLocation(name);
  } catch (_) {
    return tz.getLocation('Etc/UTC');
  }
}

bool knownTimeZone(String ianaTimeZone) {
  final raw = ianaTimeZone.trim();
  if (raw.isEmpty || raw.length > 80) return false;
  final name = (raw == 'UTC' || raw == 'GMT') ? 'Etc/UTC' : raw;
  try {
    tz.getLocation(name);
    return true;
  } catch (_) {
    return false;
  }
}

/// IANA id used by the timezone database (`UTC` → `Etc/UTC`).
String canonicalTimeZoneId(String ianaTimeZone) {
  final raw = ianaTimeZone.trim();
  if (raw.isEmpty || raw == 'UTC' || raw == 'GMT') return 'Etc/UTC';
  return raw;
}

/// Id we persist on a membership (`Etc/UTC` → `UTC`).
String storedTimeZoneId(String canonicalId) {
  if (canonicalId == 'Etc/UTC') return 'UTC';
  return canonicalId;
}

/// Local calendar date in [ianaTimeZone] (empty or unknown → UTC).
DateTime calendarToday(String? ianaTimeZone, {DateTime? nowUtc}) {
  try {
    final loc = locationFor(ianaTimeZone ?? 'UTC');
    final now = nowUtc == null
        ? tz.TZDateTime.now(loc)
        : tz.TZDateTime.from(nowUtc.toUtc(), loc);
    return DateTime(now.year, now.month, now.day);
  } catch (_) {
    final n = (nowUtc ?? DateTime.now()).toUtc();
    return DateTime(n.year, n.month, n.day);
  }
}

bool isFutureWorkDate({
  required DateTime workDate,
  required String ianaTimeZone,
  DateTime? nowUtc,
}) {
  final day = DateTime(workDate.year, workDate.month, workDate.day);
  return day.isAfter(calendarToday(ianaTimeZone, nowUtc: nowUtc));
}

String formatGmtOffset(Duration offset) {
  final totalMinutes = offset.inMinutes;
  final sign = totalMinutes >= 0 ? '+' : '-';
  final abs = totalMinutes.abs();
  final hours = abs ~/ 60;
  final minutes = abs % 60;
  if (minutes == 0) return 'GMT$sign$hours';
  return 'GMT$sign$hours:${minutes.toString().padLeft(2, '0')}';
}

class const TimeZoneOption({
  required final String id,
  required final String label,
  required final Duration offset,
  final List<String> aliases = const [],
}) {
  bool covers(String timeZoneId) =>
      id == timeZoneId || aliases.contains(timeZoneId);
}

/// Usual city per distinct offset/DST class. Other IANA names remain
/// searchable aliases on that row.
const _kPreferredTimeZoneIds = <String>[
  'Etc/UTC',
  'Europe/London',
  'Europe/Dublin',
  'Europe/Lisbon',
  'Europe/Paris',
  'Europe/Berlin',
  'Europe/Amsterdam',
  'Europe/Rome',
  'Europe/Madrid',
  'Europe/Athens',
  'Europe/Helsinki',
  'Europe/Bucharest',
  'Europe/Istanbul',
  'Europe/Moscow',
  'Africa/Lagos',
  'Africa/Cairo',
  'Africa/Johannesburg',
  'Africa/Nairobi',
  'Africa/Casablanca',
  'America/New_York',
  'America/Chicago',
  'America/Denver',
  'America/Los_Angeles',
  'America/Phoenix',
  'America/Anchorage',
  'America/Adak',
  'Pacific/Honolulu',
  'America/Halifax',
  'America/St_Johns',
  'America/Toronto',
  'America/Vancouver',
  'America/Mexico_City',
  'America/Bogota',
  'America/Lima',
  'America/Santiago',
  'America/Sao_Paulo',
  'America/Argentina/Buenos_Aires',
  'America/Caracas',
  'Atlantic/Azores',
  'Atlantic/Cape_Verde',
  'Asia/Dubai',
  'Asia/Tehran',
  'Asia/Karachi',
  'Asia/Kabul',
  'Asia/Kolkata',
  'Asia/Kathmandu',
  'Asia/Dhaka',
  'Asia/Yangon',
  'Asia/Bangkok',
  'Asia/Jakarta',
  'Asia/Manila',
  'Asia/Singapore',
  'Asia/Hong_Kong',
  'Asia/Shanghai',
  'Asia/Taipei',
  'Australia/Perth',
  'Asia/Seoul',
  'Asia/Tokyo',
  'Australia/Darwin',
  'Australia/Adelaide',
  'Australia/Brisbane',
  'Australia/Sydney',
  'Australia/Melbourne',
  'Pacific/Auckland',
  'Pacific/Fiji',
  'Pacific/Tongatapu',
  'Pacific/Chatham',
  'Pacific/Kiritimati',
  'Pacific/Pago_Pago',
  'Pacific/Tahiti',
  'Pacific/Marquesas',
  'Pacific/Gambier',
  'Pacific/Pitcairn',
  'Pacific/Norfolk',
  'Australia/Lord_Howe',
  'Pacific/Guadalcanal',
  'Pacific/Port_Moresby',
  'Pacific/Easter',
  'America/Miquelon',
  'America/Nuuk',
  'Atlantic/South_Georgia',
];

bool _isPickerLocation(String id) {
  if (id == 'Etc/UTC') return true;
  if (id.startsWith('Etc/') || id == 'Factory') return false;
  return id.contains('/');
}

String _preferredZoneId(Iterable<String> ids) {
  final set = ids.toSet();
  for (final id in _kPreferredTimeZoneIds) {
    if (set.contains(id)) return id;
  }
  final sorted = [...ids]
    ..sort((a, b) {
      final byLength = a.length.compareTo(b.length);
      return byLength != 0 ? byLength : a.compareTo(b);
    });
  return sorted.first;
}

/// Usual city list, west to east by offset at [nowUtc] (defaults to now).
/// Every other IANA zone of the same offset and DST still matches by alias.
List<TimeZoneOption> timeZonesByOffset({DateTime? nowUtc}) {
  final now = (nowUtc ?? DateTime.now()).toUtc();
  final winter = DateTime.utc(now.year, 1, 15);
  final summer = DateTime.utc(now.year, 7, 15);
  final groups = <String, List<String>>{};
  for (final entry in tz.timeZoneDatabase.locations.entries) {
    if (!_isPickerLocation(entry.key)) continue;
    final winterOff = tz.TZDateTime.from(
      winter,
      entry.value,
    ).timeZoneOffset.inMinutes;
    final summerOff = tz.TZDateTime.from(
      summer,
      entry.value,
    ).timeZoneOffset.inMinutes;
    groups.putIfAbsent('$winterOff/$summerOff', () => []).add(entry.key);
  }
  final choices = <TimeZoneOption>[];
  for (final ids in groups.values) {
    final id = _preferredZoneId(ids);
    final loc = tz.getLocation(id);
    final offset = tz.TZDateTime.from(now, loc).timeZoneOffset;
    final name = id == 'Etc/UTC' ? 'UTC' : id;
    choices.add(
      TimeZoneOption(
        id: id,
        label: '$name ${formatGmtOffset(offset)}',
        offset: offset,
        aliases: [
          for (final other in ids)
            if (other != id) other,
        ],
      ),
    );
  }
  choices.sort((a, b) {
    final byOffset = a.offset.compareTo(b.offset);
    if (byOffset != 0) return byOffset;
    return a.id.compareTo(b.id);
  });
  return choices;
}

/// Local midnight eight calendar days after [workDate], as UTC.
/// The work date stays open that day and the next seven. It locks at this
/// instant, so a day eight days ago is already closed.
DateTime editableUntilUtc({
  required DateTime workDate,
  required String ianaTimeZone,
}) {
  final location = locationFor(ianaTimeZone);
  final lockDay = DateTime.utc(
    workDate.year,
    workDate.month,
    workDate.day,
  ).add(const Duration(days: 8));
  return tz.TZDateTime(
    location,
    lockDay.year,
    lockDay.month,
    lockDay.day,
  ).toUtc();
}

bool isLockedForWorker({
  required DateTime editableUntil,
  required DateTime nowUtc,
  DateTime? unlockedUntilUtc,
}) {
  if (unlockedUntilUtc != null && nowUtc.isBefore(unlockedUntilUtc)) {
    return false;
  }
  return !nowUtc.isBefore(editableUntil);
}
