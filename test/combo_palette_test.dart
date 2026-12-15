import 'package:bearabletimesheet/domain/combo_palette.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';
import 'package:flutter_test/flutter_test.dart';

TimeEntry entry({
  String id = 'e1',
  String projectId = 'p1',
  String categoryId = 'c1',
  String description = 'Build',
  int minutes = 60,
}) {
  final t = DateTime.utc(2026, 9, 19);
  return TimeEntry(
    id: id,
    tenantId: 't1',
    uid: 'u1',
    workDate: '2026-09-19',
    projectId: projectId,
    categoryId: categoryId,
    projectName: 'Core',
    categoryName: 'Build',
    description: description,
    durationMinutes: minutes,
    editableUntil: DateTime.utc(2099, 1, 1),
    createdAt: t,
    updatedAt: t,
  );
}

void main() {
  test('skipCombosAlreadyOnDay drops exact matches only', () {
    final proposed = [
      ProposedEntry(
        projectId: 'p1',
        categoryId: 'c1',
        description: 'Build',
        durationMinutes: 60,
      ),
      ProposedEntry(
        projectId: 'p1',
        categoryId: 'c1',
        description: 'Meet',
        durationMinutes: 30,
      ),
    ];
    final kept = skipCombosAlreadyOnDay(proposed: proposed, onDay: [entry()]);
    expect(kept.map((e) => e.description), ['Meet']);
  });

  test('emojiForCategory is stable for a project+category', () {
    final a = emojiForCategory(projectId: 'p1', categoryId: 'c1');
    final b = emojiForCategory(projectId: 'p1', categoryId: 'c1');
    final c = emojiForCategory(projectId: 'p1', categoryId: 'c2');
    expect(a, b);
    expect(a, isNot(c));
  });

  test('rankPaletteCombos skips combos whose project or category vanished', () {
    final personal = Personalization(
      projectCounts: const {'gone': 3, 'p1': 2},
      categoryCounts: const {'gone:c1': 3, 'p1:c1': 2},
      lastDurationByPair: const {'gone:c1': 45, 'p1:c1': 60},
      lastUsedAt: const {},
      recentByPair: const {
        'gone:c1': ['Orphan work'],
        'p1:c1': ['Still here'],
      },
      frequentByPair: const {},
      globalRecent: const ['Orphan work', 'Still here'],
    );
    final ranked = rankPaletteCombos(
      personal: personal,
      projects: [Project(id: 'p1', name: 'Core', active: true)],
      categoriesByProject: {
        'p1': [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
        ],
      },
    );
    expect(ranked.map((c) => c.description), ['Still here']);
  });

  test('rankPaletteCombos caps and prefers recent pair text', () {
    final personal = Personalization(
      projectCounts: const {'p1': 5},
      categoryCounts: const {'p1:c1': 5},
      lastDurationByPair: const {'p1:c1': 90},
      lastUsedAt: const {},
      recentByPair: const {
        'p1:c1': ['Tickets', 'Review'],
      },
      frequentByPair: const {
        'p1:c1': ['Tickets', 'Standup'],
      },
      globalRecent: const ['Tickets'],
    );
    final ranked = rankPaletteCombos(
      personal: personal,
      projects: [Project(id: 'p1', name: 'Core', active: true)],
      categoriesByProject: {
        'p1': [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
        ],
      },
    );
    expect(ranked.length, lessThanOrEqualTo(kPaletteComboCap));
    expect(ranked.first.description, 'Tickets');
    expect(ranked.first.durationMinutes, 90);
  });
  test('ranked combo prefers configured category emoji over hash', () {
    final ranked = rankPaletteCombos(
      personal: Personalization(
        projectCounts: const {'p1': 2},
        categoryCounts: const {'p1:c1': 2},
        lastDurationByPair: const {'p1:c1': 60},
        lastUsedAt: const {},
        recentByPair: const {
          'p1:c1': ['Marked work'],
        },
        frequentByPair: const {},
        globalRecent: const ['Marked work'],
      ),
      projects: [Project(id: 'p1', name: 'Core', active: true)],
      categoriesByProject: {
        'p1': [
          TaskCategory(
            id: 'c1',
            projectId: 'p1',
            name: 'Build',
            active: true,
            emoji: '🧱',
          ),
        ],
      },
    );
    expect(ranked, isNotEmpty);
    expect(ranked.first.emoji, '🧱');
    expect(
      emojiForCategory(projectId: 'p1', categoryId: 'c1', configured: '🧱'),
      '🧱',
    );
  });

  test('hash fallback uses the full eighty-icon allow list', () {
    final hashed = emojiForCategory(projectId: 'p1', categoryId: 'c1');
    expect(kCategoryEmojiAllowList, contains(hashed));
    expect(kCategoryEmojiAllowList.length, 80);
    expect(kCategoryEmojiHashFallback.length, 40);
    expect(kCategoryEmojiAllowList, contains('🏃'));
    expect(kCategoryEmojiAllowList, contains('👥'));
    expect(kCategoryEmojiAllowList, contains('🙂'));
    // Remap check: modulo is over full length, not the core forty alone.
    expect(
      kCategoryEmojiAllowList.length,
      greaterThan(kCategoryEmojiHashFallback.length),
    );
  });

  test('rankPaletteCombos prefers last combo duration from history', () {
    final personal = Personalization(
      projectCounts: const {'p1': 5},
      categoryCounts: const {'p1:c1': 5},
      lastDurationByPair: const {'p1:c1': 15},
      lastUsedAt: const {},
      recentByPair: const {
        'p1:c1': ['Tickets'],
      },
      frequentByPair: const {},
      globalRecent: const ['Tickets'],
    );
    final ranked = rankPaletteCombos(
      personal: personal,
      projects: [Project(id: 'p1', name: 'Core', active: true)],
      categoriesByProject: {
        'p1': [
          TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
        ],
      },
      history: [
        HistoryEntry(
          workDate: '2026-09-18',
          projectId: 'p1',
          categoryId: 'c1',
          description: 'Tickets',
          durationMinutes: 105,
        ),
      ],
    );
    expect(ranked.first.durationMinutes, 105);
  });

  RankedCombo combo(String description, {int score = 1}) {
    return RankedCombo(
      projectId: 'p1',
      categoryId: 'c1',
      projectName: 'Core',
      categoryName: 'Build',
      description: description,
      durationMinutes: 60,
      score: score,
    );
  }

  test('holdPaletteSnapshot keeps the order captured for that day', () {
    final first = holdPaletteSnapshot(
      held: null,
      dayYmd: '2026-10-05',
      settled: true,
      fresh: [combo('Tickets', score: 5), combo('Review', score: 3)],
    );
    final reshuffled = holdPaletteSnapshot(
      held: first,
      dayYmd: '2026-10-05',
      settled: true,
      fresh: [
        combo('Review', score: 9),
        combo('Standup', score: 8),
        combo('Tickets', score: 1),
      ],
    );
    expect(identical(reshuffled, first), isTrue);
    expect(reshuffled!.combos.map((c) => c.description), ['Tickets', 'Review']);
  });

  test('holdPaletteSnapshot waits for a settled load on a new day', () {
    final monday = PaletteSnapshot(
      dayYmd: '2026-10-05',
      combos: [combo('Tickets')],
    );
    final waiting = holdPaletteSnapshot(
      held: monday,
      dayYmd: '2026-10-06',
      settled: false,
      fresh: [combo('Standup')],
    );
    expect(waiting, isNull);

    final tuesday = holdPaletteSnapshot(
      held: waiting,
      dayYmd: '2026-10-06',
      settled: true,
      fresh: [combo('Standup'), combo('Tickets')],
    );
    expect(tuesday!.dayYmd, '2026-10-06');
    expect(tuesday.combos.map((c) => c.description), ['Standup', 'Tickets']);
  });

  test(
    'holdPaletteSnapshot does not lock an empty frame before data settles',
    () {
      final waiting = holdPaletteSnapshot(
        held: null,
        dayYmd: '2026-10-05',
        settled: false,
        fresh: const [],
      );
      expect(waiting, isNull);
    },
  );
}
