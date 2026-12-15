import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/project_colour.dart';
import 'package:bearabletimesheet/widgets/card_edge.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/required_fields.dart';
import 'package:bearabletimesheet/domain/settle.dart';
import 'package:bearabletimesheet/domain/combo_palette.dart';
import 'package:bearabletimesheet/domain/day_ledger.dart';
import 'package:bearabletimesheet/domain/optimistic_ledger.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/domain/usual_day.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/load_trace.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/calm_dialog.dart';
import 'package:bearabletimesheet/widgets/day_progress.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:bearabletimesheet/widgets/duration_field.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:bearabletimesheet/widgets/ranked_combobox.dart';
import 'package:bearabletimesheet/widgets/success_burst.dart';
import 'package:bearabletimesheet/widgets/week_strip.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:bearabletimesheet/widgets/text_input_revive.dart';
import 'package:material_ui/material_ui.dart';

part 'timesheet/intents.dart';
part 'timesheet/category_field.dart';
part 'timesheet/palette.dart';
part 'timesheet/entries.dart';
part 'timesheet/mutations.dart';
part 'timesheet/compose.dart';
part 'timesheet/layout.dart';

class TimesheetScreen extends ConsumerStatefulWidget {
  const TimesheetScreen({super.key});

  @override
  ConsumerState<TimesheetScreen> createState() => _TimesheetScreenState();
}

class _TimesheetScreenState extends ConsumerState<TimesheetScreen> {
  final _projectFocus = FocusNode();
  final _categoryFocus = FocusNode();
  final _descriptionFocus = FocusNode();
  final _durationFocus = FocusNode();
  final _projectController = TextEditingController();
  final _categoryController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _durationController = TextEditingController(
    text: formatDurationMinutes(60),
  );

  String? _projectId;
  String? _categoryId;
  int _minutes = 60;
  String? _editingId;
  String? _justLoggedId;
  bool _composeOpen = false;

  /// Often-logged chips for the open day. Replaced when that day changes
  /// and the streams have settled, not when a row is saved.
  PaletteSnapshot? _paletteHold;

  /// Snapshot while the edit modal is open so dismiss can restore compose.
  bool? _composeOpenBeforeEdit;

  /// The compose draft before an edit. Cancel and Save both put it back, so
  /// the edited row's picks never land in "A new thing".
  ({
    String? projectId,
    String? categoryId,
    String project,
    String category,
    String description,
    int minutes,
    String? pairKey,
    String? comboKey,
  })?
  _draftBeforeEdit;
  bool _sheetShowing = false;
  bool _sheetDismissAsCancel = true;
  StateSetter? _sheetSetState;

  /// Context of the open editor sheet or modal; its setter is only safe to
  /// call while this is mounted (the route can outlive its widgets briefly).
  BuildContext? _sheetContext;
  bool _primed = false;
  bool _saving = false;

  /// Copy Usual / Copy last day from first tap until its writes settle.
  bool _dealing = false;
  String? _awaitingEntryId;
  String? _awaitingDay;
  String? _durationPairKey;
  String? _durationComboKey;

  /// Last proposeUsualDay inputs; skip the walk when they have not moved.
  List<TimeEntry>? _usualHistory;
  int? _usualWeekday;
  String? _usualAsOfYmd;
  List<ProposedEntry>? _usualCached;
  List<ProposedEntry>? _usualWeekdayCached;

  /// YMD for which stand-down toast already fired (skip reload toast).
  String? _dayCompleteToastedYmd;
  int? _chipHighlight;
  final _sessionDeleted = <String, TimeEntry>{};

  /// Deleted rows whose fold has finished; they leave the day list.
  final _foldedIds = <String>{};

  /// Often logged's own scroll (wide layout): one controller for the view
  /// and its always-on scrollbar.
  final _paletteScroll = ScrollController();
  final _deleteJobs = <String, Future<bool>>{};

