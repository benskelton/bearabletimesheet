part of '../timesheet_screen.dart';

class _Palette extends StatelessWidget {
  const _Palette({
    required this.combos,
    required this.onAdd,
    required this.colourFor,
  });

  final Color Function(String projectId) colourFor;
  final List<RankedCombo> combos;
  final Future<void> Function(RankedCombo combo)? onAdd;

  @override
  Widget build(BuildContext context) {
    // Same title style as "A new thing": labelLarge, weight 700.
    final title = Theme.of(context).textTheme.labelLarge
        ?.copyWith(fontWeight: FontWeight.w700);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Paper.entryFace,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Paper.rule),
      ),
      child: Padding(
        padding: EdgeInsets.all(
          smallLayout(MediaQuery.sizeOf(context)) ? 8 : PageWidth.paletteInset,
        ),
        child: Column(
          key: const ValueKey('palette'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              smallLayout(MediaQuery.sizeOf(context))
                  ? Copy.paletteShort
                  : Copy.palette,
              style: title,
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                // Two cards when the column can hold them. A narrow column
                // uses one, full width.
                final gap = PageWidth.comboGap;
                final half = ((constraints.maxWidth - gap) / 2).floorToDouble();
                final width = half < PageWidth.comboCard
                    ? constraints.maxWidth
                    : PageWidth.comboCard;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final combo in combos)
                      SizedBox(
                        width: width,
                        child: _PaletteChip(
                          combo: combo,
                          edge: colourFor(combo.projectId),
                          onAdd: switch (onAdd) {
                            final add? => () => add(combo),
                            null => null,
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PaletteChip extends StatelessWidget {
  const _PaletteChip({
    required this.combo,
    required this.onAdd,
    required this.edge,
  });

  final Color edge;
  final RankedCombo combo;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < PageWidth.compact || smallLayout(size);
    final label =
        '${combo.projectName}, ${combo.categoryName}, ${combo.description}, ${formatDurationMinutes(combo.durationMinutes)}';
    // Dashed project-colour outline, faded: a suggestion. Logged cards get
    // the same colour, solid and at full strength.
    return Semantics(
      button: true,
      label: label,
      child: oftenLoggedCard(
        context,
        combo: combo,
        edge: edge,
        onTap: onAdd,
        tooltips: !compact,
      ),
    );
  }
}

/// Often logged face: emoji and duration, then project, category, description.
Widget oftenLoggedCard(
  BuildContext context, {
  required RankedCombo combo,
  required Color edge,
  VoidCallback? onTap,
  bool tooltips = true,
}) {
  final theme = Theme.of(context);
  Widget line(String text, TextStyle? style) {
    final child = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return _OverflowTooltip(
      text: text,
      style: style,
      maxLines: 1,
      enabled: tooltips,
      child: child,
    );
  }

  final duration = Text(
    formatDurationMinutes(combo.durationMinutes),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: CardType.duration(theme),
  );
  return Material(
    color: Paper.chipFace,
    elevation: 1,
    shadowColor: Paper.boardShadow.withValues(alpha: 0.22),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    child: CustomPaint(
      key: ValueKey('combo-dashed-${combo.identityKey}'),
      foregroundPainter: DashedRRectPainter(
        colour: edge.withValues(alpha: 0.55),
        strokeWidth: 2,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
          10,
          smallLayout(MediaQuery.sizeOf(context)) ? 5 : 8,
          8,
          smallLayout(MediaQuery.sizeOf(context)) ? 5 : 8,
        ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      combo.emoji,
                      style: TextStyle(fontSize: fontSizeFor(context, 16)),
                    ),
                    const SizedBox(height: 4),
                    duration,
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    line(combo.projectName, CardType.project(theme, edge)),
                    line(combo.categoryName, CardType.category(theme)),
                    line(
                      combo.description,
                      CardType.description(
                        theme,
                        fontSize: fontSizeFor(context, 16),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

const _kSmallRecentChips = 3;

/// Small windows show the first three descriptions. Desktop keeps the full list.
List<String> visibleDescriptionChips(BuildContext context, List<String> chips) {
  if (!smallLayout(MediaQuery.sizeOf(context))) return chips;
  if (chips.length <= _kSmallRecentChips) return chips;
  return chips.sublist(0, _kSmallRecentChips);
}

class _Chips extends StatelessWidget {
  const _Chips({
    required this.chips,
    required this.selected,
    required this.highlighted,
    required this.onPick,
  });

  final List<String> chips;
  final String selected;
  final String? highlighted;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            smallLayout(MediaQuery.sizeOf(context))
                ? Copy.recentDescriptionsShort
                : Copy.recentDescriptions,
            key: const ValueKey('recent-descriptions-label'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Paper.mute, fontWeight: FontWeight.w400),
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final gap = 6.0;
              final small = smallLayout(MediaQuery.sizeOf(context));
              final shown = small
                  ? chips.take(_kSmallRecentChips).toList()
                  : chips;
              FilterChip chip(String text) {
                return FilterChip(
                  key: ValueKey(text),
                  label: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: text == selected,
                  // One step smaller than theme chips; still tappable.
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                  side: text == highlighted && text != selected
                      ? BorderSide(color: Paper.clay)
                      : BorderSide.none,
                  onSelected: (_) => onPick(text),
                );
              }

              // Small: one full-width chip per row. Desktop: two per row.
              if (small) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0) SizedBox(height: gap),
                      SizedBox(
                        width: constraints.maxWidth,
                        child: chip(shown[i]),
                      ),
                    ],
                  ],
                );
              }
              final maxChip = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final text in shown)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxChip),
                      child: chip(text),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Brighter face, a soft shadow and a thin accent hairline: distinct from the
/// dashed Often logged cards and from the page.
ShapeBorder composeCardShape() => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
  side: BorderSide(color: Paper.ochre.withValues(alpha: 0.6)),
);
