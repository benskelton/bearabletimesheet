part of '../admin_screen.dart';

class _TimezoneDialog extends StatefulWidget {
  const _TimezoneDialog({required this.initial});
  final String initial;

  @override
  State<_TimezoneDialog> createState() => _TimezoneDialogState();
}

class _TimezoneDialogState extends State<_TimezoneDialog> {
  late final List<TimeZoneOption> _zones = timeZonesByOffset();
  late final TextEditingController _filter = TextEditingController();
  late String _selected;

  @override
  void initState() {
    super.initState();
    final id = canonicalTimeZoneId(widget.initial);
    _selected = _zones.any((z) => z.covers(id)) ? id : 'Etc/UTC';
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  List<TimeZoneOption> get _visible {
    final q = halfwidthAsciiGlyphs(_filter.text).trim().toLowerCase();
    final matched = q.isEmpty
        ? _zones
        : _zones
              .where(
                (z) =>
                    z.label.toLowerCase().contains(q) ||
                    z.id.toLowerCase().contains(q) ||
                    z.aliases.any((a) => a.toLowerCase().contains(q)),
              )
              .toList();
    final current = matched.where((z) => z.covers(_selected));
    final rest = matched.where((z) => !z.covers(_selected));
    return [...current, ...rest];
  }

  String? _commitTimezone() {
    final visible = _visible;
    if (visible.isEmpty) return null;
    if (visible.any((z) => z.covers(_selected))) {
      return storedTimeZoneId(_selected);
    }
    // Filter hid the prior pick — Enter takes the sole (or first) match.
    return storedTimeZoneId(visible.first.id);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return AlertDialog(
      title: const Text(Copy.timezone),
      content: SizedBox(
        width: FieldWidth.timezone,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('member-timezone'),
              controller: _filter,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                final pick = _commitTimezone();
                if (pick != null) Navigator.pop(context, pick);
              },
              decoration: const InputDecoration(helperText: Copy.timezoneHint),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: visible.isEmpty
                  ? Text(
                      Copy.noMatch,
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final z = visible[i];
                        final selected = z.covers(_selected);
                        return InkWell(
                          key: ValueKey(z.id),
                          onTap: () => setState(() => _selected = z.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              z.label,
                              style: selected
                                  ? Theme.of(context).textTheme.titleMedium
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(Copy.cancel),
        ),
        FilledButton(
          onPressed: () {
            final pick = _commitTimezone();
            if (pick != null) Navigator.pop(context, pick);
          },
          child: const Text(Copy.save),
        ),
      ],
    );
  }
}
