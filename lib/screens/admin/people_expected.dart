part of '../admin_screen.dart';

class _ExpectedHoursRow extends StatelessWidget {
  const _ExpectedHoursRow({
    super.key,
    required this.minutes,
    required this.keyPrefix,
    this.onSave,
    this.enabled = true,
  });

  final Map<String, int> minutes;
  final String keyPrefix;
  final Future<void> Function()? onSave;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final d in kWeekdays)
          SizedBox(
            width: 40,
            child: TextFormField(
              key: ValueKey('$keyPrefix-$d'),
              initialValue: formatExpectedHours(minutes[d] ?? 0),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.next,
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
                label: Text(
                  Copy.weekdayLetter(d),
                  semanticsLabel: Copy.weekdayShort(d),
                ),
              ),
              onChanged: (v) {
                final parsed = parseExpectedHoursInput(v);
                if (parsed == null) return;
                minutes[d] = parsed;
              },
            ),
          ),
        if (onSave != null)
          TextButton(
            onPressed: enabled ? onSave : null,
            child: const Text(Copy.saveHours),
          ),
      ],
    );
  }
}

class _ExpectedEditor extends StatefulWidget {
  const _ExpectedEditor({
    super.key,
    required this.member,
    required this.enabled,
    required this.onSave,
  });
  final TenantMember member;
  final bool enabled;
  final Future<void> Function(Map<String, int> minutes) onSave;

  @override
  State<_ExpectedEditor> createState() => _ExpectedEditorState();
}

class _ExpectedEditorState extends State<_ExpectedEditor> {
  late final Map<String, int> _minutes = Map<String, int>.from(
    widget.member.expectedMinutes,
  );

  @override
  Widget build(BuildContext context) {
    return _ExpectedHoursRow(
      minutes: _minutes,
      keyPrefix: 'hours-${widget.member.uid}',
      enabled: widget.enabled,
      onSave: () => widget.onSave(_minutes),
    );
  }
}
