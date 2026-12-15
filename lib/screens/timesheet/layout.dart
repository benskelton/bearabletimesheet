part of '../timesheet_screen.dart';

final _dayTitleFormat = DateFormat('EEE, d MMM');

/// Day body, ledger, and form layout builders for [TimesheetScreen].

extension _TimesheetLayout on _TimesheetScreenState {
  /// Small windows: the compose form and Often logged share the first column,
  /// the logged day is the second, and the copy actions sit on the date line.
  bool _phone(BuildContext context) => smallLayout(MediaQuery.sizeOf(context));

  Widget _body({
    required BuildContext context,
    required DateTime day,
    required TenantMember? member,
    required bool locked,
    required bool notYet,
    required int expected,
    required String tzName,
    required Map<String, DateTime> weekUnlocks,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = MediaQuery.sizeOf(context);
        final small = smallLayout(size);
        final compact = constraints.maxWidth < PageWidth.compact || small;
        final showForm = !locked && !notYet;
        // Wide ledger: fixed compose column. A future day keeps that
        // column empty, so the date does not slide left. Small window:
        // two equal columns, compose and Often logged on the left.
        final wide =
            constraints.maxWidth >= PageWidth.timesheetSplit && !small;
        final split = wide && (showForm || notYet);
        final beside = split || (showForm && small);
        final log = showForm
            ? _LogColumnHost(
                host: this,
                compact: compact,
                scrollPalette: split,
                locked: locked,
                notYet: notYet,
              )
            : null;
        final heading = _DayHeadingHost(
          host: this,
          day: day,
          expected: expected,
          tzName: tzName,
          showForm: showForm,
        );
        final ledger = _DayLedgerHost(
          host: this,
          day: day,
          compact: compact,
          locked: locked,
          notYet: notYet,
        );
        final side = pageSidePadding(size);
        final pad = EdgeInsets.fromLTRB(
          side,
          small ? 4 : 8,
          side,
          small ? 32 : 48,
        );
        final phone = small;
        final weekRow = _WeekStripHost(
          host: this,
          day: day,
          member: member,
          tzName: tzName,
          weekUnlocks: weekUnlocks,
          phone: phone,
        );
        // A future day says so in the empty-day label, not a second line.
        final statusLine = notYet
            ? null
            : locked
            ? Text(Copy.locked, style: Theme.of(context).textTheme.bodySmall)
            : null;

        // Wide: fixed compose column, Often logged scrolls inside it.
        // A future day leaves that column blank. Small: two equal columns.
        // Compose sits above Often logged.
        if (beside) {
          final loggedDay = KeyedSubtree(
            key: const ValueKey('timesheet-day'),
            child: ListView(
              children: [
                heading,
                SizedBox(height: small ? 8 : 12),
                ledger,
              ],
            ),
          );
          return Padding(
            padding: pad,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                weekRow,
                if (statusLine != null) ...[
                  const SizedBox(height: 4),
                  statusLine,
                ],
                SizedBox(height: small ? 4 : 6),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (split)
                        SizedBox(
                          key: const ValueKey('timesheet-log'),
                          // Two Often logged cards, plus the section padding
                          // and the scrollbar gutter. Empty on a future day.
                          width: PageWidth.timesheetForm,
                          child: log,
                        )
                      else if (log != null)
                        Expanded(
                          child: SingleChildScrollView(
                            key: const ValueKey('timesheet-log'),
                            child: log,
                          ),
                        ),
                      SizedBox(width: split ? 32 : 12),
                      Expanded(child: loggedDay),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final list = ListView(
          padding: pad,
          children: [
            weekRow,
            SizedBox(height: small ? 4 : 6),
            heading,
            ?statusLine,
            const SizedBox(height: 8),
            if (log != null)
              KeyedSubtree(key: const ValueKey('timesheet-log'), child: log),
            if (log != null) ...[
              const SizedBox(height: 12),
              const Divider(height: 1, thickness: 1),
              const SizedBox(height: 12),
            ],
            KeyedSubtree(key: const ValueKey('timesheet-day'), child: ledger),
          ],
        );
        return list;
      },
    );
  }

  Widget _heldPalette({
    required List<TimeEntry> history,
    required bool historyFailed,
    required Personalization personal,
    required List<Project> projects,
    required Map<String, List<TaskCategory>> batched,
    required bool settled,
    required String dayYmd,
  }) {
    final catsByProject = <String, List<TaskCategory>>{
      for (final project in projects)
        project.id: [
          for (final category in batched[project.id] ?? const <TaskCategory>[])
            if (category.active) category,
        ],
    };
    // Freeze membership and order for this day. Entry saves update history
    // and personalization, which would otherwise reshuffle the chips.
    if (_paletteHold?.dayYmd != dayYmd) {
      _paletteHold = holdPaletteSnapshot(
        held: _paletteHold,
        dayYmd: dayYmd,
        settled: settled,
        fresh: rankPaletteCombos(
          personal: personal,
          projects: projects,
          categoriesByProject: catsByProject,
          history: [for (final entry in history) entry.asHistory],
        ),
      );
    }
    final combos = _paletteHold?.dayYmd == dayYmd
        ? _paletteHold!.combos
        : const <RankedCombo>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (historyFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              Copy.error,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (combos.isNotEmpty) ...[
          _Palette(
            combos: combos,
            onAdd: _saving || _editingId != null ? null : _addFromCombo,
            colourFor: _projectColour,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _logPane({
    required List<RankedItem> rankedProjects,
    required Personalization personal,
    required bool compact,
    required Widget palette,
    bool scrollPalette = false,
  }) {
    final inlineForm = (!compact || _phone(context)) && _editingId == null;
    if (scrollPalette) {
      // Wide: compose and errors stay put; Often logged alone scrolls,
      // in its own scroll view (no nesting).
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Wide and small: compose card stays on the page. A medium narrow
          // window still opens it from "A new thing". The form yields while
          // a row is being edited.
          if (compact &&
              !_phone(context) &&
              !_composeOpen &&
              _editingId == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('compose-open'),
                  onPressed: _saving ? null : _openCompose,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(Copy.addingButton),
                ),
              ),
            ),
          if (inlineForm) ...[
            AnimatedSwitcher(
              duration: Motion.page,
              transitionBuilder: Motion.slideFadeSwitch,
              child: KeyedSubtree(
                key: const ValueKey('compose-form'),
                child: _ComposeKeyboardPad(
                  child: _form(rankedProjects, personal),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Expanded(
            // Always-on, slightly wider scrollbar; the cards keep clear of
            // it. The platform's automatic one is off so there is only one.
            child: Scrollbar(
              key: const ValueKey('palette-scrollbar'),
              controller: _paletteScroll,
              thumbVisibility: true,
              trackVisibility: true,
              thickness: PageWidth.paletteScrollbar,
              radius: const Radius.circular(PageWidth.paletteScrollbar / 2),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: SingleChildScrollView(
                  key: const ValueKey('palette-scroll'),
                  controller: _paletteScroll,
                  padding: const EdgeInsets.only(
                    right:
                        PageWidth.paletteScrollbar +
                        PageWidth.paletteScrollbarClearance,
                  ),
                  child: palette,
                ),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Wide and small: compose card stays on the page. A medium narrow
        // window still opens it from "A new thing". The form yields while
        // a row is being edited.
        if (compact && !_phone(context) && !_composeOpen && _editingId == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('compose-open'),
                onPressed: _saving ? null : _openCompose,
                icon: const Icon(Icons.add, size: 18),
                label: const Text(Copy.addingButton),
              ),
            ),
          ),
        if (inlineForm) ...[
          AnimatedSwitcher(
            duration: Motion.page,
            transitionBuilder: Motion.slideFadeSwitch,
            child: KeyedSubtree(
              key: const ValueKey('compose-form'),
              child: _ComposeKeyboardPad(
                child: _form(rankedProjects, personal),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        palette,
      ],
    );
  }

  Widget _dayLedger({
    required List<TimeEntry> listed,
    required bool pendingSave,
    required bool compact,
    required bool locked,
    required bool entriesLoading,
    required Map<String, List<TaskCategory>>? categories,
    bool notYet = false,
  }) {
    // A future day is local calendar math. Never stall on entries Listen.
    if (notYet && listed.isEmpty && !pendingSave) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          _notYetCopy(),
          key: const ValueKey('empty'),
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: Paper.mute),
        ),
      );
    }
    if (entriesLoading && listed.isEmpty && !pendingSave) {
      return const Padding(
        key: ValueKey('day-entries-loading'),
        padding: EdgeInsets.only(top: 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: PixelSpinner(size: 18),
        ),
      );
    }
    if (listed.isEmpty && !pendingSave) {
      final ymd = formatYmd(ref.read(selectedDayProvider));
      final gone = [
        for (final e in _sessionGoneEntries.values)
          if (e.workDate == ymd) e,
      ];
      if (gone.isNotEmpty && !notYet) {
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  Copy.vanishedBringItBack,
                  key: const ValueKey('gone-undo'),
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: Paper.mute),
                ),
              ),
              TextButton(
                key: const ValueKey('gone-undo-action'),
                onPressed: () {
                  for (final e in gone) {
                    unawaited(_undeleteRow(e));
                  }
                },
                child: const Text(Copy.undo),
              ),
            ],
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          notYet ? _notYetCopy() : Copy.emptyDay,
          key: const ValueKey('empty'),
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: Paper.mute),
        ),
      );
    }
    String? markFor(TimeEntry entry) {
      // No category yet: column 1 is a time mark. Otherwise the category icon
      // (configured, or the automatic one).
      if (entry.categoryId.isEmpty || categories == null) return null;
      String? configured;
      for (final category
          in categories[entry.projectId] ?? const <TaskCategory>[]) {
        if (category.id == entry.categoryId) {
          configured = category.emoji;
          break;
        }
      }
      return emojiForCategory(
        projectId: entry.projectId,
        categoryId: entry.categoryId,
        configured: configured,
      );
    }

    _EntryTile tileFor(TimeEntry entry, {required bool showProject}) {
      return _EntryTile(
        key: ValueKey(entry.id),
        entry: entry,
        compact: compact,
        locked: locked,
        deleted: _sessionDeleted.containsKey(entry.id),
        editing: entry.id == _editingId,
        celebrate:
            entry.id == _justLoggedId && !_sessionDeleted.containsKey(entry.id),
        onEdit: () => _beginEdit(entry),
        // Icons stay put through saves; _duplicate ignores taps mid-save.
        onDuplicate: locked ? null : () => _duplicate(entry),
        onDelete: locked ? null : () => _deleteRow(entry),
        onUndelete: () => _undeleteRow(entry),
        showProject: showProject,
        categoryEmoji: markFor(entry),
        projectColour: _projectColour(entry.projectId),
      );
    }

    // Folded deletes leave at once: no row, and no "0h" header left behind.
    final groups = groupDayEntriesByProject([
      for (final entry in listed)
        if (!(_sessionDeleted.containsKey(entry.id) &&
            _foldedIds.contains(entry.id)))
          entry,
    ]);
    final groupCards = <Widget>[
      for (var i = 0; i < groups.length; i++)
        _projectGroupCard(
          group: groups[i],
          // One light face for every project group, whatever its place.
          face: Paper.entryFace,
          totalMinutes: groups[i].entries
              .where((e) => !_sessionDeleted.containsKey(e.id))
              .fold<int>(0, (sum, e) => sum + e.durationMinutes),
          child: LayoutBuilder(
            builder: (context, constraints) => _loggedRows(
              entries: groups[i].entries,
              maxWidth: constraints.maxWidth,
              tileFor: tileFor,
            ),
          ),
        ),
    ];

    return Column(
      children: [
        if (groupCards.isNotEmpty) Column(children: groupCards),
        if (pendingSave)
          const Padding(
            key: ValueKey('saving-entry'),
            padding: EdgeInsets.only(top: 8),
            child: InlineSpinner(),
          ),
      ],
    );
  }

