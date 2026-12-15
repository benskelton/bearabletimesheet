part of '../admin_screen.dart';

/// Workspace currency, top of People, for older workspaces only (made before
/// currency was asked at creation, or opened via create_tenant). Shown while
/// the currency is unset; once saved it is gone for good. Rules refuse any
/// later change, so there is nothing here to change it with.
class _WorkspaceCurrency extends ConsumerStatefulWidget {
  const _WorkspaceCurrency();

  @override
  ConsumerState<_WorkspaceCurrency> createState() => _WorkspaceCurrencyState();
}

class _WorkspaceCurrencyState extends ConsumerState<_WorkspaceCurrency> {
  String? _picked;
  var _busy = false;

  Future<void> _save() async {
    final code = _picked;
    final repo = ref.read(tenantRepoProvider);
    if (repo == null || _busy) return;
    if (code == null) {
      showPaperToast(
        context,
        message: Copy.currencyMissing,
        kind: PaperToastKind.warning,
      );
      return;
    }
    final currency = currencyFor(code);
    final ok = await confirmCalm(
      context,
      message: Copy.currencyConfirm(
        currency == null ? code : currencyLabel(currency),
      ),
      confirmLabel: Copy.currencyConfirmButton,
      confirmKey: const ValueKey('workspace-currency-confirm'),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await repo.setCurrencyOnce(code);
      if (!mounted) return;
      showPaperToast(
        context,
        message: Copy.currencySaved,
        kind: PaperToastKind.success,
      );
    } catch (e) {
      if (!mounted) return;
      showPaperToast(
        context,
        message: publicError(e),
        kind: PaperToastKind.warning,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branding = ref.watch(workspaceBrandingProvider);
    // Say nothing until the tenant doc answers, so the card never flashes.
    // Once a currency is set there is nothing to say at all.
    if (!branding.hasValue || branding.value?.currency != null) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Material(
        key: const ValueKey('currency-needed'),
        color: Paper.chipFace,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Copy.currencyNeededTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: Paper.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                Copy.currencyNeededBody,
                style: theme.textTheme.bodyMedium?.copyWith(color: Paper.mute),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  CurrencyPicker(
                    key: const ValueKey('workspace-currency-picker'),
                    value: _picked,
                    enabled: !_busy,
                    onSelected: (code) => setState(() => _picked = code),
                  ),
                  FilledButton(
                    key: const ValueKey('workspace-currency-save'),
                    onPressed: _busy ? null : _save,
                    child: const Text(Copy.currencySave),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
