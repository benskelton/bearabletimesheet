import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/tz.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:bearabletimesheet/widgets/currency_picker.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearabletimesheet/paper_scaffold.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _name = TextEditingController();
  final _currencyFocus = FocusNode();

  /// Mandatory: rates and reports are labelled with it. No default, so
  /// nobody bills in dollars by accident.
  String? _currency;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final seeded = emulatorQuery('ws');
    if (seeded != null) {
      _name.text = seeded;
    }
    final seededCurrency = emulatorQuery('cur');
    if (isCurrencyCode(seededCurrency)) _currency = seededCurrency;
  }

  @override
  void dispose() {
    _name.dispose();
    _currencyFocus.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final currency = _currency;
    if (currency == null) {
      showPaperToast(
        context,
        message: Copy.currencyMissing,
        kind: PaperToastKind.warning,
        clear: true,
      );
      _currencyFocus.requestFocus();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(functionsApiProvider)
          .createWorkspace(
            name: _name.text.trim(),
            currency: currency,
            timezone: browserTimeZone(),
          );
      if (!mounted) return;
      showPaperToast(
        context,
        message: Copy.workspaceExists,
        kind: PaperToastKind.success,
      );
      ref.invalidate(sessionProvider);
      await ref.read(selectedTenantIdProvider.notifier).select(id);
      if (!mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = publicError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PaperScaffold(
      body: LayoutBuilder(
        builder: (context, viewport) {
          final keyboard = MediaQuery.viewInsetsOf(context).bottom;
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: viewport.maxHeight > keyboard
                    ? viewport.maxHeight - keyboard
                    : 0,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BearMark(),
                        const SizedBox(height: 24),
                        Text(
                          Copy.waitingInvite,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(color: Paper.mute),
                        ),
                        const SizedBox(height: 28),
                        FieldRow(
                          alignment: WrapAlignment.center,
                          children: [
                            CappedField(
                              width: FieldWidth.name,
                              child: TextField(
                                key: const ValueKey('workspace-name'),
                                controller: _name,
                                autofocus: true,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (!_busy) unawaited(_create());
                                },
                                decoration: const InputDecoration(
                                  labelText: Copy.workspaceName,
                                ),
                              ),
                            ),
                            CurrencyPicker(
                              key: const ValueKey('workspace-currency'),
                              value: _currency,
                              focusNode: _currencyFocus,
                              enabled: !_busy,
                              onSelected: (code) =>
                                  setState(() => _currency = code),
                            ),
                            SizedBox(
                              width: 168,
                              height: 44,
                              child: FilledButton(
                                key: const ValueKey('create-workspace'),
                                onPressed: _busy ? null : _create,
                                style: FilledButton.styleFrom(
                                  backgroundColor: Paper.chipFace,
                                  foregroundColor: Paper.ink,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: Text(
                                  Copy.createWorkspace,
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(color: Paper.ink),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_error case final error?) ...[
                          const SizedBox(height: 12),
                          Text(
                            error,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Paper.warning),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