  /// Logged cards share one width. A narrow column is one card wide. Two
  /// columns need [PageWidth.loggedCard] each. A third starts at the smaller
  /// [PageWidth.loggedCardExtra] floor so two cards do not keep stretching.
  /// Those cards then grow so a full row has no empty margin. A short row,
  /// and a project with fewer cards, keep that same width.
  Widget _loggedRows({
    required List<TimeEntry> entries,
    required double maxWidth,
    required _EntryTile Function(TimeEntry entry, {required bool showProject})
    tileFor,
  }) {
    if (entries.isEmpty || !maxWidth.isFinite || maxWidth <= 0) {
      return const SizedBox.shrink();
    }
    const gap = PageWidth.comboGap;
    final columns = PageWidth.loggedCardColumns(
      maxWidth,
      oneColumnBelow: TimesheetPhone.oneColumn,
    );
    return Column(
      children: [
        for (var start = 0; start < entries.length; start += columns)
          Padding(
            padding: EdgeInsets.only(top: start == 0 ? 0 : gap),
            child: _loggedRow(
              entries: entries,
              start: start,
              columns: columns,
              maxWidth: maxWidth,
              gap: gap,
              tileFor: tileFor,
            ),
          ),
      ],
    );
  }

  Widget _loggedRow({
    required List<TimeEntry> entries,
    required int start,
    required int columns,
    required double maxWidth,
    required double gap,
    required _EntryTile Function(TimeEntry entry, {required bool showProject})
    tileFor,
  }) {
    final end = start + columns < entries.length
        ? start + columns
        : entries.length;
    final width = (maxWidth - gap * (columns - 1)) / columns;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var j = start; j < end; j++) ...[
          if (j > start) SizedBox(width: gap),
          _Collapse(
            key: ValueKey('collapse-${entries[j].id}'),
            visible: !_sessionDeleted.containsKey(entries[j].id),
            // Undo after a fold: re-enter at zero and unfold.
            appear: _foldedIds.remove(entries[j].id),
            onFolded: () {
              if (!mounted || !_sessionDeleted.containsKey(entries[j].id)) {
                return;
              }
              setState(() => _foldedIds.add(entries[j].id));
            },
            child: SizedBox(
              width: width,
              child: tileFor(entries[j], showProject: false),
            ),
          ),
        ],
      ],
    );
  }

  Widget _projectGroupCard({
    required DayProjectGroup group,
    required Color face,
    required int totalMinutes,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        key: ValueKey('project-group-${group.projectId}'),
        color: face,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Paper.rule.withValues(alpha: 0.9)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TimesheetPhone.dayInset,
            TimesheetPhone.dayInset,
            TimesheetPhone.dayInset,
            8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      group.projectName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CardType.projectName(
                        Theme.of(context).textTheme.titleMedium,
                        colour: _projectColour(group.projectId),
                        weight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatHoursSoFar(totalMinutes),
                    key: ValueKey('project-total-${group.projectId}'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              child,
            ],
          ),
        ),
      ),
    );
  }

  /// Stored colour when the project has one, else its slot in the
  /// workspace's project order, so projects never share a hue below nine.
  /// One map for the current project list, shared by every card and chip.
  Color _projectColour(String projectId) {
    final projects =
        ref.read(assignedProjectsProvider).value ?? const <Project>[];
    if (!identical(projects, _colourProjects)) {
      _colourProjects = projects;
      _colourById = projectColours([
        for (final p in projects) (id: p.id, stored: p.colour),
      ]);
    }
    return Color(_colourById[projectId] ?? kProjectPalette.first);
  }

  Widget _dayHeading(
    BuildContext context,
    DateTime day,
    int logged,
    int expected,
    String tzName, {
    bool showSpeedActions = false,
    List<ProposedEntry>? usual,
    List<ProposedEntry>? usualWeekday,
    List<TimeEntry> history = const [],
    String ymd = '',
    bool entriesLoading = false,
    List<BarSegment> segments = const [],
  }) {
    final today = calendarToday(tzName);
    final onToday = formatYmd(day) == formatYmd(today);
    final dateStyle = Theme.of(context).textTheme.headlineSmall;
    final dateText = Text(
      _dayTitleFormat.format(day),
      key: const ValueKey('day-title'),
      style: dateStyle,
    );
    final leading = Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 10,
      runSpacing: 4,
      children: [
        // The strip rings today's date. The heading pops when this day is today.
        SuccessBurst(play: onToday, child: dateText),
        if (!entriesLoading)
          Text(
            formatHoursSoFar(logged),
            key: const ValueKey('day-score'),
            // Same face as a logged duration, sized to the date beside it.
            style: CardType.dayTotal(Theme.of(context), dateStyle),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TimesheetPhone.dayInset,
          ),
          child: _DayTitleBar(
            leading: leading,
            trailing: showSpeedActions
                ? Wrap(
                    spacing: 10,
                    runSpacing: PageWidth.comboGap,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: _copyDayButtons(
                      usual: usual,
                      usualWeekday: usualWeekday,
                      weekday: day.weekday,
                      history: history,
                      ymd: ymd,
                      short: _phone(context),
                    ),
                  )
                : null,
          ),
        ),
        if (!entriesLoading)
          DayProgressBar(
            loggedMinutes: logged,
            expectedMinutes: expected,
            segments: [
              for (final seg in segments)
                (colour: _projectColour(seg.projectId), minutes: seg.minutes),
            ],
          ),
      ],
    );
  }

  /// Usual day, usual weekday, and last working day, at the right of the
  /// day column. They share the date line when they fit, and sit on the
  /// next line, still at the right, when they do not. A small window uses
  /// the short labels at the same 32-tall chrome as the desktop buttons.
  List<Widget> _copyDayButtons({
    required List<ProposedEntry>? usual,
    required List<ProposedEntry>? usualWeekday,
    required int weekday,
    required List<TimeEntry> history,
    required String ymd,
    bool short = false,
  }) {
    final usualReady = usual != null && !_saving;
    final weekdayReady = usualWeekday != null && !_saving;
    // Phone keeps a 32-tall target so three short labels share the date line.
    // Desktop stays compact. Standard density on the phone avoids a second
    // shrink from the phone theme.
    final style = OutlinedButton.styleFrom(
      visualDensity: short ? VisualDensity.standard : VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.symmetric(
        horizontal: short ? 8 : 12,
        vertical: short ? 0 : 8,
      ),
      minimumSize: const Size(0, 32),
    );
    final usualButton = OutlinedButton(
      key: ValueKey(usual == null ? 'usual-day-hint' : 'usual-day'),
      style: style,
      onPressed: usualReady
          ? () => _confirmRows(usual, Copy.usualDay, usualDay: true)
          : null,
      child: Text(short ? Copy.copyUsualDayShort : Copy.copyUsualDay),
    );
    final weekdayButton = OutlinedButton(
      key: ValueKey(
        usualWeekday == null ? 'usual-weekday-hint' : 'usual-weekday',
      ),
      style: style,
      onPressed: weekdayReady
          ? () => _confirmRows(
              usualWeekday,
              Copy.usualWeekdayTitle(weekday),
              usualDay: true,
            )
          : null,
      child: Text(
        short
            ? Copy.copyUsualWeekdayShort(weekday)
            : Copy.copyUsualWeekday(weekday),
      ),
    );
    return [
      if (usual == null)
        Tooltip(message: Copy.usualDayEmpty, child: usualButton)
      else
        usualButton,
      if (usualWeekday == null)
        Tooltip(message: Copy.usualWeekdayEmpty(weekday), child: weekdayButton)
      else
        weekdayButton,
      OutlinedButton(
        key: const ValueKey('copy-last-day'),
        style: style,
        onPressed: _saving
            ? null
            : () => _copyLastWorkingDay(history: history, ymd: ymd),
        child: Text(short ? Copy.copyLastDayShort : Copy.copyLastDayLabel),
      ),
    ];
  }

  void _copyLastWorkingDay({
    required List<TimeEntry> history,
    required String ymd,
  }) {
    final previous = [...historyDates(history.map((e) => e.workDate), ymd)];
    if (previous.isEmpty) {
      showPaperToast(context, message: Copy.noCopyDay);
      return;
    }
    final last = previous.last;
    final rows = history
        .where((e) => e.workDate == last)
        .map(
          (e) => ProposedEntry(
            projectId: e.projectId,
            categoryId: e.categoryId,
            description: e.description,
            durationMinutes: e.durationMinutes,
          ),
        )
        .toList();
    unawaited(_confirmRows(rows, Copy.copyLastDay));
  }

  Widget _form(List<RankedItem> rankedProjects, Personalization personal) {
    final editing = _editingId != null;
    // Same colours as a logged card: project in its own colour, category in
    // the AA grey, description in full ink.
    final projectId = _projectId;
    final projectStyle = CardType.projectName(
      null,
      colour: projectId == null ? null : _projectColour(projectId),
      weight: FontWeight.w900,
    );
    final categoryStyle = TextStyle(
      fontWeight: FontWeight.w700,
      color: CardType.muteOn(Paper.canvas),
    );
    final descriptionStyle = TextStyle(
      fontWeight: FontWeight.w400,
      color: CardType.descriptionInk,
    );
    final fields = Column(
      key: const ValueKey('form'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            _phone(context)
                ? (editing ? Copy.amendingShort : Copy.addingShort)
                : (editing ? Copy.amending : Copy.adding),
            key: ValueKey(editing ? 'editing-label' : 'adding-label'),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: editing ? Paper.ochre : null,
            ),
          ),
        ),
        // Same hierarchy as a palette/entry card: project → category → description.
        CappedField(
          width: FieldWidth.description,
          child: RankedCombobox(
            label: Copy.project,
            items: rankedProjects,
            focusNode: _projectFocus,
            controller: _projectController,
            enabled: rankedProjects.isNotEmpty,
            style: projectStyle,
            itemStyleOf: (item) =>
                CardType.projectName(null, colour: _projectColour(item.id)),
            onSelected: (item) {
              final next = item?.id;
              setState(() {
                if (next != _projectId) {
                  _categoryId = null;
                  _categoryController.clear();
                  _durationPairKey = null;
                  _durationComboKey = null;
                  _chipHighlight = null;
                }
                _projectId = next;
              });
              _applyPairDuration();
              _applyComboDuration();
            },
            onSubmitted: () {
              if (_categoryId != null) {
                _descriptionFocus.requestFocus();
              } else {
                _categoryFocus.requestFocus();
              }
            },
          ),
        ),
        const SizedBox(height: 6),
        CappedField(
          width: FieldWidth.description,
          child: _CategoryField(
            projectId: _projectId,
            personal: personal,
            controller: _categoryController,
            focusNode: _categoryFocus,
            selectedId: _categoryId,
            style: categoryStyle,
            onSelected: (id) {
              setState(() {
                _categoryId = id;
                _durationComboKey = null;
                _chipHighlight = null;
              });
              _applyPairDuration();
              _applyComboDuration();
            },
            onSubmitted: () => _descriptionFocus.requestFocus(),
          ),
        ),
        if (rankedProjects.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              Copy.noProjects,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 6),
        CappedField(
          width: FieldWidth.description,
          child: Tooltip(
            message: Copy.privacy,
            child: TextField(
              key: const ValueKey('description'),
              controller: _descriptionController,
              focusNode: _descriptionFocus,
              onTap: () {
                _reviveTimer?.cancel();
                _reviveTimer = reviveTextInputOnTap(
                  _descriptionFocus,
                  _descriptionController,
                );
              },
              style: descriptionStyle,
              maxLines: 1,
              maxLength: kMaxDescriptionLength,
              enableIMEPersonalizedLearning: false,
              autocorrect: false,
              enableSuggestions: false,
              scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 80),
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: Copy.description,
                counterText: '',
              ),
              onSubmitted: (_) {
                final description = _descriptionController.text.trim();
                if (description.length < kMinDescriptionLength ||
                    description.length > kMaxDescriptionLength) {
                  if (description.isNotEmpty) {
                    _warn(
                      description.length > kMaxDescriptionLength
                          ? Copy.longDescription
                          : Copy.shortDescription,
                    );
                  }
                  _descriptionFocus.requestFocus();
                  return;
                }
                if (!_saving) unawaited(_save());
              },
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _descriptionController,
          builder: (context, _) {
            final chips = visibleDescriptionChips(
              context,
              descriptionChipsForPair(
                recentByPair: personal.recentByPair,
                frequentByPair: personal.frequentByPair,
                projectId: _projectId,
                categoryId: _categoryId,
                globalRecent: personal.globalRecent,
              ),
            );
            final highlight = _chipHighlight;
            return _Chips(
              chips: chips,
              selected: _descriptionController.text.trim(),
              highlighted:
                  highlight != null &&
                      highlight >= 0 &&
                      highlight < chips.length
                  ? chips[highlight]
                  : null,
              onPick: _pickDescriptionChip,
            );
          },
        ),
        // Double the usual gap: the duration row reads as its own step.
        const SizedBox(key: ValueKey('compose-duration-gap'), height: 12),
        _composeActions(editing, rankedProjects),
      ],
    );

    return Material(
      key: ValueKey(editing ? 'editor-card' : 'compose-card'),
      color: Paper.composeFace,
      elevation: 3,
      shadowColor: Paper.boardShadow.withValues(alpha: 0.22),
      shape: composeCardShape(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: fields,
      ),
    );
  }

  /// Duration on the left. In "A new thing", Add sits on the right edge of
  /// the card, and drops to the next line — still at the right — when the
  /// card is too narrow to keep the duration control wide. Amend keeps
  /// Save, Cancel, and Delete on one wrapping row.
  Widget _composeActions(bool editing, List<RankedItem> rankedProjects) {
    final duration = DurationField(
      controller: _durationController,
      focusNode: _durationFocus,
      minutes: _minutes,
      onMinutes: (m) =>
          _setMinutes(m, syncText: !_durationFocus.hasFocus, rebuild: false),
      onSubmitted: _saving || rankedProjects.isEmpty ? null : _save,
    );
    final save = FilledButton(
      key: const ValueKey('save-entry'),
      // Stay enabled; _save names whatever is still missing.
      onPressed: _saving ? null : _save,
      child: Text(editing ? Copy.save : Copy.add),
    );
    if (editing) {
      return FieldRow(
        children: [
          CappedField(width: 260, child: duration),
          save,
          TextButton(
            key: const ValueKey('cancel-edit'),
            onPressed: _saving ? null : _cancelEdit,
            child: const Text(Copy.cancel),
          ),
          TextButton(
            key: const ValueKey('delete-entry'),
            onPressed: _saving ? null : _deleteFromEditor,
            child: const Text(Copy.delete),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Below this, the − / value / + row and Add no longer share a line.
        final sideBySide = constraints.maxWidth >= 300;
        if (!sideBySide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              duration,
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: save),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: CappedField(width: 260, child: duration)),
            Padding(padding: const EdgeInsets.only(left: 12), child: save),
          ],
        );
      },
    );
  }
}

