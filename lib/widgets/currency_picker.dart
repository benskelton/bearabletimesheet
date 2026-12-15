import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/widgets/capped_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The selected workspace's currency code, or null until one is set (older
/// workspaces) or while the tenant doc loads.
final workspaceCurrencyProvider = Provider<String?>((ref) {
  return ref.watch(workspaceBrandingProvider).value?.currency;
});

/// Symbol for the selected workspace: '$' for USD, null when unset.
final workspaceCurrencySymbolProvider = Provider<String?>((ref) {
  return currencySymbol(ref.watch(workspaceCurrencyProvider));
});

/// Searchable ISO 4217 picker: type 'peso' or 'PHP' to narrow the list.
class CurrencyPicker extends StatelessWidget {
  const CurrencyPicker({
    super.key,
    required this.value,
    required this.onSelected,
    this.focusNode,
    this.enabled = true,
    this.errorText,
  });

  final String? value;
  final ValueChanged<String?> onSelected;
  final FocusNode? focusNode;
  final bool enabled;
  final String? errorText;

  @override
  Widget build(BuildContext context) => DropdownMenu<String>(
    initialSelection: value,
    focusNode: focusNode,
    enabled: enabled,
    width: FieldWidth.name,
    menuHeight: 320,
    enableFilter: true,
    requestFocusOnTap: true,
    label: const Text(Copy.currency),
    errorText: errorText,
    dropdownMenuEntries: [
      for (final c in kCurrencies)
        DropdownMenuEntry(value: c.code, label: currencyLabel(c)),
    ],
    onSelected: onSelected,
  );
}
