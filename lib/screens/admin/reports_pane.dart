part of '../admin_screen.dart';

class _ReportsPane extends ConsumerStatefulWidget {
  const _ReportsPane();

  @override
  ConsumerState<_ReportsPane> createState() => _ReportsPaneState();
}

class _ReportsPaneState extends ConsumerState<_ReportsPane> {
  ReportPreset? _preset = ReportPreset.last7Days;
  DateTime? _customStart;
  DateTime? _customEnd;
  var _filter = ReportFilter.none;
  var _report = _Report.totals;
  var _totalsBy = _TotalsBy.person;
  var _exporting = false;
  Object? _builtKey;
  (Widget body, String? csv, String file)? _built;

  // Called from build: watch, so a zone change moves "today" at once.
  DateTime _todayOf(WidgetRef ref) => calendarToday(
    ref.watch(memberProvider).value?.timezone ?? browserTimeZone(),
  );

  ({DateTime start, DateTime end}) _range(DateTime today) {
    if (_preset case final preset?) return reportPresetRange(preset, today);
    final start = _customStart ?? today;
    final end = _customEnd ?? today;
    if (start.isAfter(end)) return (start: end, end: start);
    return (start: start, end: end);
  }

  void _applyPreset(ReportPreset preset) {
    setState(() {
      _preset = preset;
      _customStart = null;
      _customEnd = null;
    });
  }

  void _setBound({required bool isStart, required DateTime day}) {
    setState(() {
      _preset = null;
      if (isStart) {
        _customStart = day;
        if (_customEnd != null && day.isAfter(_customEnd!)) {
          _customEnd = day;
        }
      } else {
        _customEnd = day;
        if (_customStart != null && day.isBefore(_customStart!)) {
          _customStart = day;
        }
      }
    });
  }

  Future<void> _export({
    required String tenantId,
    required String startYmd,
    required String endYmd,
  }) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await runWithToast(context, () async {
        final csv = await ref
            .read(functionsApiProvider)
            .exportCsv(
              tenantId: tenantId,
              startDate: startYmd,
              endDate: endYmd,
              workerUid: _filter.uid,
              projectId: _filter.projectId,
              categoryId: _filter.categoryId,
            );
        downloadCsv(csv, csvExportFilename(startYmd, endYmd));
      }, success: Copy.csvExported);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _download(String csv, String filename) {
    downloadCsv(csv, filename);
    showPaperToast(
      context,
      message: Copy.csvExported,
      kind: PaperToastKind.success,
    );
  }