bool _providerSettled(AsyncValue<Object?> value) =>
    collectionReadReady(hasValue: value.hasValue, hasError: value.hasError) &&
    !value.isLoading;

mixin _PaintsWithLedger<T extends StatefulWidget> on State<T> {
  _TimesheetScreenState get ledgerHost;

  @override
  void initState() {
    super.initState();
    ledgerHost._paint.addListener(_onLedgerPaint);
  }

  @override
  void dispose() {
    ledgerHost._paint.removeListener(_onLedgerPaint);
    super.dispose();
  }

  void _onLedgerPaint() {
    if (mounted) setState(() {});
  }
}

class _WeekStripHost extends ConsumerStatefulWidget {
  const _WeekStripHost({
    required this.host,
    required this.day,
    required this.member,
    required this.tzName,
    required this.weekUnlocks,
    required this.phone,
  });

  final _TimesheetScreenState host;
  final DateTime day;
  final TenantMember? member;
  final String tzName;
  final Map<String, DateTime> weekUnlocks;
  final bool phone;

  @override
  ConsumerState<_WeekStripHost> createState() => _WeekStripHostState();
}

class _WeekStripHostState extends ConsumerState<_WeekStripHost>
    with _PaintsWithLedger {
  @override
  _TimesheetScreenState get ledgerHost => widget.host;

  @override
  Widget build(BuildContext context) {
    final weekAsync = ref.watch(weekEntriesProvider);
    // Loading is not an empty week. Painting 0:00 here flashes over real hours
    // whenever the week changes. The previous week must not stand in either.
    final weekReady = weekAsync.hasValue && !weekAsync.isLoading;
    final week = weekReady ? weekAsync.requireValue : const <TimeEntry>[];
    if (weekReady) {
      loadTraceOnce('week-entries-ready', 'count=${week.length}');
      loadTraceOnce('totals-visible');
    }
    final host = widget.host;
    final day = widget.day;
    final minutes = weekReady
        ? host._ledger.loggedMinutesByYmd(
            live: week,
            ymds: [for (final d in weekDates(day)) formatYmd(d)],
            deletedIds: {...host._sessionDeleted.keys, ...host._sessionGone},
          )
        : null;
    final nowUtc = DateTime.now().toUtc();
    final weekDays = [
      for (final d in weekDates(day))
        WeekDaySummary(
          date: d,
          loggedMinutes: minutes == null ? null : (minutes[formatYmd(d)] ?? 0),
          expectedMinutes: widget.member?.expectedForWeekday(d.weekday) ?? 0,
          locked: isLockedForWorker(
            editableUntil: editableUntilUtc(
              workDate: d,
              ianaTimeZone: widget.tzName,
            ),
            nowUtc: nowUtc,
            unlockedUntilUtc: widget.weekUnlocks[formatYmd(d)],
          ),
        ),
    ];
    final phone = widget.phone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: Copy.prevWeek,
              visualDensity: phone
                  ? VisualDensity.standard
                  : VisualDensity.compact,
              constraints: BoxConstraints(
                minWidth: phone ? 28 : 32,
                minHeight: 32,
              ),
              padding: EdgeInsets.zero,
              onPressed: () {
                ref.read(selectedDayProvider.notifier).select(addDays(day, -7));
              },
              icon: Icon(Icons.chevron_left, size: phone ? 20 : 24),
            ),
            Expanded(
              child: WeekStrip(
                days: weekDays,
                selected: day,
                today: calendarToday(widget.tzName),
                onSelect: (d) =>
                    ref.read(selectedDayProvider.notifier).select(d),
              ),
            ),
            IconButton(
              tooltip: Copy.nextWeek,
              visualDensity: phone
                  ? VisualDensity.standard
                  : VisualDensity.compact,
              constraints: BoxConstraints(
                minWidth: phone ? 28 : 32,
                minHeight: 32,
              ),
              padding: EdgeInsets.zero,
              onPressed: () {
                ref.read(selectedDayProvider.notifier).select(addDays(day, 7));
              },
              icon: Icon(Icons.chevron_right, size: phone ? 20 : 24),
            ),
          ],
        ),
        if (weekAsync.hasError && !weekAsync.isLoading)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              Copy.error,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _DayHeadingHost extends ConsumerStatefulWidget {
  const _DayHeadingHost({
    required this.host,
    required this.day,
    required this.expected,
    required this.tzName,
    required this.showForm,
  });

  final _TimesheetScreenState host;
  final DateTime day;
  final int expected;
  final String tzName;
  final bool showForm;

  @override
  ConsumerState<_DayHeadingHost> createState() => _DayHeadingHostState();
}

