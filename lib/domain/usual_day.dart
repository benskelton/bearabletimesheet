class HistoryEntry({
  required final String workDate,
  required final String projectId,
  required final String categoryId,
  required final String description,
  required final int durationMinutes,
});

class ProposedEntry({
  required final String projectId,
  required final String categoryId,
  required final String description,
  required final int durationMinutes,
});

DateTime? _parseIsoDate(String workDate) {
  final parts = workDate.split('-');
  if (parts.length != 3) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return DateTime.utc(year, month, day);
}

/// Usual day from the last ~4 weeks. Disabled until at least two of those
/// days exist.
///
/// When [weekday] is set (DateTime weekday, Monday=1), only that weekday
/// counts. Omit it to use every day.
List<ProposedEntry>? proposeUsualDay({
  required List<HistoryEntry> history,
  int? weekday,
  required DateTime asOf,
}) {
  final cutoff = asOf.toUtc().subtract(const Duration(days: 28));
  final byDate = <String, List<HistoryEntry>>{};
  for (final entry in history) {
    final date = _parseIsoDate(entry.workDate);
    if (date == null) continue;
    if (weekday != null && date.weekday != weekday) continue;
    if (date.isBefore(DateTime.utc(cutoff.year, cutoff.month, cutoff.day))) {
      continue;
    }
    byDate.putIfAbsent(entry.workDate, () => []).add(entry);
  }
  if (byDate.length < 2) return null;

  final pairCounts = <String, int>{};
  final durationVotes = <String, Map<int, int>>{};
  final descriptionVotes = <String, Map<String, int>>{};
  for (final rows in byDate.values) {
    final seenPairs = <String>{};
    for (final row in rows) {
      final key = '${row.projectId}|${row.categoryId}';
      if (seenPairs.add(key)) {
        pairCounts[key] = (pairCounts[key] ?? 0) + 1;
      }
      final durations = durationVotes.putIfAbsent(key, () => {});
      durations[row.durationMinutes] =
          (durations[row.durationMinutes] ?? 0) + 1;
      final descriptions = descriptionVotes.putIfAbsent(key, () => {});
      final label = row.description.trim();
      if (label.isNotEmpty) {
        descriptions[label] = (descriptions[label] ?? 0) + 1;
      }
    }
  }

  final needed = (byDate.length / 2).ceil();
  final proposed = <ProposedEntry>[];
  final ranked = pairCounts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final MapEntry(:key, :value) in ranked) {
    if (value < needed) continue;
    final description = _mode(descriptionVotes[key] ?? const <String, int>{});
    if (description == null || description.isEmpty) continue;
    final parts = key.split('|');
    proposed.add(
      ProposedEntry(
        projectId: parts[0],
        categoryId: parts[1],
        description: description,
        durationMinutes: _mode(durationVotes[key] ?? const <int, int>{}) ?? 60,
      ),
    );
  }
  if (proposed.isEmpty) return null;
  return proposed;
}

K? _mode<K>(Map<K, int> votes) {
  K? best;
  var bestCount = -1;
  for (final entry in votes.entries) {
    if (entry.value > bestCount) {
      best = entry.key;
      bestCount = entry.value;
    }
  }
  return best;
}