  Future<void> _openSuggestionBox(String tenantId) async {
    final sent = await showCalmDialog<bool>(
      context: context,
      builder: (_) => _SuggestionBoxDialog(tenantId: tenantId),
    );
    if (sent == true && mounted) {
      showPaperToast(
        context,
        message: Copy.suggestionBoxSent,
        kind: PaperToastKind.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(tenantRepoProvider);
    if (repo == null) return const LoadingScene();
    ref.watch(memberProvider);
    final today = _todayOf(ref);
    final range = _range(today);
    final startYmd = formatYmd(range.start);
    final endYmd = formatYmd(range.end);
    final membersAsync = ref.watch(membersProvider);
    final allMembers = membersAsync.value ?? [];
    final projectList = ref.watch(allProjectsProvider).value ?? [];
    final categoriesByProject =
        ref.watch(adminCategoriesByProjectProvider).value ?? const {};
    final entriesAsync = ref.watch(
      tenantEntriesRangeProvider((start: startYmd, end: endYmd)),
    );
    final rawEntries = entriesAsync.value;
    // Not in yet is not "none yet": no empty report before the rows land.
    final fetching =
        (entriesAsync.isLoading && !entriesAsync.hasValue) ||
        (membersAsync.isLoading && !membersAsync.hasValue);
    final book = ref.watch(rateBookProvider);
    // A failed rates read says so and keeps the money columns (blank),
    // rather than looking like nobody has a rate.
    final ratesFailed = ref.watch(memberRatesProvider).hasError;
    final currency = ref.watch(workspaceCurrencyProvider);
    // Identity of provider lists / RateBook: a new snapshot is a new list.
    // Do not key on a freshly filtered copy — that busts the cache every build.
    final builtKey = (
      rawEntries,
      allMembers,
      book,
      ratesFailed,
      currency,
      _filter,
      _report,
      _totalsBy,
      startYmd,
      endYmd,
    );
    if (_builtKey != builtKey) {
      _builtKey = builtKey;
      _built = _buildSelectedReport(
        entries: _filter.entries(rawEntries ?? const []),
        memberList: _filter.members(allMembers),
        members: {for (final m in allMembers) m.uid: m},
        book: book,
        money: book.hasRates || ratesFailed,
        currency: currency,
        startYmd: startYmd,
        endYmd: endYmd,
      );
    }
    final (body, csv, file) = _built!;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
      children: [
        // 1. What to look at: one filter block, dates first.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in ReportPreset.values)
              FilterChip(
                key: ValueKey('report-${preset.name}'),
                label: Text(_reportPresetLabel(preset)),
                selected: _preset == preset,
                onSelected: (_) => _applyPreset(preset),
              ),
            FilterChip(
              key: const ValueKey('report-custom'),
              label: const Text(Copy.reportChooseDates),
              selected: _preset == null,
              onSelected: (_) => setState(() => _preset = null),
            ),
          ],
        ),
        if (_preset == null) ...[
          const SizedBox(height: 12),
          FieldRow(
            children: [
              _DatePickField(
                key: const ValueKey('report-start'),
                label: Copy.reportStart,
                value: range.start,
                today: today,
                onPick: (d) => _setBound(isStart: true, day: d),
              ),
              _DatePickField(
                key: const ValueKey('report-end'),
                label: Copy.reportEnd,
                value: range.end,
                today: today,
                onPick: (d) => _setBound(isStart: false, day: d),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        _ReportFilters(
          filter: _filter,
          members: allMembers,
          projects: projectList,
          categoriesByProject: categoriesByProject,
          onChanged: (f) => setState(() => _filter = f),
        ),
        const SizedBox(height: 20),
        // 2. Which report: one choice, one report on screen.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in _Report.values)
              ChoiceChip(
                key: ValueKey('report-pick-${r.name}'),
                label: _EmojiLabel(r),
                selected: _report == r,
                onSelected: (_) => setState(() => _report = r),
              ),
          ],
        ),
        const SizedBox(height: 20),
        // 3. The report, with its single Download in the same place.
        _ReportHeader(
          report: _report,
          onDownload: switch (csv) {
            final c? => () => _download(
              c,
              reportCsvFilename(file, startYmd, endYmd),
            ),
            null => null,
          },
        ),
        const SizedBox(height: 12),
        if (ratesFailed) ...[
          Text(
            Copy.ratesReadFailed,
            key: const ValueKey('report-rates-error'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 8),
        ],
        KeyedSubtree(
          key: const ValueKey('report-results'),
          child: fetching ? const InlineSpinner() : body,
        ),
        const SizedBox(height: 12),
        Text(
          Copy.reportDisclaimer,
          key: const ValueKey('report-disclaimer'),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 40),
        // 4. Secondary: the raw export and asking for something new.
        const Divider(),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              key: const ValueKey('export-csv'),
              onPressed: _exporting
                  ? null
                  : () => _export(
                      tenantId: repo.tenantId,
                      startYmd: startYmd,
                      endYmd: endYmd,
                    ),
              icon: const Icon(Icons.file_download_outlined, size: 18),
              label: const Text(Copy.exportTheseEntries),
            ),
            TextButton.icon(
              key: const ValueKey('suggestion-box'),
              onPressed: () => _openSuggestionBox(repo.tenantId),
              icon: const Icon(Icons.inbox_outlined, size: 18),
              label: const Text(Copy.suggestionBox),
            ),
          ],
        ),
        ...adminFavouritesScrollTrail(context),
      ],
    );
  }

  /// Chosen report plus its CSV. Only the selected report is built.
  (Widget body, String? csv, String file) _buildSelectedReport({
    required List<TimeEntry> entries,
    required List<TenantMember> memberList,
    required Map<String, TenantMember> members,
    required RateBook book,
    required bool money,
    required String? currency,
    required String startYmd,
    required String endYmd,
  }) {
    final symbol = currencySymbol(currency);
    String workerLabel(String uid) {
      final email = members[uid]?.email;
      if (email == null || email.isEmpty) return uid;
      return email;
    }

    return switch (_report) {
      _Report.totals => () {
        // Keyed by id so equal names stay apart.
        final rows = switch (_totalsBy) {
          _TotalsBy.project => totalsReport(
            entries,
            book,
            keyOf: (e) => e.projectId,
            labelOf: (e) => e.projectName,
            billableOf: (e) => book.isBillable(e.projectId),
          ),
          _TotalsBy.person => totalsReport(
            entries,
            book,
            keyOf: (e) => e.uid,
            labelOf: (e) => workerLabel(e.uid),
          ),
          _TotalsBy.category => totalsReport(
            entries,
            book,
            keyOf: (e) => '${e.projectId}\u0000${e.categoryId}',
            labelOf: (e) => '${e.projectName} / ${e.categoryName}',
          ),
        };
        final header = switch (_totalsBy) {
          _TotalsBy.project => 'project',
          _TotalsBy.person => 'worker',
          _TotalsBy.category => 'category',
        };
        return (
          _Totals(
            by: _totalsBy,
            rows: rows,
            money: money,
            symbol: symbol,
            onBy: (b) => setState(() => _totalsBy = b),
          ),
          rows.isEmpty ? null : totalsCsv(header, rows, currency: currency),
          'hours_by_${_totalsBy == _TotalsBy.person ? 'worker' : header}',
        );
      }(),
      _Report.personProject => () {
        final people = personProjectReport(entries, workerLabel, book: book);
        return (
          _PersonProject(
            people: people,
            book: book,
            money: money,
            symbol: symbol,
          ),
          people.isEmpty
              ? null
              : personProjectCsv(people, book: book, currency: currency),
          'person_by_project',
        );
      }(),
      _Report.weekly => () {
        final weekly = weeklyReport(
          entries,
          workerLabel,
          start: startYmd,
          end: endYmd,
          book: book,
        );
        return (
          _Weekly(report: weekly, money: money, symbol: symbol),
          weekly.rows.isEmpty ? null : weeklyCsv(weekly, currency: currency),
          'weekly_hours',
        );
      }(),
      _Report.expected => () {
        final rows = expectedVsActual(
          entries: entries,
          members: memberList,
          start: startYmd,
          end: endYmd,
          book: book,
        );
        return (
          _Expected(rows: rows, money: money, symbol: symbol),
          rows.isEmpty ? null : expectedCsv(rows, currency: currency),
          'expected_vs_actual',
        );
      }(),
      _Report.shortDays => () {
        final rows = shortDayRows(
          entries: entries,
          members: memberList,
          start: startYmd,
          end: endYmd,
        );
        return (
          _ShortDays(rows: rows),
          rows.isEmpty ? null : shortDaysCsv(rows),
          'short_days',
        );
      }(),
    };
  }
}