class _DayHeadingHostState extends ConsumerState<_DayHeadingHost>
    with _PaintsWithLedger {
  @override
  _TimesheetScreenState get ledgerHost => widget.host;

  @override
  Widget build(BuildContext context) {
    final entriesAsync = ref.watch(dayEntriesProvider);
    final historyAsync = ref.watch(historyProvider);
    final entriesLoading = entriesAsync.isLoading || !entriesAsync.hasValue;
    final history = historyAsync.isLoading || !historyAsync.hasValue
        ? const <TimeEntry>[]
        : historyAsync.requireValue;
    final host = widget.host;
    final day = widget.day;
    final ymd = formatYmd(day);
    final live = entriesLoading
        ? const <TimeEntry>[]
        : entriesAsync.requireValue;
    final logged = host._ledger.loggedMinutes(
      live: live,
      ymd: ymd,
      deletedIds: {...host._sessionDeleted.keys, ...host._sessionGone},
    );
    host._noteOpenedDay(
      expected: widget.expected,
      logged: logged,
      ymd: ymd,
      entriesLoading: entriesLoading,
    );
    final usual = host._usualDayProposals(history, day);
    final active = host._ledger.merge(
      live: live,
      ymd: ymd,
      deletedIds: {...host._sessionDeleted.keys, ...host._sessionGone},
    );
    final segments = barSegments([
      for (final e in active)
        (projectId: e.projectId, minutes: e.durationMinutes),
    ]);
    return host._dayHeading(
      context,
      day,
      logged,
      widget.expected,
      widget.tzName,
      showSpeedActions: widget.showForm && !entriesLoading,
      usual: usual.all,
      usualWeekday: usual.weekday,
      history: history,
      ymd: ymd,
      entriesLoading: entriesLoading,
      segments: segments,
    );
  }
}