  /// Soft-delete grace end times; row leaves the list when the timer fires.
  final _destroyAt = <String, DateTime>{};
  final _destroyTimers = <String, Timer>{};
  Timer? _justLoggedTimer;
  Timer? _reviveTimer;

  /// Finished grace deletes — stay hidden even if live stream is stale.
  final _sessionGone = <String>{};

  /// The rows behind [_sessionGone], kept so Undo still works after the
  /// 10s toast (the only affordance after the fold grace) has expired.
  final _sessionGoneEntries = <String, TimeEntry>{};
  final _ledger = OptimisticLedger();
  final _createJobs = <String, Future<String?>>{};

  /// In-flight amends for one row, in the order they were made. A slower
  /// older save must not land after a newer one, or paint the old row back.
  final _entryWrites = <String, Future<void>>{};

  /// Bumps the day list and the week strip without rebuilding the compose
  /// fields. A save's snapshot used to rebuild those fields mid-keystroke.
  final _paint = ValueNotifier<int>(0);
  List<Project>? _colourProjects;
  Map<String, int> _colourById = const {};

  void _repaintLedger() {
    _paint.value++;
  }

  @override
  void initState() {
    super.initState();
    _descriptionFocus.onKeyEvent = _onDescriptionKey;
    _descriptionFocus.addListener(_selectDescriptionOnFocus);
    final description = emulatorQuery('d');
    if (description != null) {
      _descriptionController.text = description;
    }
    final duration = emulatorQuery('dur');
    if (duration != null) {
      _durationController.text = duration;
      final parsed = parseDurationInput(duration);
      if (parsed != null) _minutes = parsed;
    }
    final category = emulatorQuery('c');
    if (category != null) {
      _categoryController.text = category;
    }
  }

  @override
  void setState(VoidCallback fn) {
    if (_sheetShowing) {
      if (!mounted) return;
      fn();
      final ctx = _sheetContext;
      if (ctx != null && ctx.mounted) {
        _sheetSetState?.call(() {});
      }
      return;
    }
    super.setState(fn);
  }

  void _scheduleDestroy(String id) {
    _destroyTimers.remove(id)?.cancel();
    final at = DateTime.now().add(_entryDestroyGrace);
    _destroyAt[id] = at;
    _destroyTimers[id] = Timer(_entryDestroyGrace, () {
      if (!mounted) return;
      _finalizeSessionDelete(id);
    });
  }

  void _cancelDestroy(String id) {
    _destroyTimers.remove(id)?.cancel();
    _destroyAt.remove(id);
  }

  void _cancelAllDestroys() {
    for (final t in _destroyTimers.values) {
      t.cancel();
    }
    _destroyTimers.clear();
    _destroyAt.clear();
  }

  void _finalizeSessionDelete(String id) {
    _destroyTimers.remove(id)?.cancel();
    _destroyAt.remove(id);
    final entry = _sessionDeleted.remove(id);
    if (entry == null) return;
    _sessionGone.add(id);
    _sessionGoneEntries[id] = entry;
    _repaintLedger();
  }

