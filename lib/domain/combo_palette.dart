import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';

/// Cap for ranked palette chips (compose is separate).
const kPaletteComboCap = 10;

/// One project+category+description combo for the day palette.
class RankedCombo {
  const RankedCombo({
    required this.projectId,
    required this.categoryId,
    required this.projectName,
    required this.categoryName,
    required this.description,
    required this.durationMinutes,
    required this.score,
    this.emojiConfigured,
  });

  final String projectId;
  final String categoryId;
  final String projectName;
  final String categoryName;
  final String description;
  final int durationMinutes;
  final int score;
  final String? emojiConfigured;

  String get emoji => emojiForCategory(
    projectId: projectId,
    categoryId: categoryId,
    configured: emojiConfigured,
  );

  String get identityKey => comboIdentityKey(
    projectId: projectId,
    categoryId: categoryId,
    description: description,
  );
}

String comboIdentityKey({
  required String projectId,
  required String categoryId,
  required String description,
}) => '$projectId|$categoryId|${description.trim()}';

bool sameCombo({
  required String projectId,
  required String categoryId,
  required String description,
  required TimeEntry entry,
}) =>
    entry.projectId == projectId &&
    entry.categoryId == categoryId &&
    entry.description.trim() == description.trim();

TimeEntry? findComboOnDay({
  required List<TimeEntry> day,
  required String projectId,
  required String categoryId,
  required String description,
}) {
  for (final e in day) {
    if (sameCombo(
      projectId: projectId,
      categoryId: categoryId,
      description: description,
      entry: e,
    )) {
      return e;
    }
  }
  return null;
}

/// Drop usual/copy rows that already exist on the day (exact combo).
List<ProposedEntry> skipCombosAlreadyOnDay({
  required List<ProposedEntry> proposed,
  required List<TimeEntry> onDay,
}) {
  final present = {
    for (final e in onDay)
      comboIdentityKey(
        projectId: e.projectId,
        categoryId: e.categoryId,
        description: e.description,
      ),
  };
  return [
    for (final row in proposed)
      if (!present.contains(
        comboIdentityKey(
          projectId: row.projectId,
          categoryId: row.categoryId,
          description: row.description,
        ),
      ))
        row,
  ];
}

/// Original core set; kept as a named slice for history, still part of the
/// full picker via [kCategoryEmojiAllowList].
const kCategoryEmojiHashFallback = <String>[
  '📁',
  '🔨',
  '💬',
  '📝',
  '🧪',
  '🎨',
  '📦',
  '🚀',
  '📊',
  '🔧',
  '💡',
  '🎯',
  '📚',
  '🧵',
  '🧩',
  '☕',
  '💻',
  '📱',
  '🔍',
  '🧱',
  '🧭',
  '📎',
  '📂',
  '📘',
  '🧠',
  '🏠',
  '🔬',
  '📞',
  '🤝',
  '⏳',
  '✅',
  '🌟',
  '📌',
  '✨',
  '🔐',
  '🌐',
  '🔔',
  '📋',
  '💰',
  '🐻',
];

/// Activity, face, and mild extras appended for the admin picker / hash pool.
const kCategoryEmojiActivityExtras = <String>[
  '🏃',
  '👥',
  '💭',
  '🙋',
  '🎤',
  '💾',
  '🐛',
  '📧',
  '📅',
  '🎧',
  '🚗',
  '🏁',
  '🔄',
  '📖',
  '🌱',
  '🧰',
  '🔌',
  '🧾',
  '⏰',
  '🎓',
  '🚶',
  '🎥',
  '🙂',
  '😊',
  '😉',
  '😄',
  '😁',
  '🤗',
  '👋',
  '🤔',
  '😎',
  '🤓',
  '😇',
  '😅',
  '😌',
  '😴',
  '🤩',
  '🥳',
  '👍',
  '👏',
];

/// Curated allow-list for Admin Projects and unset-category hash fallback.
const kCategoryEmojiAllowList = <String>[
  ...kCategoryEmojiHashFallback,
  ...kCategoryEmojiActivityExtras,
];

