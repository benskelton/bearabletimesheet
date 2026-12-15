import 'package:bearabletimesheet/domain/combo_palette.dart';

import 'support/demo_seed.dart';

import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('demo seed math is exact complete after Adds then deal', () {
    expect(DemoSeed.mathExact, isTrue);
    expect(DemoSeed.openAddsMinutes, 150);
    expect(DemoSeed.dealMinutes, 330);
    expect(
      DemoSeed.openAddsMinutes + DemoSeed.dealMinutes,
      DemoSeed.expectedMinutes,
    );
  });

  test('demo seed history unlocks Usual day for the film weekday', () {
    final film = DateTime.utc(2026, 9, 18); // Friday
    final history = DemoSeed.historyForWeekday(filmDay: film);
    final proposed = proposeUsualDay(
      history: [
        for (final e in history)
          HistoryEntry(
            workDate: e.workDate,
            projectId: e.projectId,
            categoryId: e.categoryId,
            description: e.description,
            durationMinutes: e.durationMinutes,
          ),
      ],
      weekday: film.weekday,
      asOf: DateTime.utc(2026, 9, 19, 12),
    );
    expect(proposed, isNotNull);
    expect(proposed!.length, DemoSeed.allUsual.length);

    final afterAdds = skipCombosAlreadyOnDay(
      proposed: proposed,
      onDay: [
        for (final c in [DemoSeed.addA, DemoSeed.addB]) _entry(c),
      ],
    );
    expect(afterAdds.length, DemoSeed.deal.length);
    final dealSum = afterAdds.fold<int>(0, (s, e) => s + e.durationMinutes);
    expect(dealSum, DemoSeed.dealMinutes);
    expect(DemoSeed.openAddsMinutes + dealSum, DemoSeed.expectedMinutes);
  });

  test('demo personalization warms every usual pair', () {
    final personal = DemoSeed.personalization();
    for (final c in DemoSeed.allUsual) {
      final key = '${c.projectId}:${c.categoryId}';
      expect(personal.recentByPair[key], contains(c.description));
      expect(personal.lastDurationByPair[key], c.durationMinutes);
    }
  });
}

TimeEntry _entry(DemoSeedCombo c) => TimeEntry(
  id: 'day-${c.description}',
  tenantId: 't1',
  uid: 'u1',
  workDate: '2026-09-18',
  projectId: c.projectId,
  categoryId: c.categoryId,
  projectName: c.projectName,
  categoryName: c.categoryName,
  description: c.description,
  durationMinutes: c.durationMinutes,
  editableUntil: DateTime.utc(2099, 1, 1),
  createdAt: DateTime.utc(2026, 8, 1),
  updatedAt: DateTime.utc(2026, 8, 1),
);