enum _Report {
  totals(Copy.reportTotals, '🧮'),
  weekly(Copy.weeklyHours, '📅'),
  personProject(Copy.personByProject, '🗂️'),
  expected(Copy.expectedVsActual, '⚖️'),
  shortDays(Copy.shortDays, '⏳');

  const _Report(this.label, this.emoji);
  final String label;

  /// Decorative only: kept out of semantics, CSV names and headers.
  final String emoji;
}

/// Emoji then label; screen readers hear the label alone.
class _EmojiLabel extends StatelessWidget {
  const _EmojiLabel(this.report, {this.style});
  final _Report report;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ExcludeSemantics(child: Text('${report.emoji} ', style: style)),
      Flexible(child: Text(report.label, style: style)),
    ],
  );
}

enum _TotalsBy { project, person, category }

/// Hours totals with the grouping as a small switch above the list.
class _Totals extends StatelessWidget {
  const _Totals({
    required this.by,
    required this.rows,
    required this.money,
    this.symbol,
    required this.onBy,
  });
  final _TotalsBy by;
  final List<TotalsRow> rows;
  final bool money;
  final String? symbol;
  final ValueChanged<_TotalsBy> onBy;

  @override
  Widget build(BuildContext context) {
    final sorted = rows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<_TotalsBy>(
          key: const ValueKey('report-totals-by'),
          showSelectedIcon: false,
          style: sectionButtonStyle(context),
          segments: const [
            ButtonSegment(
              value: _TotalsBy.project,
              label: Text(Copy.reportByProject),
            ),
            ButtonSegment(
              value: _TotalsBy.person,
              label: Text(Copy.reportWorker),
            ),
            ButtonSegment(
              value: _TotalsBy.category,
              label: Text(Copy.reportByCategory),
            ),
          ],
          selected: {by},
          onSelectionChanged: (s) => onBy(s.first),
        ),
        const SizedBox(height: 12),
        if (sorted.isEmpty)
          _noneYet(context)
        else
          Table(
            key: const ValueKey('report-totals'),
            columnWidths: const {0: FlexColumnWidth()},
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: [
              if (money)
                TableRow(
                  children: [
                    const SizedBox.shrink(),
                    _cell(Copy.reportTotal, bold: true),
                    _cell(Copy.reportBilling, bold: true),
                    _cell(Copy.reportPay, bold: true),
                  ],
                ),
              for (final e in sorted)
                TableRow(
                  children: [
                    _cell(
                      e.billable == true
                          ? '${e.label} ·  ${Copy.billable}'
                          : e.label,
                    ),
                    _cell(formatDurationMinutes(e.minutes)),
                    if (money) ..._moneyCells(e.amounts, symbol: symbol),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}

/// Report title with its one Download, always in the same spot.
class _ReportHeader extends StatelessWidget {
  const _ReportHeader({required this.report, required this.onDownload});
  final _Report report;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: _EmojiLabel(
              report,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('report-download'),
          onPressed: onDownload,
          icon: const Icon(Icons.file_download_outlined, size: 18),
          label: const Text(Copy.downloadReportCsv),
        ),
      ],
    );
  }
}

class _SuggestionBoxDialog extends ConsumerStatefulWidget {
  const _SuggestionBoxDialog({required this.tenantId});
  final String tenantId;

  @override
  ConsumerState<_SuggestionBoxDialog> createState() =>
      _SuggestionBoxDialogState();
}

class _SuggestionBoxDialogState extends ConsumerState<_SuggestionBoxDialog> {
  final _text = TextEditingController();
  var _sending = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final description = _text.text.trim();
    if (description.isEmpty) {
      setState(() => _error = Copy.suggestionBoxRequired);
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ref
          .read(functionsApiProvider)
          .submitReportRequest(
            tenantId: widget.tenantId,
            description: description,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = publicError(e);
        _sending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return CalmAlert(
      key: const ValueKey('suggestion-box-dialog'),
      title: Copy.suggestionBox,
      body: Copy.suggestionBoxBody,
      below: SizedBox(
        width: 460,
        child: TextField(
          key: const ValueKey('suggestion-box-field'),
          controller: _text,
          autofocus: true,
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
          enabled: !_sending,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: InputDecoration(
            labelText: Copy.suggestionBoxLabel,
            hintText: Copy.suggestionBoxHint,
            alignLabelWithHint: true,
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('suggestion-box-cancel'),
          onPressed: _sending ? null : () => Navigator.pop(context, false),
          child: const Text(Copy.suggestionBoxCancel),
        ),
        FilledButton(
          key: const ValueKey('suggestion-box-submit'),
          onPressed: _sending ? null : _submit,
          child: const Text(Copy.suggestionBoxSubmit),
        ),
      ],
    );
  }
}

class _ShortDays extends StatelessWidget {
  const _ShortDays({required this.rows});
  final List<ShortDay> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text(
        Copy.noShortDays,
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.2),
        1: FixedColumnWidth(120),
        2: FlexColumnWidth(1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final r in rows)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6, right: 12),
                child: Text(r.email, overflow: TextOverflow.ellipsis),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6, right: 12),
                child: Text(r.ymd),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${formatDurationMinutes(r.logged)} / ${formatDurationMinutes(r.expected)}',
                ),
              ),
            ],
          ),
      ],
    );
  }
}

