import 'package:bearabletimesheet/copy.dart';

/// Letters, combining marks and digits in any script. Marks stay so that
/// scripts which build letters from them (Devanagari, Thai, accents in NFD)
/// keep their meaning.
final _kept = RegExp(r'[\p{L}\p{M}\p{N}]', unicode: true);

/// The comparison key for a project or category name: case folded, with
/// whitespace, punctuation, symbols and control characters removed. 'Le
/// PRoj', 'le-proj' and 'LE  PROJ!' all come out as 'leproj'.
///
/// Dart has no full case fold: lowercase, plus the folds it misses that
/// matter for names ('ß' and 'ẞ' to 'ss', final 'ς' to 'σ', long 'ſ' to
/// 's'). No NFKC either, so full-width 'ＡＢ' and 'AB' stay apart.
String normaliseName(String name) {
  final lower = name.toLowerCase().replaceAllMapped(
    _folds,
    (m) => _foldTo[m.group(0)!]!,
  );
  return _kept.allMatches(lower).map((m) => m.group(0)!).join();
}

const _foldTo = {'ß': 'ss', 'ẞ': 'ss', 'ς': 'σ', 'ſ': 's'};
final _folds = RegExp('[ßẞςſ]');

/// The existing name [candidate] clashes with, or null. [editingId] is left
/// out, so renaming a thing to a respelling of itself is allowed.
({String id, String name})? similarName(
  Iterable<({String id, String name})> existing,
  String candidate, {
  String? editingId,
}) {
  final key = normaliseName(candidate);
  if (key.isEmpty) return null;
  for (final e in existing) {
    if (e.id == editingId) continue;
    if (normaliseName(e.name) == key) return e;
  }
  return null;
}

/// Field error for a project or category name, or null when it will do.
/// Nothing typed yet is not an error (the button simply stays off); a name
/// with no letters or digits is; so is one similar to an existing name.
String? nameProblem(
  String candidate,
  Iterable<({String id, String name})> existing, {
  String? editingId,
}) {
  if (candidate.trim().isEmpty) return null;
  if (normaliseName(candidate).isEmpty) return Copy.nameNeedsLetters;
  final clash = similarName(existing, candidate, editingId: editingId);
  return clash == null ? null : Copy.alreadyGot(clash.name);
}
