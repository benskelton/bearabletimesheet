part of '../admin_screen.dart';

/// Billing and pay rate fields in the workspace currency; the label carries
/// the symbol once one is set. Admin-only data.
class _RateFields extends ConsumerWidget {
  const _RateFields({
    required this.keyPrefix,
    required this.billing,
    required this.pay,
    this.enabled = true,
    this.trailing,
  });

  final String keyPrefix;
  final TextEditingController billing;
  final TextEditingController pay;
  final bool enabled;
  final Widget? trailing;

  static final _rateInputFormatter = FilteringTextInputFormatter.allow(
    RegExp(r'[0-9.,]'),
  );

  Widget _field(String key, String label, TextEditingController c) =>
      CappedField(
        width: FieldWidth.rate,
        child: TextField(
          key: ValueKey('$keyPrefix-$key'),
          controller: c,
          enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [_rateInputFormatter],
          // Always floated, so empty rate fields match the filled weekday
          // fields beside them in height and label position.
          decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final symbol = ref.watch(workspaceCurrencySymbolProvider);
    return FieldRow(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _field('billing', Copy.billingRateIn(symbol), billing),
        _field('pay', Copy.payRateIn(symbol), pay),
        ?trailing,
        Text(
          Copy.ratesCaption,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Paper.mute),
        ),
      ],
    );
  }
}

/// Both fields parsed to cents, or null with a warning toast when either
/// is not a sensible rate.
({int? billing, int? pay})? _readRates(
  BuildContext context,
  TextEditingController billing,
  TextEditingController pay,
) {
  final b = parseRateInput(billing.text);
  final p = parseRateInput(pay.text);
  if (b.error != null || p.error != null) {
    showPaperToast(
      context,
      message: Copy.rateInvalid,
      kind: PaperToastKind.warning,
    );
    return null;
  }
  return (billing: b.cents, pay: p.cents);
}

/// A member's rates, effective-dated, with a Save. Admin-only data.
///
/// The fields show the rate in force on the From date and are only reseeded
/// while untouched, so a stream update never clobbers an edit.
class _MemberRatesRow extends ConsumerStatefulWidget {
  const _MemberRatesRow({required this.uid, required this.tenantId});
  final String uid;
  final String tenantId;

  @override
  ConsumerState<_MemberRatesRow> createState() => _MemberRatesRowState();
}

final _rateDayFormat = DateFormat('d MMM y');
final _rateShortDayFormat = DateFormat('d MMM');

String _rateDay(String ymd) => _rateDayFormat.format(parseYmd(ymd));

class _MemberRatesRowState extends ConsumerState<_MemberRatesRow> {
  final _billing = TextEditingController();
  final _pay = TextEditingController();
  DateTime? _from;
  RateEntry? _seededEntry;
  var _seeded = false;
  ({String b, String p}) _seededText = (b: '', p: '');
  var _historyOpen = false;
  String? _editingFrom;
  final _busyKeys = <String>{};

  @override
  void initState() {
    super.initState();
    _seedForCurrent();
  }