String emojiForCategory({
  required String projectId,
  required String categoryId,
  String? configured,
}) {
  final trimmed = configured?.trim();
  if (trimmed != null && trimmed.isNotEmpty) return trimmed;
  final key = '$projectId:$categoryId';
  var hash = 0;
  for (final code in key.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  return kCategoryEmojiAllowList[hash % kCategoryEmojiAllowList.length];
}

/// Often-logged chips captured for one calendar day.
///
/// The timesheet freezes this when the page opens or the selected day
/// changes, once history and categories have settled. Later entry edits
/// must not rebuild the order.
class PaletteSnapshot {
  const PaletteSnapshot({required this.dayYmd, required this.combos});

  final String dayYmd;
  final List<RankedCombo> combos;
}

/// Keep [held] while [dayYmd] matches. A new day, or the first load, takes
/// [fresh] only after [settled]. Until then the result is null so a loading
/// frame cannot lock the previous day's order.
PaletteSnapshot? holdPaletteSnapshot({
  required PaletteSnapshot? held,
  required String dayYmd,
  required bool settled,
  required List<RankedCombo> fresh,
}) {
  if (held != null && held.dayYmd == dayYmd) return held;
  if (!settled) return null;
  return PaletteSnapshot(
    dayYmd: dayYmd,
    combos: List<RankedCombo>.unmodifiable(fresh),
  );
}

/// Rank up to [kPaletteComboCap] combos from personalization (+ optional history).
List<RankedCombo> rankPaletteCombos({
  required Personalization personal,
  required List<Project> projects,
  required Map<String, List<TaskCategory>> categoriesByProject,
  List<HistoryEntry> history = const [],
  int cap = kPaletteComboCap,
}) {
  final projectName = {for (final p in projects) p.id: p.name};
  final categoryName = <String, String>{};
  final categoryEmoji = <String, String?>{};
  for (final MapEntry(:key, :value) in categoriesByProject.entries) {
    for (final c in value) {
      if (c.active) {
        categoryName['$key:${c.id}'] = c.name;
        categoryEmoji['$key:${c.id}'] = c.emoji;
      }
    }
  }

  final scores = <String, int>{};
  final durations = <String, int>{};
  final meta =
      <String, ({String projectId, String categoryId, String description})>{};

  // Latest workDate per combo wins so palette Add / bump use last combo duration.
  final lastByCombo = <String, ({String workDate, int minutes})>{};
  for (final row in history) {
    final desc = row.description.trim();
    if (desc.isEmpty) continue;
    final id = comboIdentityKey(
      projectId: row.projectId,
      categoryId: row.categoryId,
      description: desc,
    );
    final prev = lastByCombo[id];
    if (prev == null || row.workDate.compareTo(prev.workDate) >= 0) {
      lastByCombo[id] = (workDate: row.workDate, minutes: row.durationMinutes);
    }
  }

  void bump(
    String projectId,
    String categoryId,
    String description,
    int weight,
  ) {
    final desc = description.trim();
    if (desc.isEmpty) return;
    if (!projectName.containsKey(projectId)) return;
    if (!categoryName.containsKey('$projectId:$categoryId')) return;
    final id = comboIdentityKey(
      projectId: projectId,
      categoryId: categoryId,
      description: desc,
    );
    scores[id] = (scores[id] ?? 0) + weight;
    meta[id] = (
      projectId: projectId,
      categoryId: categoryId,
      description: desc,
    );
    durations.putIfAbsent(
      id,
      () =>
          lastByCombo[id]?.minutes ??
          durationMinutesForPair(
            lastDurationByPair: personal.lastDurationByPair,
            lastDurationMinutes: personal.lastDurationMinutes,
            projectId: projectId,
            categoryId: categoryId,
          ) ??
          60,
    );
  }

  for (final MapEntry(:key, :value) in personal.recentByPair.entries) {
    final parts = key.split(':');
    if (parts.length != 2) continue;
    var w = value.length + 3;
    for (final desc in value) {
      bump(parts[0], parts[1], desc, w);
      w = (w - 1).clamp(1, 99);
    }
  }
  for (final MapEntry(:key, :value) in personal.frequentByPair.entries) {
    final parts = key.split(':');
    if (parts.length != 2) continue;
    for (final desc in value) {
      bump(parts[0], parts[1], desc, 2);
    }
  }
  // Mild history boost so cold personalization still fills a palette.
  for (final row in history.take(40)) {
    bump(row.projectId, row.categoryId, row.description, 1);
  }

  final ranked = scores.entries.toList()
    ..sort((a, b) {
      final byScore = b.value.compareTo(a.value);
      if (byScore != 0) return byScore;
      return a.key.compareTo(b.key);
    });

  final out = <RankedCombo>[];
  for (final e in ranked) {
    if (out.length >= cap) break;
    final m = meta[e.key];
    if (m == null) continue;
    final pName = projectName[m.projectId];
    final cName = categoryName['${m.projectId}:${m.categoryId}'];
    if (pName == null || cName == null) continue;
    out.add(
      RankedCombo(
        projectId: m.projectId,
        categoryId: m.categoryId,
        projectName: pName,
        categoryName: cName,
        description: m.description,
        durationMinutes: durations[e.key] ?? 60,
        score: e.value,
        emojiConfigured: categoryEmoji['${m.projectId}:${m.categoryId}'],
      ),
    );
  }
  return out;
}
