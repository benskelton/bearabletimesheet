import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';

class RankedItem({
  required final String id,
  required final String name,
  required final int usageCount,
  final DateTime? lastUsed,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is RankedItem && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

String _foldName(String value) =>
    halfwidthAsciiGlyphs(value).trim().toLowerCase();

List<RankedItem> rankPickerItems(List<RankedItem> items) {
  final copy = [...items];
  copy.sort((a, b) {
    final byCount = b.usageCount.compareTo(a.usageCount);
    if (byCount != 0) return byCount;
    final la = a.lastUsed;
    final lb = b.lastUsed;
    if (la != null && lb != null) {
      final byRecency = lb.compareTo(la);
      if (byRecency != 0) return byRecency;
    } else if (la != null) {
      return -1;
    } else if (lb != null) {
      return 1;
    }
    return _foldName(a.name).compareTo(_foldName(b.name));
  });
  return copy;
}

/// Filter keeps usage order. Exact name, then prefix, then contains, so
/// highlight 0 is the same pick Tab would commit.
List<RankedItem> filterTypeahead(List<RankedItem> ranked, String query) {
  final q = _foldName(query);
  if (q.isEmpty) return ranked;
  final exact = <RankedItem>[];
  final prefix = <RankedItem>[];
  final contains = <RankedItem>[];
  for (final item in ranked) {
    final name = _foldName(item.name);
    if (name == q) {
      exact.add(item);
    } else if (name.startsWith(q)) {
      prefix.add(item);
    } else if (name.contains(q)) {
      contains.add(item);
    }
  }
  return [...exact, ...prefix, ...contains];
}

/// Exact name if typed in full; otherwise the best prefix match, then the
/// first contains-match. Empty keeps the current pick so Tab does not replace
/// a primed project.
RankedItem? typeaheadCommit(List<RankedItem> items, String text) {
  final q = _foldName(text);
  if (q.isEmpty) return null;
  final match = filterTypeahead(items, text);
  if (match.isEmpty) return null;
  return match.where((item) => _foldName(item.name) == q).firstOrNull ??
      match.where((item) => _foldName(item.name).startsWith(q)).firstOrNull ??
      match.first;
}

/// Keep a valid selection; else same name; else last-used; else the only one.
RankedItem? resolveCategorySelection({
  required List<RankedItem> categories,
  required String? selectedId,
  required String? lastCategoryId,
  required String currentName,
}) {
  RankedItem? byId(String? id) =>
      id == null ? null : categories.where((c) => c.id == id).firstOrNull;

  final typed = _foldName(currentName);
  return byId(selectedId) ??
      (typed.isEmpty
          ? null
          : categories.where((c) => _foldName(c.name) == typed).firstOrNull) ??
      byId(lastCategoryId) ??
      (categories.length == 1 ? categories.first : null);
}

const kRecentDescriptionLimit = 5;
const kFrequentDescriptionLimit = 10;

/// Recent (latest first) then frequent chips for one project+category.
/// When that pair has none, this user's global recents — not the workspace's.
List<String> descriptionChipsForPair({
  required Map<String, List<String>> recentByPair,
  required Map<String, List<String>> frequentByPair,
  required String? projectId,
  required String? categoryId,
  List<String> globalRecent = const [],
}) {
  if (projectId == null || categoryId == null) return const [];
  final key = '$projectId:$categoryId';
  final pair = mergeDescriptionChips(
    recent: recentByPair[key] ?? const [],
    frequent: frequentByPair[key] ?? const [],
  );
  if (pair.isNotEmpty) return pair;
  return mergeDescriptionChips(recent: globalRecent, frequent: const []);
}

/// Last duration for this pair, else the global last, if either exists.
int? durationMinutesForPair({
  required Map<String, int> lastDurationByPair,
  required int? lastDurationMinutes,
  required String? projectId,
  required String? categoryId,
}) {
  if (projectId != null && categoryId != null) {
    final pair = lastDurationByPair['$projectId:$categoryId'];
    if (pair != null) return pair;
  }
  return lastDurationMinutes;
}

List<String> mergeDescriptionChips({
  required List<String> recent,
  required List<String> frequent,
}) {
  final out = <String>[];
  final seen = <String>{};
  void take(Iterable<String> texts, int limit) {
    var n = 0;
    for (final text in texts) {
      if (n >= limit) return;
      final trimmed = text.trim();
      if (trimmed.isEmpty) continue;
      // Fold fullwidth so `Ｓｔａｎｄｕｐ` does not sit beside `Standup`.
      final key = _foldName(trimmed);
      if (!seen.add(key)) continue;
      out.add(trimmed);
      n++;
    }
  }

  take(recent, kRecentDescriptionLimit);
  take(frequent, kFrequentDescriptionLimit);
  return out;
}

/// Most recent logged duration for an exact combo, if any.
///
/// Prefers the latest [HistoryEntry.workDate]; ties keep the later list item.
int? lastDurationMinutesForCombo({
  required List<HistoryEntry> history,
  required String projectId,
  required String categoryId,
  required String description,
}) {
  final desc = description.trim();
  if (desc.isEmpty) return null;
  String? bestDate;
  int? bestMinutes;
  for (final row in history) {
    if (row.projectId != projectId || row.categoryId != categoryId) continue;
    if (row.description.trim() != desc) continue;
    if (bestDate == null || row.workDate.compareTo(bestDate) >= 0) {
      bestDate = row.workDate;
      bestMinutes = row.durationMinutes;
    }
  }
  return bestMinutes;
}

/// Combo last duration when description is known, else pair / global last.
int? durationMinutesForCombo({
  required List<HistoryEntry> history,
  required Map<String, int> lastDurationByPair,
  required int? lastDurationMinutes,
  required String? projectId,
  required String? categoryId,
  required String? description,
}) {
  final desc = description?.trim() ?? '';
  if (projectId != null && categoryId != null && desc.isNotEmpty) {
    final combo = lastDurationMinutesForCombo(
      history: history,
      projectId: projectId,
      categoryId: categoryId,
      description: desc,
    );
    if (combo != null) return combo;
  }
  return durationMinutesForPair(
    lastDurationByPair: lastDurationByPair,
    lastDurationMinutes: lastDurationMinutes,
    projectId: projectId,
    categoryId: categoryId,
  );
}