const _figures = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

Widget _cell(String text, {bool bold = false, TextAlign? align}) => Padding(
  padding: const EdgeInsets.only(bottom: 6, right: 12),
  child: Text(
    text,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: bold ? _figures.copyWith(fontWeight: FontWeight.w600) : _figures,
  ),
);

Widget _noneYet(BuildContext context) =>
    Text(Copy.noneYet, style: Theme.of(context).textTheme.bodySmall);

/// Person, then each project with its categories indented beneath.
class _PersonProject extends StatelessWidget {
  const _PersonProject({
    required this.people,
    required this.book,
    required this.money,
    this.symbol,
  });
  final List<PersonProjectHours> people;
  final RateBook book;
  final bool money;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) return _noneYet(context);
    final rows = <TableRow>[];
    for (final p in people) {
      rows.add(
        TableRow(
          children: [
            _cell(p.label, bold: true),
            _cell(formatDurationMinutes(p.minutes), bold: true),
            if (money)
              ..._moneyCells(
                book.amounts(p.entries),
                bold: true,
                symbol: symbol,
              ),
          ],
        ),
      );
      for (final proj in p.projects.values) {
        rows.add(
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: _cell(
                  proj.billable
                      ? '${proj.name} ·  ${Copy.billable}'
                      : proj.name,
                ),
              ),
              _cell(formatDurationMinutes(proj.minutes)),
              if (money)
                ..._moneyCells(book.amounts(proj.entries), symbol: symbol),
            ],
          ),
        );
        for (final c in proj.categories.values) {
          rows.add(
            TableRow(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 32),
                  child: _cell(c.name),
                ),
                _cell(formatDurationMinutes(c.minutes)),
                if (money)
                  ..._moneyCells(book.amounts(c.entries), symbol: symbol),
              ],
            ),
          );
        }
      }
    }
    return Table(
      key: const ValueKey('report-person-project'),
      columnWidths: const {0: FlexColumnWidth()},
      defaultColumnWidth: const IntrinsicColumnWidth(),
      children: rows,
    );
  }
}

