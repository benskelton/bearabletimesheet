import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';

/// One combo in the Demo MVP seed (exact complete at end of Usual day).
class DemoSeedCombo {
  const DemoSeedCombo({
    required this.projectId,
    required this.categoryId,
    required this.projectName,
    required this.categoryName,
    required this.description,
    required this.durationMinutes,
  });

  final String projectId;
  final String categoryId;
  final String projectName;
  final String categoryName;
  final String description;
  final int durationMinutes;

  ProposedEntry get proposed => ProposedEntry(
    projectId: projectId,
    categoryId: categoryId,
    description: description,
    durationMinutes: durationMinutes,
  );
}

/// Locked Demo MVP seed: two open Adds, then Usual day remainder → 8.0h.
///
/// Each combo uses a distinct project|category so Usual day keeps separate rows.
abstract final class DemoSeed {
  static const expectedMinutes = 480; // 8.0h

  static const addA = DemoSeedCombo(
    projectId: 'p1',
    categoryId: 'c1',
    projectName: 'Core',
    categoryName: 'Build',
    description: 'Client standup',
    durationMinutes: 60,
  );

  static const addB = DemoSeedCombo(
    projectId: 'p1',
    categoryId: 'c2',
    projectName: 'Core',
    categoryName: 'Meet',
    description: 'Ticket grooming',
    durationMinutes: 90,
  );

  /// Remaining usual combos dealt after A and B (sum 330 → exact 480).
  static const deal = <DemoSeedCombo>[
    DemoSeedCombo(
      projectId: 'p2',
      categoryId: 'c1',
      projectName: 'Platform',
      categoryName: 'Build',
      description: 'API work',
      durationMinutes: 120,
    ),
    DemoSeedCombo(
      projectId: 'p2',
      categoryId: 'c2',
      projectName: 'Platform',
      categoryName: 'Review',
      description: 'PR review',
      durationMinutes: 90,
    ),
    DemoSeedCombo(
      projectId: 'p3',
      categoryId: 'c1',
      projectName: 'Ops',
      categoryName: 'Support',
      description: 'Inbox sweep',
      durationMinutes: 60,
    ),
    DemoSeedCombo(
      projectId: 'p1',
      categoryId: 'c3',
      projectName: 'Core',
      categoryName: 'Docs',
      description: 'Release notes',
      durationMinutes: 60,
    ),
  ];

  static List<DemoSeedCombo> get allUsual => [addA, addB, ...deal];

  static int get openAddsMinutes => addA.durationMinutes + addB.durationMinutes;

  static int get dealMinutes =>
      deal.fold<int>(0, (s, c) => s + c.durationMinutes);

  static bool get mathExact =>
      openAddsMinutes + dealMinutes == expectedMinutes &&
      openAddsMinutes < expectedMinutes;

  /// Warm personalization so the palette ranks the usual set.
  static Personalization personalization({DateTime? asOf}) {
    final now = asOf ?? DateTime.utc(2026, 9, 19, 12);
    final counts = <String, int>{};
    final catCounts = <String, int>{};
    final lastDur = <String, int>{};
    final recent = <String, List<String>>{};
    final lastUsed = <String, DateTime>{};
    final global = <String>[];
    for (final c in allUsual) {
      counts[c.projectId] = (counts[c.projectId] ?? 0) + 4;
      final ck = '${c.projectId}:${c.categoryId}';
      catCounts[ck] = (catCounts[ck] ?? 0) + 4;
      lastDur[ck] = c.durationMinutes;
      recent[ck] = [c.description];
      lastUsed[c.projectId] = now;
      lastUsed[ck] = now;
      global.add(c.description);
    }
    return Personalization(
      projectCounts: counts,
      categoryCounts: catCounts,
      lastProjectId: addA.projectId,
      lastCategoryId: addA.categoryId,
      lastDurationMinutes: addA.durationMinutes,
      lastDurationByPair: lastDur,
      lastUsedAt: lastUsed,
      recentByPair: recent,
      frequentByPair: {
        for (final c in allUsual)
          '${c.projectId}:${c.categoryId}': [c.description],
      },
      globalRecent: global,
    );
  }

  /// Two prior same-weekdays so Usual day unlocks (last ~4 weeks).
  static List<TimeEntry> historyForWeekday({
    required DateTime filmDay,
    String uid = 'u1',
    String tenantId = 't1',
  }) {
    final out = <TimeEntry>[];
    var n = 0;
    for (final weeksAgo in [1, 2]) {
      final aligned = filmDay.subtract(Duration(days: 7 * weeksAgo));
      final ymd = formatYmd(aligned);
      for (final c in allUsual) {
        n++;
        out.add(
          TimeEntry(
            id: 'demo-h$n',
            tenantId: tenantId,
            uid: uid,
            workDate: ymd,
            projectId: c.projectId,
            categoryId: c.categoryId,
            projectName: c.projectName,
            categoryName: c.categoryName,
            description: c.description,
            durationMinutes: c.durationMinutes,
            editableUntil: DateTime.utc(2099, 1, 1),
            createdAt: DateTime.utc(2026, 8, 1),
            updatedAt: DateTime.utc(2026, 8, 1),
          ),
        );
      }
    }
    return out;
  }

  static List<Project> get projects => [
    Project(id: 'p1', name: 'Core', active: true),
    Project(id: 'p2', name: 'Platform', active: true),
    Project(id: 'p3', name: 'Ops', active: true),
  ];

  static List<TaskCategory> get categories => [
    TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
    TaskCategory(id: 'c2', projectId: 'p1', name: 'Meet', active: true),
    TaskCategory(id: 'c3', projectId: 'p1', name: 'Docs', active: true),
    TaskCategory(id: 'c1', projectId: 'p2', name: 'Build', active: true),
    TaskCategory(id: 'c2', projectId: 'p2', name: 'Review', active: true),
    TaskCategory(id: 'c1', projectId: 'p3', name: 'Support', active: true),
  ];
}