class _DayLedgerHost extends ConsumerStatefulWidget {
  const _DayLedgerHost({
    required this.host,
    required this.day,
    required this.compact,
    required this.locked,
    required this.notYet,
  });

  final _TimesheetScreenState host;
  final DateTime day;
  final bool compact;
  final bool locked;
  final bool notYet;

  @override
  ConsumerState<_DayLedgerHost> createState() => _DayLedgerHostState();
}

class _DayLedgerHostState extends ConsumerState<_DayLedgerHost>
    with _PaintsWithLedger {
  @override
  _TimesheetScreenState get ledgerHost => widget.host;

  @override
  Widget build(BuildContext context) {
    final entriesAsync = ref.watch(dayEntriesProvider);
    final categories = ref.watch(assignedCategoriesByProjectProvider).value;
    if (entriesAsync.hasError &&
        !entriesAsync.hasValue &&
        !entriesAsync.isLoading) {
      return EmptyScene(message: publicError(entriesAsync.error), alert: true);
    }
    final entriesLoading = entriesAsync.isLoading || !entriesAsync.hasValue;
    final host = widget.host;
    final ymd = formatYmd(widget.day);
    final live = entriesLoading
        ? const <TimeEntry>[]
        : entriesAsync.requireValue;
    final deleted = {...host._sessionDeleted.keys, ...host._sessionGone};
    final active = host._ledger.merge(
      live: live,
      ymd: ymd,
      deletedIds: deleted,
    );
    final softDeleted = [
      for (final e in host._sessionDeleted.values)
        if (e.workDate == ymd &&
            !host._sessionGone.contains(e.id) &&
            !host._ledger.pendingCreates.containsKey(e.id))
          e,
    ];
    final listed = sortDayEntries([...active, ...softDeleted]);
    host._resolveAwaitingEntry(listed);
    return host._dayLedger(
      listed: listed,
      pendingSave: host._savingCaptionVisible(ymd, listed),
      compact: widget.compact,
      locked: widget.locked,
      entriesLoading: entriesLoading,
      categories: categories,
      notYet: widget.notYet,
    );
  }
}

