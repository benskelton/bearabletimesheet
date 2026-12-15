import 'dart:math' as math;

/// Project colours: eight hues 45 degrees apart in OKLCH (chroma about
/// 0.095), ordered so consecutive picks sit far apart on the wheel: 30, 210,
/// 120, 300, 75, 255, 165, 345 degrees. Lightness is set per hue so each holds
/// at least 4.5:1 as text on every light face of every workspace preset
/// (canvas, entry, chip, mist), since project names are written in them.
/// Earlier, paler versions in brackets.
const kProjectPalette = <int>[
  0xFF934E43, // brick (A55E53)
  0xFF006B79, // petrol (0A8393)
  0xFF586721, // olive (6D7D38)
  0xFF6C5692, // heather (7D67A4)
  0xFF815917, // mustard (956C2D)
  0xFF3A6396, // cornflower (4D76AB)
  0xFF116E50, // jade (328666)
  0xFF8A4D71, // mulberry (9C5D81)
];

/// ARGB for a project: [stored] when the project has one, else the palette
/// entry for its [index] in the workspace's project order.
int projectColourValue(int index, {int? stored}) {
  if (stored != null) return stored | 0xFF000000;
  return kProjectPalette[index % kProjectPalette.length];
}

/// Colours for a workspace's projects. Palette slots go by sorted id, so the
/// mapping is stable and the first eight never collide; slots taken by a
/// stored colour are not consumed. Unknown ids fall back to slot 0.
Map<String, int> projectColours(Iterable<({String id, int? stored})> projects) {
  final sorted = projects.toList()..sort((a, b) => a.id.compareTo(b.id));
  final out = <String, int>{};
  var slot = 0;
  for (final p in sorted) {
    out[p.id] = p.stored != null
        ? p.stored! | 0xFF000000
        : projectColourValue(slot++);
  }
  return out;
}

/// Parse a stored colour: an int, or '#RRGGBB' / 'RRGGBB'. Null otherwise.
int? parseStoredColour(Object? value) {
  if (value is int) return value | 0xFF000000;
  if (value is! String) return null;
  final hex = value.trim().replaceFirst('#', '');
  if (hex.length != 6) return null;
  final v = int.tryParse(hex, radix: 16);
  return v == null ? null : v | 0xFF000000;
}

/// One stretch of the day bar.
class BarSegment {
  const BarSegment({required this.projectId, required this.minutes});
  final String projectId;
  final int minutes;
}

/// Minutes per project, in first-seen order so the bar does not reshuffle.
List<BarSegment> barSegments(Iterable<({String projectId, int minutes})> rows) {
  final totals = <String, int>{};
  for (final r in rows) {
    if (r.minutes <= 0) continue;
    totals[r.projectId] = (totals[r.projectId] ?? 0) + r.minutes;
  }
  return [
    for (final e in totals.entries)
      BarSegment(projectId: e.key, minutes: e.value),
  ];
}

double _lum(int argb) {
  double ch(int v) {
    final c = v / 255;
    return c <= 0.03928 ? c / 12.92 : _pow24((c + 0.055) / 1.055);
  }

  return 0.2126 * ch((argb >> 16) & 0xFF) +
      0.7152 * ch((argb >> 8) & 0xFF) +
      0.0722 * ch(argb & 0xFF);
}

// A hand-rolled Newton fifth root used to stand in here; seeded at x it
// did not converge for dark channels and understated contrast.
double _pow24(double x) => math.pow(x, 2.4).toDouble();

/// WCAG contrast ratio between two opaque ARGB colours.
double contrastRatio(int a, int b) {
  final la = _lum(a), lb = _lum(b);
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
