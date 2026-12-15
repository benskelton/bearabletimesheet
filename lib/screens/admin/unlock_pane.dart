part of '../admin_screen.dart';

class _UnlockPane extends ConsumerStatefulWidget {
  const _UnlockPane();

  @override
  ConsumerState<_UnlockPane> createState() => _UnlockPaneState();
}

class _UnlockPaneState extends ConsumerState<_UnlockPane> {
  String? _uid;
  DateTime? _workDate;
  var _busy = false;

  Future<void> _unlock({
    required String tenantId,
    required String uid,
    required DateTime workDate,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await runWithToast(context, () async {
        await ref
            .read(functionsApiProvider)
            .unlockDay(
              tenantId: tenantId,
              workerUid: uid,
              workDate: formatYmd(workDate),
            );
      }, success: Copy.dayUnlocked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(tenantRepoProvider);
    if (repo == null) return const LoadingScene();
    final today = calendarToday(
      ref.watch(memberProvider).value?.timezone ?? browserTimeZone(),
    );
    final workDate = _workDate ?? addDays(today, -1);
    final memberList = ref.watch(membersProvider).value ?? [];
    final members = {for (final m in memberList) m.uid: m};
    final auditAsync = ref.watch(unlockAuditProvider);
    final audit = auditAsync.value ?? [];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
      children: [
        Text(Copy.unlockCaption, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        FieldRow(
          children: [
            CappedField(
              width: FieldWidth.email,
              child: DropdownButton<String>(
                value: _uid,
                hint: const Text(Copy.worker),
                isExpanded: true,
                items: [
                  for (final m in memberList)
                    DropdownMenuItem(value: m.uid, child: Text(m.email)),
                ],
                onChanged: (v) => setState(() => _uid = v),
              ),
            ),
            _DatePickField(
              key: const ValueKey('unlock-date'),
              label: Copy.workDate,
              value: workDate,
              today: today,
              onPick: (d) => setState(() => _workDate = d),
            ),
            FilledButton(
              onPressed: switch (_uid) {
                final String uid when !_busy => () => _unlock(
                  tenantId: repo.tenantId,
                  uid: uid,
                  workDate: workDate,
                ),
                _ => null,
              },
              child: const Text(Copy.unlock),
            ),
          ],
        ),
        const SizedBox(height: 32),
        Text(Copy.audit, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (auditAsync.isLoading && !auditAsync.hasValue)
          const Align(alignment: Alignment.centerLeft, child: InlineSpinner())
        else if (audit.isEmpty)
          Text(Copy.quietLedger, style: Theme.of(context).textTheme.bodySmall)
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in audit)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    Copy.unlockAuditLine(
                      workDate: r.workDate,
                      worker: r.workerLabel(members),
                      actor: r.actorLabel(members),
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ...adminFavouritesScrollTrail(context),
      ],
    );
  }
}

String _reportPresetLabel(ReportPreset preset) => switch (preset) {
  ReportPreset.thisWeek => Copy.reportThisWeek,
  ReportPreset.lastWeek => Copy.reportLastWeek,
  ReportPreset.last7Days => Copy.reportLast7Days,
  ReportPreset.thisMonth => Copy.reportThisMonth,
};

class _DatePickField extends StatefulWidget {
  const _DatePickField({
    super.key,
    required this.label,
    required this.value,
    required this.today,
    required this.onPick,
  });

  final String label;
  final DateTime value;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  @override
  State<_DatePickField> createState() => _DatePickFieldState();
}

class _DatePickFieldState extends State<_DatePickField> {
  var _open = false;
  final _focusNode = FocusNode();
  // The calendar floats over the page rather than pushing the form down.
  final _portal = OverlayPortalController();
  final _link = LayerLink();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _setOpen(bool open) {
    if (_open == open) return;
    setState(() => _open = open);
    if (open) {
      _portal.show();
      _focusNode.requestFocus();
    } else {
      _portal.hide();
      _focusNode.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(widget.today);
    final initial = widget.value.isAfter(today) ? today : widget.value;
    return TapRegion(
      groupId: _link,
      onTapOutside: (_) {
        if (_open) _setOpen(false);
      },
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: (node, event) {
          if (!_open) return KeyEventResult.ignored;
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.escape) {
            _setOpen(false);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (_open) _setOpen(false);
            },
          },
          child: OverlayPortal(
            controller: _portal,
            overlayChildBuilder: (_) => CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomLeft,
              child: Align(
                alignment: Alignment.topLeft,
                child: TapRegion(
                  groupId: _link,
                  child: Material(
                    elevation: 4,
                    child: SizedBox(
                      width: 304,
                      height: 388,
                      child: CalendarDatePicker(
                        key: ValueKey(initial),
                        initialDate: initial,
                        firstDate: DateTime(2018),
                        lastDate: today,
                        currentDate: today,
                        onDateChanged: (d) {
                          widget.onPick(dateOnly(d));
                          _setOpen(false);
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            child: CompositedTransformTarget(
              link: _link,
              child: CappedField(
                width: FieldWidth.date,
                child: SizedBox(
                  width: FieldWidth.date,
                  child: InkWell(
                    onTap: () => _setOpen(!_open),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: widget.label,
                        suffixIcon: Icon(
                          _open ? Icons.expand_less : Icons.event_outlined,
                          size: 18,
                        ),
                      ),
                      child: Text(
                        _rateDayFormat.format(widget.value),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