  @override
  void didUpdateWidget(covariant _MemberRatesRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _seeded = false;
      _seededEntry = null;
      _seedForCurrent();
    }
  }

  @override
  void dispose() {
    _billing.dispose();
    _pay.dispose();
    super.dispose();
  }

  /// Today in the admin's zone. Build watches the zone so a change shows at
  /// once; callbacks read it (never watch outside build).
  DateTime _today({bool watch = false}) => calendarToday(
    (watch ? ref.watch(memberProvider) : ref.read(memberProvider))
            .value
            ?.timezone ??
        browserTimeZone(),
  );

  bool get _untouched =>
      _billing.text == _seededText.b && _pay.text == _seededText.p;

  void _seed(RateEntry? entry) {
    if (_seeded && entry == _seededEntry) return;
    if (_seeded && !_untouched) return;
    _seeded = true;
    _seededEntry = entry;
    _seededText = (
      b: rateFieldText(entry?.billingRateCents),
      p: rateFieldText(entry?.payRateCents),
    );
    _billing.text = _seededText.b;
    _pay.text = _seededText.p;
  }

  void _seedForCurrent() {
    final async = ref.read(memberRatesProvider);
    if (!async.hasValue || async.hasError) return;
    final rates = async.value?[widget.uid] ?? MemberRates.none;
    final from = _from ?? _today();
    _seed(rates.on(formatYmd(from)));
  }

  Future<void> _save(String fromYmd) async {
    final rates = _readRates(context, _billing, _pay);
    if (rates == null) return;
    final today = formatYmd(_today());
    await runWhileBusyKey(
      context,
      busy: _busyKeys,
      key: 'save',
      setState: setState,
      mounted: () => mounted,
      action: () async {
        await ref
            .read(functionsApiProvider)
            .setMemberRates(
              tenantId: widget.tenantId,
              uid: widget.uid,
              from: fromYmd,
              billingRateCents: rates.billing,
              payRateCents: rates.pay,
            );
        if (mounted) {
          // The saved values are the new baseline.
          _seededText = (b: _billing.text, p: _pay.text);
          showPaperToast(
            context,
            message: fromYmd.compareTo(today) < 0
                ? Copy.rateSavedBackdated(_toastDay(fromYmd, today))
                : Copy.ratesSaved,
            kind: PaperToastKind.success,
          );
        }
      },
    );
  }

  static String _toastDay(String ymd, String today) =>
      (ymd.substring(0, 4) == today.substring(0, 4)
              ? _rateShortDayFormat
              : _rateDayFormat)
          .format(parseYmd(ymd));

  Future<void> _delete(String fromYmd) => runWhileBusyKey(
    context,
    busy: _busyKeys,
    key: 'row-$fromYmd',
    setState: setState,
    mounted: () => mounted,
    action: () async {
      await ref
          .read(functionsApiProvider)
          .deleteMemberRate(
            tenantId: widget.tenantId,
            uid: widget.uid,
            from: fromYmd,
          );
      if (mounted) {
        showPaperToast(
          context,
          message: Copy.rateDeleted,
          kind: PaperToastKind.success,
        );
      }
    },
  );

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<Map<String, MemberRates>>>(
      memberRatesProvider,
      (_, _) => _seedForCurrent(),
    );
    ref.listen<AsyncValue<TenantMember?>>(memberProvider, (_, _) {
      if (_from == null) _seedForCurrent();
    });
    final async = ref.watch(memberRatesProvider);
    final loaded = async.hasValue && !async.hasError;
    final rates = async.value?[widget.uid] ?? MemberRates.none;
    final today = _today(watch: true);
    final from = _from ?? today;
    final fromYmd = formatYmd(from);
    final busy = _busyKeys.isNotEmpty;
    final theme = Theme.of(context);
    final rows = rateRows(rates, _rateDay);
    final gap = rateGapLabel(rates, _rateDay);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _RateFields(
          keyPrefix: 'rates-${widget.uid}',
          billing: _billing,
          pay: _pay,
          enabled: loaded && !busy,
          trailing: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _DatePickField(
                key: ValueKey('rates-${widget.uid}-from'),
                label: Copy.rateFrom,
                value: from,
                today: today,
                onPick: (d) => setState(() {
                  _from = d;
                  _seedForCurrent();
                }),
              ),
              OutlinedButton(
                key: ValueKey('rates-save-${widget.uid}'),
                onPressed: loaded && !busy ? () => _save(fromYmd) : null,
                child: const Text(Copy.save),
              ),
            ],
          ),
        ),
        if (async.hasError)
          Text(
            Copy.ratesReadFailed,
            key: ValueKey('rates-error-${widget.uid}'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          )
        else if (!loaded)
          InlineSpinner(key: ValueKey('rates-loading-${widget.uid}')),
        if (loaded && rows.isNotEmpty)
          TextButton(
            key: ValueKey('rates-history-${widget.uid}'),
            onPressed: () => setState(() => _historyOpen = !_historyOpen),
            child: Text(
              _historyOpen ? Copy.hideEarlierRates : Copy.earlierRates,
            ),
          ),
        if (loaded && _historyOpen) ...[
          for (final r in rows)
            _RateHistoryRow(
              key: ValueKey('rate-row-${widget.uid}-${r.entry.from}'),
              keyPrefix: 'rate-row-${widget.uid}-${r.entry.from}',
              row: r,
              editing: _editingFrom == r.entry.from,
              enabled: !busy,
              onEdit: () => setState(() => _editingFrom = r.entry.from),
              onCancel: () => setState(() => _editingFrom = null),
              onDelete: () => _delete(r.entry.from),
              onSave: (b, p) => _saveRow(r.entry.from, b, p),
            ),
          if (gap != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '$gap · ${Copy.noRates}',
                key: ValueKey('rate-gap-${widget.uid}'),
                style: theme.textTheme.bodySmall?.copyWith(color: Paper.mute),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _saveRow(
    String fromYmd,
    TextEditingController b,
    TextEditingController p,
  ) async {
    final rates = _readRates(context, b, p);
    if (rates == null) return;
    await runWhileBusyKey(
      context,
      busy: _busyKeys,
      key: 'row-$fromYmd',
      setState: setState,
      mounted: () => mounted,
      action: () async {
        await ref
            .read(functionsApiProvider)
            .setMemberRates(
              tenantId: widget.tenantId,
              uid: widget.uid,
              from: fromYmd,
              billingRateCents: rates.billing,
              payRateCents: rates.pay,
            );
        if (mounted) {
          setState(() => _editingFrom = null);
          showPaperToast(
            context,
            message: Copy.ratesSaved,
            kind: PaperToastKind.success,
          );
        }
      },
    );
  }
}

/// One stretch of rate history: label and amounts, or inline fields.
class _RateHistoryRow extends ConsumerStatefulWidget {
  const _RateHistoryRow({
    super.key,
    required this.keyPrefix,
    required this.row,
    required this.editing,
    required this.enabled,
    required this.onEdit,
    required this.onCancel,
    required this.onDelete,
    required this.onSave,
  });

  final String keyPrefix;
  final RateRow row;
  final bool editing;
  final bool enabled;
  final VoidCallback onEdit;
  final VoidCallback onCancel;
  final VoidCallback onDelete;
  final void Function(TextEditingController b, TextEditingController p) onSave;

  @override
  ConsumerState<_RateHistoryRow> createState() => _RateHistoryRowState();
}

class _RateHistoryRowState extends ConsumerState<_RateHistoryRow> {
  late final _b = TextEditingController(
    text: rateFieldText(widget.row.entry.billingRateCents),
  );
  late final _p = TextEditingController(
    text: rateFieldText(widget.row.entry.payRateCents),
  );

  @override
  void didUpdateWidget(_RateHistoryRow old) {
    super.didUpdateWidget(old);
    // Reseed when the row opens for editing, never mid-edit.
    if (widget.editing && !old.editing) {
      _b.text = rateFieldText(widget.row.entry.billingRateCents);
      _p.text = rateFieldText(widget.row.entry.payRateCents);
    }
  }

  @override
  void dispose() {
    _b.dispose();
    _p.dispose();
    super.dispose();
  }

  static String _amount(int? cents, String? symbol) =>
      cents == null ? Copy.rateNotSet : formatRateIn(cents, symbol);

  @override
  Widget build(BuildContext context) {
    final symbol = ref.watch(workspaceCurrencySymbolProvider);
    final e = widget.row.entry;
    final style = Theme.of(context).textTheme.bodyMedium;
    if (widget.editing) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.row.label, style: style),
            _RateFields(
              keyPrefix: widget.keyPrefix,
              billing: _b,
              pay: _p,
              enabled: widget.enabled,
              trailing: Wrap(
                spacing: 4,
                children: [
                  OutlinedButton(
                    key: ValueKey('${widget.keyPrefix}-save'),
                    onPressed: widget.enabled
                        ? () => widget.onSave(_b, _p)
                        : null,
                    child: const Text(Copy.save),
                  ),
                  TextButton(
                    onPressed: widget.onCancel,
                    child: const Text(Copy.cancel),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Text(
          '${widget.row.label} · ${Copy.reportBilling} '
          '${_amount(e.billingRateCents, symbol)} · ${Copy.reportPay} '
          '${_amount(e.payRateCents, symbol)}',
          style: style,
        ),
        TextButton(
          key: ValueKey('${widget.keyPrefix}-edit'),
          onPressed: widget.enabled ? widget.onEdit : null,
          child: const Text(Copy.editRate),
        ),
        TextButton(
          key: ValueKey('${widget.keyPrefix}-delete'),
          onPressed: widget.enabled ? widget.onDelete : null,
          child: const Text(Copy.deleteRate),
        ),
      ],
    );
  }
}