  @override
  void dispose() {
    _paint.dispose();
    _paletteScroll.dispose();
    _cancelAllDestroys();
    _justLoggedTimer?.cancel();
    _reviveTimer?.cancel();
    _descriptionFocus.onKeyEvent = null;
    _descriptionFocus.removeListener(_selectDescriptionOnFocus);
    _projectFocus.dispose();
    _categoryFocus.dispose();
    _descriptionFocus.dispose();
    _durationFocus.dispose();
    _projectController.dispose();
    _categoryController.dispose();
    _descriptionController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  bool _dayClosed(TenantMember member, DateTime day) {
    final nowUtc = DateTime.now().toUtc();
    return isLockedForWorker(
      editableUntil: editableUntilUtc(
        workDate: day,
        ianaTimeZone: member.timezone,
      ),
      nowUtc: nowUtc,
      unlockedUntilUtc: ref.read(unlockUntilProvider).value,
    );
  }

  String? _writeBlock(TenantMember member, DateTime day) {
    if (_dayClosed(member, day)) return Copy.locked;
    return null;
  }

  /// Tomorrow has its own line. Any later day is told to wait.
  String _notYetCopy() {
    final tz = ref.read(memberProvider).value?.timezone;
    final tomorrow = addDays(calendarToday(tz), 1);
    return formatYmd(ref.read(selectedDayProvider)) == formatYmd(tomorrow)
        ? Copy.futureDay
        : Copy.futureDayLater;
  }

  int _loggedMinutes({String? excludeId}) {
    final day = ref.read(selectedDayProvider);
    final entries = ref.read(dayEntriesProvider).value ?? [];
    return _ledger.loggedMinutes(
      live: entries,
      ymd: formatYmd(day),
      deletedIds: {..._sessionDeleted.keys, ..._sessionGone},
      excludeId: excludeId,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(selectedTenantIdProvider, (prev, next) {
      if (prev == next) return;
      setState(() {
        _primed = false;
        _projectId = null;
        _categoryId = null;
        _editingId = null;
        _awaitingEntryId = null;
        _awaitingDay = null;
        _justLoggedTimer?.cancel();
        _justLoggedId = null;
        _chipHighlight = null;
        _durationPairKey = null;
        _durationComboKey = null;
        _cancelAllDestroys();
        _sessionDeleted.clear();
        _sessionGone.clear();
        _sessionGoneEntries.clear();
        _deleteJobs.clear();
        _ledger.clear();
        _createJobs.clear();
        _entryWrites.clear();
        _paletteHold = null;
        _colourProjects = null;
        _colourById = const {};
        _usualHistory = null;
        _usualWeekday = null;
        _usualAsOfYmd = null;
        _usualCached = null;
        _usualWeekdayCached = null;
        _dayCompleteToastedYmd = null;
        _projectController.clear();
        _categoryController.clear();
        _descriptionController.clear();
        _minutes = 60;
        _durationController.text = formatDurationMinutes(60);
      });
    });
    ref.listen(selectedDayProvider, (prev, next) {
      if (prev == next) return;
      // Do not keep amending a row from another day while the strip moves on.
      if (_editingId != null) {
        _cancelEdit();
      } else {
        _chipHighlight = null;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final member = ref.read(memberProvider).value;
        if (member == null) return;
        if (isFutureWorkDate(workDate: next, ianaTimeZone: member.timezone)) {
          return;
        }
        if (_writeBlock(member, next) != null) return;
        if (_categoryId == null) {
          _categoryFocus.requestFocus();
        } else {
          _descriptionFocus.requestFocus();
        }
      });
    });
    // Entries, history, projects and personalization stay off this build.
    // A snapshot of any of them used to rebuild the compose fields.
    final member = ref.watch(memberProvider).value;
    final day = ref.watch(selectedDayProvider);
    final unlockUntil = ref.watch(unlockUntilProvider).value;
    final weekUnlocks = ref.watch(weekUnlocksProvider).value ?? {};
    final tzName = member?.timezone ?? 'Etc/UTC';
    final locked = member == null
        ? false
        : isLockedForWorker(
            editableUntil: editableUntilUtc(
              workDate: day,
              ianaTimeZone: tzName,
            ),
            nowUtc: DateTime.now().toUtc(),
            unlockedUntilUtc: unlockUntil,
          );
    // Calendar math only — do not wait for the member snapshot or the
    // entries Listen. A missing timezone falls back to UTC (tzName).
    final notYet = isFutureWorkDate(workDate: day, ianaTimeZone: tzName);

    final expected = member?.expectedForWeekday(day.weekday) ?? 0;

    return Shortcuts(
      shortcuts: {
        const SingleActivator(LogicalKeyboardKey.escape): const _EscapeIntent(),
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            const _SaveIntent(),
        const SingleActivator(LogicalKeyboardKey.enter, meta: true):
            const _SaveIntent(),
      },
      child: Actions(
        actions: {
          _EscapeIntent: CallbackAction<_EscapeIntent>(
            onInvoke: (_) {
              if (_editingId != null) _cancelEdit();
              return null;
            },
          ),
          _SaveIntent: CallbackAction<_SaveIntent>(
            onInvoke: (_) {
              if (!_saving) unawaited(_save());
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: _body(
            context: context,
            day: day,
            member: member,
            locked: locked,
            notYet: notYet,
            expected: expected,
            tzName: tzName,
            weekUnlocks: weekUnlocks,
          ),
        ),
      ),
    );
  }

  void _noteOpenedDay({
    required int expected,
    required int logged,
    required String ymd,
    required bool entriesLoading,
  }) {
    if (entriesLoading) return;
    // Already complete when opening the day: do not toast; remember for later adds.
    if (expected > 0 && logged >= expected && _dayCompleteToastedYmd != ymd) {
      _dayCompleteToastedYmd = ymd;
    }
    if (expected <= 0 || logged < expected) {
      if (_dayCompleteToastedYmd == ymd) _dayCompleteToastedYmd = null;
    }
  }

  void _schedulePrime({
    required List<RankedItem> rankedProjects,
    required Personalization personal,
    required bool locked,
    required bool notYet,
  }) {
    if (_primed || rankedProjects.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _primed) return;
      final seedName = emulatorQuery('p');
      final seeded = seedName == null
          ? null
          : rankedProjects.where((p) => p.name == seedName).firstOrNull;
      final matchedLast = rankedProjects
          .where((p) => p.id == personal.lastProjectId)
          .firstOrNull;
      final last = seeded ?? matchedLast ?? rankedProjects.first;
      // Only keep last category when this is still that project.
      final keepLastCategory = last.id == personal.lastProjectId;
      final seedDuration = emulatorQuery('dur');
      final parsedSeed = seedDuration == null
          ? null
          : parseDurationInput(seedDuration);
      setState(() {
        _primed = true;
        _projectId = last.id;
        _projectController.text = last.name;
        _categoryId = keepLastCategory ? personal.lastCategoryId : null;
        if (!keepLastCategory) {
          _categoryController.clear();
          _durationPairKey = null;
          _durationComboKey = null;
        }
        if (parsedSeed != null && seedDuration != null) {
          _minutes = parsedSeed;
          _durationController.text = seedDuration;
        } else if (keepLastCategory) {
          _minutes = personal.lastDurationMinutes ?? 60;
          _durationController.text = formatDurationMinutes(_minutes);
        } else {
          _minutes = 60;
          _durationController.text = formatDurationMinutes(60);
        }
      });
      _applyPairDuration();
      if (!locked && !notYet) {
        // Category field swaps from disabled→enabled after project primes;
        // focus on the next frame so the live combobox receives it.
        final focusCategory = _categoryId == null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (focusCategory && _categoryId == null) {
            _categoryFocus.requestFocus();
          } else {
            _descriptionFocus.requestFocus();
          }
        });
      }
    });
  }

  ({List<ProposedEntry>? all, List<ProposedEntry>? weekday}) _usualDayProposals(
    List<TimeEntry> history,
    DateTime day,
  ) {
    final asOfYmd = formatYmd(day);
    if (identical(history, _usualHistory) &&
        day.weekday == _usualWeekday &&
        asOfYmd == _usualAsOfYmd) {
      return (all: _usualCached, weekday: _usualWeekdayCached);
    }
    _usualHistory = history;
    _usualWeekday = day.weekday;
    _usualAsOfYmd = asOfYmd;
    final rows = [for (final e in history) e.asHistory];
    final asOf = DateTime.utc(day.year, day.month, day.day);
    _usualCached = proposeUsualDay(history: rows, asOf: asOf);
    _usualWeekdayCached = proposeUsualDay(
      history: rows,
      weekday: day.weekday,
      asOf: asOf,
    );
    return (all: _usualCached, weekday: _usualWeekdayCached);
  }
}