class _LogColumnHost extends ConsumerStatefulWidget {
  const _LogColumnHost({
    required this.host,
    required this.compact,
    required this.scrollPalette,
    required this.locked,
    required this.notYet,
  });

  final _TimesheetScreenState host;
  final bool compact;
  final bool scrollPalette;
  final bool locked;
  final bool notYet;

  @override
  ConsumerState<_LogColumnHost> createState() => _LogColumnHostState();
}

class _LogColumnHostState extends ConsumerState<_LogColumnHost> {
  /// The screen remounts per workspace. Until this mount has a settled list,
  /// a held value is the old workspace's or an empty placeholder.
  bool _projectsSettled = false;

  @override
  void didUpdateWidget(covariant _LogColumnHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The screen rebuilds when the draft changes (prime, save, edit).
    // Watched providers do not, so an entry snapshot leaves these fields be.
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    final projectsAsync = ref.watch(assignedProjectsProvider);
    // An error or a missing value is still "fetching". Only a yielded
    // list (including an authoritative empty one) may leave this state.
    _projectsSettled |= projectsAsync.hasValue;
    // First visit: a small mark in this column. The week and the day stay up.
    if (!_projectsSettled) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            const PixelSpinner(size: 18),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                Copy.fetchingProjects,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      );
    }
    // Wait for the first personalization result. Priming earlier locks the
    // draft to an empty profile, and the category (and its chips) never land.
    final personalSettled = ref.watch(
      personalizationProvider.select(
        (value) => value.hasValue || (value.hasError && !value.isLoading),
      ),
    );
    final personal = personalSettled
        ? (ref.read(personalizationProvider).value ?? Personalization.empty())
        : Personalization.empty();
    final projects = [
      for (final project in projectsAsync.requireValue)
        if (project.active) project,
    ];
    final ranked = rankPickerItems([
      for (final project in projects)
        RankedItem(
          id: project.id,
          name: project.name,
          usageCount: personal.projectCounts[project.id] ?? 0,
          lastUsed: personal.lastUsedAt[project.id],
        ),
    ]);
    if (personalSettled) {
      host._schedulePrime(
        rankedProjects: ranked,
        personal: personal,
        locked: widget.locked,
        notYet: widget.notYet,
      );
    }
    return host._logPane(
      rankedProjects: ranked,
      personal: personal,
      compact: widget.compact,
      scrollPalette: widget.scrollPalette,
      palette: _PaletteHost(host: host),
    );
  }
}

