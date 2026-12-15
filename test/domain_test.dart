import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/day_ledger.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  tzdata.initializeTimeZones();

  group('duration parsing', () {
    test('1:30 and 1.5 both store 90 minutes', () {
      expect(parseDurationInput('1:30'), 90);
      expect(parseDurationInput('1.5'), 90);
    });

    test('90, 90m, and 6h parse then snap to 15', () {
      expect(parseDurationInput('90'), 90);
      expect(parseDurationInput('90m'), 90);
      expect(parseDurationInput('6h'), 360);
    });

    test('1 to 9 are hours so 8 matches 8.0', () {
      expect(parseDurationInput('8'), 480);
      expect(parseDurationInput('8.0'), 480);
      expect(parseDurationInput('8:00'), 480);
      expect(parseDurationInput('1'), 60);
      expect(parseDurationInput('9'), 540);
      expect(parseDurationInput('10'), 15);
      expect(parseDurationInput('1,5'), 90);
      expect(parseDurationInput('8,0'), 480);
      expect(parseDurationInput('1,5h'), 90);
    });

    test('snaps to 15 and clamps', () {
      expect(snapToQuarterHour(8), 15);
      expect(snapToQuarterHour(22), 15);
      expect(snapToQuarterHour(23), 30);
      expect(snapToQuarterHour(2000), 1440);
    });

    test('empty and garbage input is ignored', () {
      expect(parseDurationInput(''), isNull);
      expect(parseDurationInput('   '), isNull);
      expect(parseDurationInput('nope'), isNull);
      expect(parseDurationInput('1:99'), isNull);
      expect(parseDurationInput('12.x'), isNull);
      expect(parseDurationInput('25h'), isNull);
      expect(parseDurationInput('24:15'), isNull);
      expect(parseDurationInput('24:00'), 1440);
      expect(parseDurationInput('24h'), 1440);
      expect(parseDurationInput('0'), isNull);
      expect(parseDurationInput('0:00'), isNull);
      expect(parseDurationInput('0h'), isNull);
      expect(parseDurationInput('0m'), isNull);
      expect(parseDurationInput('-1'), isNull);
      // Incomplete decimals must not become whole hours (`15.` ≠ 15h).
      expect(parseDurationInput('15.'), isNull);
      expect(parseDurationInput('15,'), isNull);
      expect(parseDurationInput('1.'), isNull);
      expect(parseDurationInput('1,'), isNull);
      // Mid-type colon / h+m must not resolve until the minutes are complete —
      // including on blur/save, so `8:3` never becomes eight hours.
      expect(parseDurationInput('8:3'), isNull);
      expect(parseDurationInput('8:0'), isNull);
      expect(parseDurationInput('8:30'), 510);
      expect(parseDurationInput('1:3'), isNull);
      expect(parseDurationInput('1:30'), 90);
      expect(parseDurationInput('2h1'), isNull);
      expect(parseDurationInput('2h1m'), 120);
      expect(parseDurationInput('2h15'), 135);
      // CJK IME fullwidth digits and punctuation map to ASCII.
      expect(parseDurationInput('８'), 480);
      expect(parseDurationInput('８：３０'), 510);
      expect(parseDurationInput('１．５'), 90);
      expect(parseDurationInput('１，５'), 90);
      expect(parseDurationInput('９０ｍ'), 90);
      expect(parseDurationInput('２ｈ１５'), 135);
      // Unicode spaces (incl. ideographic) strip like ASCII spaces.
      expect(parseDurationInput('1 : 30'), 90);
      expect(parseDurationInput('８　：　３０'), 510);
      expect(parseDurationInput('2h 15'), 135);
      expect(parseDurationInput('２ｈ　１５'), 135);
      // Spaced clock time (not collapsed minutes): `8 30` is 8:30, not 830m.
      expect(parseDurationInput('8 30'), 510);
      expect(parseDurationInput('８　３０'), 510);
      expect(parseDurationInput('8 3'), isNull);
      expect(parseDurationInput('8 03'), 480);
      // Dash / Unicode colon clocks (paste from docs) match `8:30`.
      expect(parseDurationInput('8-30'), 510);
      expect(parseDurationInput('8 - 30'), 510);
      expect(parseDurationInput('8–30'), 510);
      expect(parseDurationInput('8‐30'), 510);
      expect(parseDurationInput('8∶30'), 510);
      expect(parseDurationInput('８－３０'), 510);
      expect(parseDurationInput('8-3'), isNull);
      // Compact digits without a separator stay minutes.
      expect(parseDurationInput('830'), 825);
    });

    test('hours-and-minutes and formatting branches', () {
      expect(parseDurationInput('2h15m'), 135);
      expect(parseDurationInput('2h15'), 135);
      expect(parseDurationInput('1.5m'), 15);
      expect(parseDurationInput('90min'), 90);
      expect(parseDurationInput('90mins'), 90);
      expect(parseDurationInput('90minutes'), 90);
      expect(parseDurationInput('1hr'), 60);
      expect(parseDurationInput('2hrs'), 120);
      expect(parseDurationInput('1.5hours'), 90);
      expect(parseDurationInput('½'), 30);
      expect(parseDurationInput('1½'), 90);
      expect(parseDurationInput('1¼'), 75);
      expect(parseDurationInput('¾'), 45);
      expect(parseDurationInput('2¾'), 165);
      // Typed halves/quarters match the vulgar forms (`1/2` ≡ `½`).
      expect(parseDurationInput('1/2'), 30);
      expect(parseDurationInput('1/4'), 15);
      expect(parseDurationInput('3/4'), 45);
      expect(parseDurationInput('1 1/2'), 90);
      expect(parseDurationInput('2 3/4'), 165);
      expect(parseDurationInput('1/2h'), 30);
      expect(parseDurationInput('1 1/2 hours'), 90);
      expect(parseDurationInput('１／２'), 30);
      expect(parseDurationInput('１　１／２'), 90);
      // Other denominators stay unresolved (not a stealth 0.27h from `8/30`).
      expect(parseDurationInput('8/30'), isNull);
      expect(parseDurationInput('1 1/3'), isNull);
      expect(formatDurationMinutes(15), '15m');
      expect(formatDurationMinutes(60), '1h');
      expect(formatDurationMinutes(90), '1:30');
      expect(formatHoursMinutes(0), '0:00');
      expect(formatHoursMinutes(375), '6:15');
      expect(formatHoursMinutes(480), '8:00');
      expect(formatHoursSoFar(0), '0h');
      expect(formatHoursSoFar(30), '30m');
      expect(formatHoursSoFar(240), '4h');
      expect(formatHoursSoFar(330), '5h30m');
    });
  });

  group('expected hours display', () {
    test('keeps quarter-hours instead of truncating to whole hours', () {
      expect(formatExpectedHours(0), '0');
      expect(formatExpectedHours(480), '8');
      expect(formatExpectedHours(450), '7.5');
      expect(formatExpectedHours(30), '0.5');
      expect(formatExpectedHours(435), '7.25');
      expect(formatExpectedHours(465), '7.75');
    });

    test('parses comma, fullwidth, and refuses incomplete decimals', () {
      expect(parseExpectedHoursInput(''), 0);
      expect(parseExpectedHoursInput('  '), 0);
      expect(parseExpectedHoursInput('8'), 480);
      expect(parseExpectedHoursInput('7.5'), 450);
      expect(parseExpectedHoursInput('7,5'), 450);
      expect(parseExpectedHoursInput('７．５'), 450);
      expect(parseExpectedHoursInput('７，５'), 450);
      expect(parseExpectedHoursInput('7½'), 450);
      expect(parseExpectedHoursInput('½'), 30);
      expect(parseExpectedHoursInput('1/2'), 30);
      expect(parseExpectedHoursInput('1 1/2'), 90);
      expect(parseExpectedHoursInput('7.'), isNull);
      expect(parseExpectedHoursInput('7,'), isNull);
      expect(parseExpectedHoursInput('nope'), isNull);
      expect(parseExpectedHoursInput('-1'), isNull);
      expect(parseExpectedHoursInput('25'), 1440);
    });
  });

  group('lock instant', () {
    test('a day stays open seven days on and locks at local midnight on the eighth', () {
      final monday = DateTime.utc(2026, 8, 24);
      final until = editableUntilUtc(
        workDate: monday,
        ianaTimeZone: 'America/Los_Angeles',
      );
      final pacific = tz.getLocation('America/Los_Angeles');
      // 24 Aug + 8 days. Still open on 31 Aug (seven days on). Locked on 1 Sep.
      final lockMidnight = tz.TZDateTime(pacific, 2026, 9, 1).toUtc();
      final seventhAfternoon = tz.TZDateTime(pacific, 2026, 8, 31, 15).toUtc();
      expect(until, lockMidnight);
      expect(
        isLockedForWorker(editableUntil: until, nowUtc: seventhAfternoon),
        isFalse,
      );
      expect(
        isLockedForWorker(editableUntil: until, nowUtc: lockMidnight),
        isTrue,
      );
      expect(
        isLockedForWorker(
          editableUntil: until,
          nowUtc: lockMidnight.subtract(const Duration(seconds: 1)),
        ),
        isFalse,
      );
    });

    test('admin unlock window makes a locked day editable again', () {
      final until = DateTime.utc(2026, 8, 25, 19);
      final now = until.add(const Duration(seconds: 1));
      expect(isLockedForWorker(editableUntil: until, nowUtc: now), isTrue);
      expect(
        isLockedForWorker(
          editableUntil: until,
          nowUtc: now,
          unlockedUntilUtc: now.add(unlockWindow),
        ),
        isFalse,
      );
      expect(
        isLockedForWorker(
          editableUntil: until,
          nowUtc: now.add(unlockWindow),
          unlockedUntilUtc: now.add(unlockWindow),
        ),
        isTrue,
      );
      expect(
        isLockedForWorker(
          editableUntil: until,
          nowUtc: now,
          unlockedUntilUtc: now.subtract(const Duration(seconds: 1)),
        ),
        isTrue,
      );
    });

    test(
      'future work dates stay open for lock math and closed for logging',
      () {
        final now = DateTime.utc(2026, 8, 30, 20);
        final until = editableUntilUtc(
          workDate: DateTime.utc(2026, 9, 5),
          ianaTimeZone: 'America/Los_Angeles',
        );
        expect(isLockedForWorker(editableUntil: until, nowUtc: now), isFalse);
        expect(
          isFutureWorkDate(
            workDate: DateTime.utc(2026, 9, 5),
            ianaTimeZone: 'UTC',
            nowUtc: now,
          ),
          isTrue,
        );
        expect(
          isFutureWorkDate(
            workDate: DateTime.utc(2026, 8, 30),
            ianaTimeZone: 'UTC',
            nowUtc: now,
          ),
          isFalse,
        );
      },
    );

    test('UTC from the browser maps to Etc/UTC for lock math', () {
      final monday = DateTime.utc(2026, 8, 24);
      final until = editableUntilUtc(workDate: monday, ianaTimeZone: 'UTC');
      expect(until, DateTime.utc(2026, 9, 1));
    });

    test('knownTimeZone accepts IANA names and UTC', () {
      expect(knownTimeZone('UTC'), isTrue);
      expect(knownTimeZone('America/New_York'), isTrue);
      expect(knownTimeZone('PHT'), isFalse);
      expect(knownTimeZone(''), isFalse);
    });

    test('time zones are ordered by offset and labelled with GMT', () {
      expect(canonicalTimeZoneId('UTC'), 'Etc/UTC');
      expect(storedTimeZoneId('Etc/UTC'), 'UTC');
      expect(formatGmtOffset(const Duration(hours: 8)), 'GMT+8');
      expect(formatGmtOffset(const Duration(hours: -5)), 'GMT-5');
      expect(
        formatGmtOffset(const Duration(hours: 5, minutes: 30)),
        'GMT+5:30',
      );
      expect(formatGmtOffset(Duration.zero), 'GMT+0');

      final zones = timeZonesByOffset(nowUtc: DateTime.utc(2026, 1, 15));
      expect(zones.length, lessThan(80));
      expect(zones.length, greaterThan(40));
      for (var i = 1; i < zones.length; i++) {
        expect(zones[i - 1].offset <= zones[i].offset, isTrue);
      }
      final manila = zones.firstWhere((z) => z.id == 'Asia/Manila');
      expect(manila.label, 'Asia/Manila GMT+8');
      expect(manila.covers('Asia/Singapore'), isTrue);
      expect(zones.any((z) => z.id.startsWith('Etc/GMT')), isFalse);
      final utc = zones.firstWhere((z) => z.id == 'Etc/UTC');
      expect(utc.label, 'UTC GMT+0');
      expect(zones.indexOf(utc), lessThan(zones.indexOf(manila)));
    });
  });

  group('usual day', () {
    test('disabled when a new user has no weekday history', () {
      expect(
        proposeUsualDay(
          history: const [],
          weekday: DateTime.monday,
          asOf: DateTime.utc(2026, 8, 31),
        ),
        isNull,
      );
    });

    test('skips malformed work dates instead of throwing', () {
      final proposed = proposeUsualDay(
        history: [
          HistoryEntry(
            workDate: 'nope',
            projectId: 'p1',
            categoryId: 'c1',
            description: 'Standup and tickets',
            durationMinutes: 480,
          ),
          HistoryEntry(
            workDate: '2026-08-17',
            projectId: 'p1',
            categoryId: 'c1',
            description: 'Standup and tickets',
            durationMinutes: 480,
          ),
          HistoryEntry(
            workDate: '2026-08-24',
            projectId: 'p1',
            categoryId: 'c1',
            description: 'Standup and tickets',
            durationMinutes: 480,
          ),
        ],
        weekday: DateTime.monday,
        asOf: DateTime.utc(2026, 8, 31),
      );
      expect(proposed, isNotNull);
      expect(proposed, hasLength(1));
    });

    test('counts every weekday when none is named', () {
      final asOf = DateTime.utc(2026, 8, 31);
      final history = [
        HistoryEntry(
          workDate: '2026-08-24',
          projectId: 'p1',
          categoryId: 'c1',
          description: 'Standup and tickets',
          durationMinutes: 480,
        ),
        HistoryEntry(
          workDate: '2026-08-25',
          projectId: 'p1',
          categoryId: 'c1',
          description: 'Standup and tickets',
          durationMinutes: 480,
        ),
      ];
      final proposed = proposeUsualDay(history: history, asOf: asOf);
      expect(proposed, isNotNull);
      expect(proposed, hasLength(1));
      expect(proposed!.first.durationMinutes, 480);
      expect(
        proposeUsualDay(history: history, weekday: DateTime.monday, asOf: asOf),
        isNull,
      );
    });

    test('proposes frequent Monday rows after two matching weeks', () {
      final row = HistoryEntry(
        workDate: '2026-08-17',
        projectId: 'p1',
        categoryId: 'c1',
        description: 'Standup and tickets',
        durationMinutes: 480,
      );
      final row2 = HistoryEntry(
        workDate: '2026-08-24',
        projectId: 'p1',
        categoryId: 'c1',
        description: 'Standup and tickets',
        durationMinutes: 480,
      );
      final proposed = proposeUsualDay(
        history: [row, row2],
        weekday: DateTime.monday,
        asOf: DateTime.utc(2026, 8, 31),
      );
      expect(proposed, isNotNull);
      expect(proposed, hasLength(1));
      expect(proposed!.first.projectId, 'p1');
      expect(proposed.first.durationMinutes, 480);
    });

    test('ignores other weekdays, stale days, and weak pairs', () {
      final asOf = DateTime.utc(2026, 8, 31);
      expect(
        proposeUsualDay(
          history: [
            HistoryEntry(
              workDate: '2026-07-20',
              projectId: 'old',
              categoryId: 'c',
              description: 'too old',
              durationMinutes: 60,
            ),
            HistoryEntry(
              workDate: '2026-08-18',
              projectId: 'p',
              categoryId: 'c',
              description: 'Tuesday',
              durationMinutes: 60,
            ),
          ],
          weekday: DateTime.monday,
          asOf: asOf,
        ),
        isNull,
      );
      final mixed = proposeUsualDay(
        history: [
          HistoryEntry(
            workDate: '2026-08-03',
            projectId: 'p1',
            categoryId: 'c1',
            description: 'A',
            durationMinutes: 60,
          ),
          HistoryEntry(
            workDate: '2026-08-10',
            projectId: 'p2',
            categoryId: 'c2',
            description: 'B',
            durationMinutes: 60,
          ),
          HistoryEntry(
            workDate: '2026-08-17',
            projectId: 'p3',
            categoryId: 'c3',
            description: 'C',
            durationMinutes: 60,
          ),
        ],
        weekday: DateTime.monday,
        asOf: asOf,
      );
      expect(mixed, isNull);
    });
  });

  group('ranking', () {
    test('typeahead keeps most-used first and Enter would take that match', () {
      final ranked = rankPickerItems([
        RankedItem(id: 'b', name: 'Bake Extra', usageCount: 1),
        RankedItem(id: 'a', name: 'Bake Core', usageCount: 9),
      ]);
      expect(filterTypeahead(ranked, 'Bake').first.id, 'a');
      expect(filterTypeahead(ranked, 'Ｂａｋｅ').first.id, 'a');
      expect(filterTypeahead(ranked, '').first.id, 'a');
      expect(typeaheadCommit(ranked, 'Bake Extra')?.id, 'b');
      expect(typeaheadCommit(ranked, 'Bake')?.id, 'a');
      expect(typeaheadCommit(ranked, 'Ｂａｋｅ')?.id, 'a');
      expect(
        RankedItem(id: 'a', name: 'Bake Core', usageCount: 1),
        RankedItem(
          id: 'a',
          name: 'Bake Core',
          usageCount: 9,
          lastUsed: DateTime.utc(2026, 1, 1),
        ),
      );
    });

    test('recency then alphabetical when usage is tied', () {
      final newer = DateTime.utc(2026, 8, 30);
      final older = DateTime.utc(2026, 8, 1);
      final ranked = rankPickerItems([
        RankedItem(id: 'b', name: 'Beta', usageCount: 2, lastUsed: older),
        RankedItem(id: 'a', name: 'Alpha', usageCount: 2, lastUsed: newer),
        RankedItem(id: 'c', name: 'Gamma', usageCount: 2),
      ]);
      expect(ranked.map((e) => e.id).toList(), ['a', 'b', 'c']);
      expect(filterTypeahead(ranked, 'zzz'), isEmpty);
      expect(typeaheadCommit(ranked, ''), isNull);
      expect(typeaheadCommit(ranked, 'zzz'), isNull);
      expect(typeaheadCommit(ranked, 'Beta')?.id, 'b');
      expect(typeaheadCommit(ranked, 'a')?.id, 'a');
      final substring = rankPickerItems([
        RankedItem(id: 'cal', name: 'Calendar', usageCount: 9),
        RankedItem(id: 'al', name: 'Alpha', usageCount: 1),
      ]);
      expect(typeaheadCommit(substring, 'al')?.id, 'al');
      expect(filterTypeahead(substring, 'al').map((e) => e.id).toList(), [
        'al',
        'cal',
      ]);
      final nested = rankPickerItems([
        RankedItem(id: 'sys', name: 'Design System', usageCount: 9),
        RankedItem(id: 'des', name: 'Design', usageCount: 1),
      ]);
      expect(filterTypeahead(nested, 'Design').map((e) => e.id).toList(), [
        'des',
        'sys',
      ]);
      expect(typeaheadCommit(nested, 'Design')?.id, 'des');
      final sameTime = DateTime.utc(2026, 8, 30);
      final alpha = rankPickerItems([
        RankedItem(id: 'z', name: 'Zulu', usageCount: 1, lastUsed: sameTime),
        RankedItem(id: 'a', name: 'Alpha', usageCount: 1, lastUsed: sameTime),
      ]);
      expect(alpha.map((e) => e.id).toList(), ['a', 'z']);
      final fullwidthAlpha = rankPickerItems([
        RankedItem(id: 'z', name: 'Ｚulu', usageCount: 1, lastUsed: sameTime),
        RankedItem(id: 'a', name: 'Alpha', usageCount: 1, lastUsed: sameTime),
      ]);
      expect(fullwidthAlpha.map((e) => e.id).toList(), ['a', 'z']);
    });

    test('last-used category is preselected when still valid', () {
      final cats = [
        RankedItem(id: 'c-meet', name: 'Meet', usageCount: 1),
        RankedItem(id: 'c-build', name: 'Build', usageCount: 9),
      ];
      expect(
        resolveCategorySelection(
          categories: cats,
          selectedId: null,
          lastCategoryId: 'c-build',
          currentName: '',
        )?.id,
        'c-build',
      );
      expect(
        resolveCategorySelection(
          categories: cats,
          selectedId: 'gone',
          lastCategoryId: 'c-meet',
          currentName: 'Build',
        )?.id,
        'c-build',
      );
      expect(
        resolveCategorySelection(
          categories: cats,
          selectedId: 'gone',
          lastCategoryId: 'missing',
          currentName: 'build',
        )?.id,
        'c-build',
      );
      expect(
        resolveCategorySelection(
          categories: cats,
          selectedId: 'gone',
          lastCategoryId: 'missing',
          currentName: '',
        ),
        isNull,
      );
      expect(
        resolveCategorySelection(
          categories: [RankedItem(id: 'c-build', name: 'Build', usageCount: 1)],
          selectedId: null,
          lastCategoryId: 'missing',
          currentName: '',
        )?.id,
        'c-build',
      );
    });

    test('duration follows the pair, then the last duration at all', () {
      expect(
        durationMinutesForPair(
          lastDurationByPair: const {'p1:c1': 15, 'p1:c2': 90},
          lastDurationMinutes: 60,
          projectId: 'p1',
          categoryId: 'c1',
        ),
        15,
      );
      expect(
        durationMinutesForPair(
          lastDurationByPair: const {'p1:c1': 15},
          lastDurationMinutes: 60,
          projectId: 'p1',
          categoryId: 'c2',
        ),
        60,
      );
      expect(
        durationMinutesForPair(
          lastDurationByPair: const {},
          lastDurationMinutes: null,
          projectId: 'p1',
          categoryId: 'c1',
        ),
        isNull,
      );
    });

    test('description chips stay on the pair, recent first then frequent', () {
      expect(
        descriptionChipsForPair(
          recentByPair: const {
            'p1:c1': ['Standup', 'Retro'],
            'p2:c9': ['Other project'],
          },
          frequentByPair: const {
            'p1:c1': ['Standup', 'Tickets', 'Planning'],
          },
          projectId: 'p1',
          categoryId: 'c1',
        ),
        ['Standup', 'Retro', 'Tickets', 'Planning'],
      );
      expect(
        descriptionChipsForPair(
          recentByPair: const {
            'p1:c1': ['Standup'],
          },
          frequentByPair: const {
            'p1:c1': ['Tickets'],
          },
          projectId: null,
          categoryId: 'c1',
        ),
        isEmpty,
      );
      expect(
        descriptionChipsForPair(
          recentByPair: const {
            'p1:c1': ['Standup'],
          },
          frequentByPair: const {
            'p1:c1': ['Tickets'],
          },
          projectId: 'p1',
          categoryId: null,
          globalRecent: const ['Standup'],
        ),
        isEmpty,
      );
      expect(
        descriptionChipsForPair(
          recentByPair: const {
            'p1:c1': ['Standup', 'Retro'],
          },
          frequentByPair: const {},
          projectId: 'p2',
          categoryId: 'c9',
          globalRecent: const ['Standup', 'Tickets', 'Planning'],
        ),
        ['Standup', 'Tickets', 'Planning'],
      );
      expect(
        descriptionChipsForPair(
          recentByPair: const {
            'p1:c1': ['Standup'],
          },
          frequentByPair: const {},
          projectId: 'p1',
          categoryId: 'c1',
          globalRecent: const ['Global only'],
        ),
        ['Standup'],
      );
      expect(
        mergeDescriptionChips(
          recent: [for (var i = 0; i < 8; i++) 'r$i'],
          frequent: [for (var i = 0; i < 15; i++) 'f$i'],
        ),
        [
          'r0',
          'r1',
          'r2',
          'r3',
          'r4',
          'f0',
          'f1',
          'f2',
          'f3',
          'f4',
          'f5',
          'f6',
          'f7',
          'f8',
          'f9',
        ],
      );
      expect(
        mergeDescriptionChips(
          recent: ['Standup', 'Standup', '  ', 'Retro', 'Standup', 'Planning'],
          frequent: const [],
        ),
        ['Standup', 'Retro', 'Planning'],
      );
      expect(
        mergeDescriptionChips(
          recent: ['Standup', 'Ｓｔａｎｄｕｐ', 'Tickets'],
          frequent: const ['standup'],
        ),
        ['Standup', 'Tickets'],
      );
    });
  });

  group('dates', () {
    test('csv export filename keeps _to_ between bounds', () {
      expect(
        csvExportFilename('2026-09-24', '2026-09-30'),
        'timesheet_2026-09-24_to_2026-09-30.csv',
      );
      // Regression: never concatenate dates (timesheet_2026-09-242026-09-30.csv).
      expect(
        csvExportFilename('2026-09-24', '2026-09-30').contains('_to_'),
        isTrue,
      );
      expect(
        csvExportFilename('2026-09-24', '2026-09-30'),
        isNot(contains('242026')),
      );
    });

    test('week helpers and history dates', () {
      expect(pad2(3), '03');
      expect(formatYmd(DateTime(2026, 8, 30)), '2026-08-30');
      expect(parseYmd('2026-08-30'), DateTime(2026, 8, 30));
      final days = weekDates(DateTime(2026, 8, 30));
      expect(days, hasLength(7));
      expect(days.first, DateTime(2026, 8, 24));
      expect(days.last, DateTime(2026, 8, 30));
      expect(
        historyDates(['2026-08-30', '2026-08-24', '2026-08-24'], '2026-08-30'),
        ['2026-08-24'],
      );
    });

    test('report presets stay within the current day', () {
      final wednesday = DateTime(2026, 9, 9);
      expect(reportPresetRange(ReportPreset.thisWeek, wednesday), (
        start: DateTime(2026, 9, 7),
        end: DateTime(2026, 9, 9),
      ));
      expect(reportPresetRange(ReportPreset.lastWeek, wednesday), (
        start: DateTime(2026, 8, 31),
        end: DateTime(2026, 9, 6),
      ));
      expect(reportPresetRange(ReportPreset.last7Days, wednesday), (
        start: DateTime(2026, 9, 3),
        end: DateTime(2026, 9, 9),
      ));
      expect(reportPresetRange(ReportPreset.thisMonth, wednesday), (
        start: DateTime(2026, 9, 1),
        end: DateTime(2026, 9, 9),
      ));
    });
  });

  group('copy', () {
    test('humour stays off primary actions', () {
      expect(Copy.save, 'Save');
      expect(Copy.invite, 'Invite');
      expect(Copy.unlock, 'Unlock');
      expect(Copy.continueAction, 'Continue');
      expect(Copy.createWorkspace, 'Create Workspace');
      expect(Copy.delete, 'Delete');
      expect(Copy.undelete, 'Undelete');
      expect(Copy.logged, 'Noted.');
      expect(Copy.emptyDay, contains('uncommitted'));
      expect(Copy.emptyDay, contains('fill from usual'));
      expect(Copy.alreadyHasRows(2), contains('Replace'));
      expect(Copy.alreadyHasRows(2), contains('Add'));
      expect(Copy.alreadyHasRows(1), contains('Add'));
      expect(Copy.copyUsualDay, 'Copy Usual Day');
      expect(Copy.copyLastDayLabel, 'Copy Last Day');
      expect(Copy.copyUsualDayShort, 'Usual');
      expect(Copy.copyLastDayShort, 'Last');
      expect(Copy.copyUsualWeekday(DateTime.monday), 'Copy Usual Monday');
      expect(Copy.copyUsualWeekdayShort(DateTime.monday), 'Usual Mon');
      expect(Copy.usualWeekdayTitle(DateTime.friday), 'Usual Friday');
      expect(
        Copy.usualWeekdayEmpty(DateTime.monday),
        'It learns from your Mondays.',
      );
      expect(Copy.recentDescriptions, 'Recent descriptions');
      expect(Copy.recentDescriptionsShort, 'Recent.');
      expect(Copy.paletteShort, 'Often logged.');
      expect(Copy.addingShort, 'New.');
      expect(Copy.amendingShort, 'Editing.');
      expect(Copy.locked, contains('Eight days'));
      expect(Copy.futureDay, contains('occurred'));
      expect(Copy.bearAlt, contains('Bear'));
      expect(Copy.weekIdle, contains('asked'));
      expect(Copy.weekdayShort('mon'), 'Mon');
      expect(Copy.weekdayShort('sun'), 'Sun');
      expect(Copy.weekdayShort('other'), 'other');
      expect(Copy.weekdayLetter('mon'), 'M');
      expect(Copy.weekdayLetter('tue'), 'T');
      expect(Copy.weekdayLetter('thu'), 'T');
      expect(Copy.weekdayLetter('sun'), 'S');
      expect(Copy.weekdayLetter('other'), 'other');
    });
  });

  test('useFirebaseEmulators is a resolved bool', () {
    expect(useFirebaseEmulators, isA<bool>());
  });

  group('day ledger sort and group', () {
    TimeEntry row({
      required String id,
      required String project,
      required String category,
      required String description,
      int minutes = 60,
      String projectId = 'p1',
    }) {
      final t = DateTime.utc(2026, 9, 19);
      return TimeEntry(
        id: id,
        tenantId: 't1',
        uid: 'u1',
        workDate: '2026-09-19',
        projectId: projectId,
        categoryId: 'c-$category',
        projectName: project,
        categoryName: category,
        description: description,
        durationMinutes: minutes,
        editableUntil: DateTime.utc(2099, 1, 1),
        createdAt: t,
        updatedAt: t,
      );
    }

    test('sorts by project then category then description', () {
      final sorted = sortDayEntries([
        row(id: '2', project: 'Zebra', category: 'A', description: 'b'),
        row(id: '1', project: 'Alpha', category: 'B', description: 'a'),
        row(id: '3', project: 'Alpha', category: 'A', description: 'z'),
        row(id: '4', project: 'Alpha', category: 'A', description: 'a'),
      ]);
      expect(sorted.map((e) => e.id), ['4', '3', '1', '2']);
    });

    test('groups consecutive projects after sort', () {
      final groups = groupDayEntriesByProject(
        sortDayEntries([
          row(
            id: '1',
            project: 'Beta',
            category: 'X',
            description: 'a',
            projectId: 'pb',
          ),
          row(
            id: '2',
            project: 'Alpha',
            category: 'Y',
            description: 'b',
            projectId: 'pa',
          ),
          row(
            id: '3',
            project: 'Alpha',
            category: 'Z',
            description: 'c',
            projectId: 'pa',
          ),
        ]),
      );
      expect(groups.map((g) => g.projectName), ['Alpha', 'Beta']);
      expect(groups.first.entries.map((e) => e.id), ['2', '3']);
      expect(groups.first.totalMinutes, 120);
    });
  });

  group('duration combo default', () {
    test('prefers last combo duration over pair', () {
      expect(
        durationMinutesForCombo(
          history: [
            HistoryEntry(
              workDate: '2026-09-10',
              projectId: 'p1',
              categoryId: 'c1',
              description: 'Tickets',
              durationMinutes: 45,
            ),
            HistoryEntry(
              workDate: '2026-09-18',
              projectId: 'p1',
              categoryId: 'c1',
              description: 'Tickets',
              durationMinutes: 90,
            ),
          ],
          lastDurationByPair: const {'p1:c1': 15},
          lastDurationMinutes: 60,
          projectId: 'p1',
          categoryId: 'c1',
          description: 'Tickets',
        ),
        90,
      );
      expect(
        durationMinutesForCombo(
          history: const [],
          lastDurationByPair: const {'p1:c1': 15},
          lastDurationMinutes: 60,
          projectId: 'p1',
          categoryId: 'c1',
          description: 'Tickets',
        ),
        15,
      );
    });

    test('readout uses spaced hours and minutes', () {
      expect(formatDurationReadout(15), '15m');
      expect(formatDurationReadout(60), '1h');
      expect(formatDurationReadout(75), '1h 15m');
    });
  });
}