/// People down, ISO weeks across. Scrolls sideways on a narrow screen.
class _Weekly extends StatelessWidget {
  const _Weekly({required this.report, required this.money, this.symbol});
  final ({List<DateTime> weeks, List<WeeklyRow> rows}) report;
  final bool money;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    if (report.rows.isEmpty) return _noneYet(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        key: const ValueKey('report-weekly'),
        defaultColumnWidth: const IntrinsicColumnWidth(),
        children: [
          TableRow(
            children: [
              _cell(Copy.reportWorker, bold: true),
              for (final w in report.weeks) _cell(isoWeekLabel(w), bold: true),
              _cell(Copy.reportTotal, bold: true),
              if (money) ...[
                _cell(Copy.reportBilling, bold: true),
                _cell(Copy.reportPay, bold: true),
              ],
            ],
          ),
          for (final r in report.rows)
            TableRow(
              children: [
                _cell(r.label),
                for (final m in r.weeks) _cell(formatDurationMinutes(m)),
                _cell(formatDurationMinutes(r.total), bold: true),
                if (money) ..._moneyCells(r.amounts, symbol: symbol),
              ],
            ),
        ],
      ),
    );
  }
}

/// Expected, actual and the difference (minus is a shortfall).
class _Expected extends StatelessWidget {
  const _Expected({required this.rows, required this.money, this.symbol});
  final List<ExpectedRow> rows;
  final bool money;
  final String? symbol;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _noneYet(context);
    String signed(int m) => m < 0
        ? '-${formatDurationMinutes(-m)}'
        : '+${formatDurationMinutes(m)}';
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        key: const ValueKey('report-expected'),
        defaultColumnWidth: const IntrinsicColumnWidth(),
        children: [
          TableRow(
            children: [
              _cell(Copy.reportWorker, bold: true),
              _cell(Copy.reportExpected, bold: true),
              _cell(Copy.reportActual, bold: true),
              _cell(Copy.reportDifference, bold: true),
              if (money) ...[
                _cell(Copy.reportBilling, bold: true),
                _cell(Copy.reportPay, bold: true),
              ],
            ],
          ),
          for (final r in rows)
            TableRow(
              children: [
                _cell(r.label),
                _cell(formatDurationMinutes(r.expected)),
                _cell(formatDurationMinutes(r.actual)),
                _cell(signed(r.actual - r.expected)),
                if (money) ..._moneyCells(r.amounts, symbol: symbol),
              ],
            ),
        ],
      ),
    );
  }
}