class _PaletteHost extends ConsumerWidget {
  const _PaletteHost({required this.host});

  final _TimesheetScreenState host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(historyProvider);
    final personalAsync = ref.watch(personalizationProvider);
    final projectsAsync = ref.watch(assignedProjectsProvider);
    final categoriesAsync = ref.watch(assignedCategoriesByProjectProvider);
    final history = historyAsync.isLoading || !historyAsync.hasValue
        ? const <TimeEntry>[]
        : historyAsync.requireValue;
    final projects = [
      for (final project in projectsAsync.value ?? const <Project>[])
        if (project.active) project,
    ];
    return host._heldPalette(
      history: history,
      historyFailed: historyAsync.hasError && !historyAsync.isLoading,
      personal: personalAsync.value ?? Personalization.empty(),
      projects: projects,
      batched: categoriesAsync.value ?? const {},
      settled:
          _providerSettled(historyAsync) &&
          _providerSettled(personalAsync) &&
          _providerSettled(projectsAsync) &&
          _providerSettled(categoriesAsync),
      dayYmd: formatYmd(ref.watch(selectedDayProvider)),
    );
  }
}

/// Date and score on the left. Copy buttons at the right of the same line
/// when they fit, otherwise on the next line, still at the right.
class _DayTitleBar extends MultiChildRenderObjectWidget {
  _DayTitleBar({required Widget leading, Widget? trailing})
    : super(children: [leading, ?trailing]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderDayTitleBar();
}

class _HeadingParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderDayTitleBar extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HeadingParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HeadingParentData> {
  static const _gap = 10.0;
  static const _runGap = PageWidth.comboGap;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HeadingParentData) {
      child.parentData = _HeadingParentData();
    }
  }

  @override
  void performLayout() {
    final lead = firstChild!;
    final trail = childAfter(lead);
    final maxWidth = constraints.maxWidth;
    final bounded = maxWidth.isFinite;
    final loose = bounded
        ? BoxConstraints(maxWidth: maxWidth)
        : const BoxConstraints();

    if (trail == null) {
      lead.layout(loose, parentUsesSize: true);
      (lead.parentData! as _HeadingParentData).offset = Offset.zero;
      size = constraints.constrain(lead.size);
      return;
    }

    lead.layout(const BoxConstraints(), parentUsesSize: true);
    trail.layout(const BoxConstraints(), parentUsesSize: true);
    final together = lead.size.width + _gap + trail.size.width;
    if (!bounded || together <= maxWidth) {
      final width = bounded ? maxWidth : together;
      final height = lead.size.height > trail.size.height
          ? lead.size.height
          : trail.size.height;
      (lead.parentData! as _HeadingParentData).offset = Offset(
        0,
        height - lead.size.height,
      );
      (trail.parentData! as _HeadingParentData).offset = Offset(
        width - trail.size.width,
        height - trail.size.height,
      );
      size = constraints.constrain(Size(width, height));
      return;
    }

    lead.layout(loose, parentUsesSize: true);
    trail.layout(loose, parentUsesSize: true);
    (lead.parentData! as _HeadingParentData).offset = Offset.zero;
    (trail.parentData! as _HeadingParentData).offset = Offset(
      maxWidth - trail.size.width,
      lead.size.height + _runGap,
    );
    size = constraints.constrain(
      Size(maxWidth, lead.size.height + _runGap + trail.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}

/// Keyboard inset for on-page compose. Sheet and modal already pad themselves.
class _ComposeKeyboardPad extends StatelessWidget {
  const _ComposeKeyboardPad({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    if (inset == 0) return child;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: child,
    );
  }
}

/// Phone breakpoints for the timesheet.
abstract final class TimesheetPhone {
  /// Below this card-area width entry cards go one per row.
  /// The phone layout itself is [smallLayout].
  static const oneColumn = 480.0;

  /// Inner pad of a project group, and of the date / copy row above it.
  static const dayInset = 10.0;
}