/// Person, project and category filters. Picking a project narrows the
/// category list to that project and drops a category from elsewhere.
class _ReportFilters extends StatelessWidget {
  const _ReportFilters({
    required this.filter,
    required this.members,
    required this.projects,
    required this.categoriesByProject,
    required this.onChanged,
  });

  final ReportFilter filter;
  final List<TenantMember> members;
  final List<Project> projects;
  final Map<String, List<TaskCategory>> categoriesByProject;
  final ValueChanged<ReportFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final categories = [
      for (final p in projects)
        if (filter.projectId == null || filter.projectId == p.id)
          for (final c in categoriesByProject[p.id] ?? const <TaskCategory>[])
            (
              id: c.id,
              label: filter.projectId == null
                  ? '${p.name} / ${c.name}'
                  : c.name,
            ),
    ];
    Widget select(
      String key,
      String allLabel,
      String? value,
      List<({String id, String label})> options,
      ValueChanged<String?> pick,
    ) => CappedField(
      width: FieldWidth.name,
      child: DropdownButton<String?>(
        key: ValueKey(key),
        isExpanded: true,
        value: options.any((o) => o.id == value) ? value : null,
        items: [
          DropdownMenuItem(value: null, child: Text(allLabel)),
          // Unique values only: a dropdown refuses duplicates.
          for (final o in {for (final o in options) o.id: o}.values)
            DropdownMenuItem(
              value: o.id,
              child: Text(o.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: pick,
      ),
    );
    return FieldRow(
      children: [
        select('report-filter-person', Copy.reportEveryone, filter.uid, [
          for (final m in members) (id: m.uid, label: m.email),
        ], (v) => onChanged(filter.copyWith(uid: () => v))),
        select(
          'report-filter-project',
          Copy.reportAllProjects,
          filter.projectId,
          [for (final p in projects) (id: p.id, label: p.name)],
          (v) {
            final keep =
                v == null ||
                (categoriesByProject[v] ?? const <TaskCategory>[]).any(
                  (c) => c.id == filter.categoryId,
                );
            onChanged(
              filter.copyWith(
                projectId: () => v,
                categoryId: keep ? null : () => null,
              ),
            );
          },
        ),
        select(
          'report-filter-category',
          Copy.reportAllCategories,
          filter.categoryId,
          categories,
          (v) => onChanged(filter.copyWith(categoryId: () => v)),
        ),
      ],
    );
  }
}

/// Billing and pay cells with the workspace symbol ($1,234.50, or plain
/// before a currency is set); blank when nothing is known.
List<Widget> _moneyCells(Amounts a, {bool bold = false, String? symbol}) => [
  for (final c in [a.bill, a.pay])
    _cell(
      c == null ? '' : formatMoneyIn(c, symbol),
      bold: bold,
      align: TextAlign.end,
    ),
];
