part of '../timesheet_screen.dart';

/// Grace before a soft-deleted row is removed from the day list.
const _entryDestroyGrace = Duration(seconds: 5);

class _EntryTile extends StatefulWidget {
  const _EntryTile({
    super.key,
    required this.entry,
    required this.compact,
    required this.locked,
    required this.deleted,
    required this.editing,
    required this.celebrate,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    required this.onUndelete,
    this.showProject = true,
    this.categoryEmoji,
    this.projectColour,
  });

  final TimeEntry entry;
  final bool compact;
  final bool locked;
  final bool deleted;
  final bool editing;
  final bool celebrate;

  /// When false, project name is omitted (shown on a project group header).
  final bool showProject;

  /// Thin left edge; null leaves the card plain.
  final Color? projectColour;

  /// Category icon. Null shows a time mark in column 1 instead.
  final String? categoryEmoji;
  final VoidCallback onEdit;
  final VoidCallback? onDuplicate;
  final VoidCallback? onDelete;
  final VoidCallback? onUndelete;

  @override
  State<_EntryTile> createState() => _EntryTileState();
}

class _EntryTileState extends State<_EntryTile> {
  /// Mouse over the card: the icon fade takes the hover tint too, or it shows
  /// as a pale patch on the tinted card.
  bool _hovered = false;
  final _resting = <String, Timer>{};

  /// One action per beat: a double tap on copy or delete acts once. A timer,
  /// not the wall clock, so tests on fake time behave as people do.
  VoidCallback? _once(String name, VoidCallback? action) {
    if (action == null) return null;
    return () {
      if (_resting[name]?.isActive ?? false) return;
      _resting[name] = Timer(_doubleTap, () => _resting.remove(name));
      action();
    };
  }

  static const _doubleTap = Duration(milliseconds: 500);

  @override
  void dispose() {
    for (final t in _resting.values) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.celebrate) _reveal();
  }

  @override
  void didUpdateWidget(_EntryTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.celebrate && !oldWidget.celebrate) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: Motion.short,
        curve: Motion.out,
        alignment: 0.85,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final locked = widget.locked;
    final deleted = widget.deleted;
    final theme = Theme.of(context);

    Widget line(
      String text, {
      TextStyle? style,
      bool tooltipIfOverflow = false,
      int maxLines = 1,
    }) {
      final child = Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
      // Very short labels do not benefit from a hover tooltip.
      if (!tooltipIfOverflow || text.length < 16) return child;
      return _OverflowTooltip(
        text: text,
        style: style,
        maxLines: maxLines,
        // Delay + skip aggressive tooltips on compact/touch.
        enabled: !widget.compact,
        child: child,
      );
    }

    Color face;
    if (widget.celebrate) {
      face = Paper.success.withValues(alpha: 0.18);
    } else if (deleted) {
      face = Paper.mist;
    } else if (widget.editing) {
      face = Paper.ochre.withValues(alpha: 0.2);
    } else {
      face = Paper.chipFace;
    }
    // Translucent faces (celebrate, editing) sit on the page colour.
    final base = Color.alphaBlend(face, theme.scaffoldBackgroundColor);
    final solid = _hovered ? Color.alphaBlend(theme.hoverColor, base) : base;
    // Category and icons share one grey that reads on this face.
    // A deleted row mutes the duration with them.
    final muteInk = CardType.muteOn(base);
    final iconStyle = IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      minimumSize: const Size(32, 32),
      foregroundColor: muteInk,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (deleted && widget.onUndelete != null) ...[
          IconButton(
            key: ValueKey('undelete-${entry.id}'),
            tooltip: Copy.undelete,
            style: iconStyle,
            onPressed: widget.onUndelete,
            icon: const Icon(Icons.undo, size: 18),
          ),
        ] else ...[
          if (!deleted && widget.onDuplicate != null)
            IconButton(
              key: ValueKey('duplicate-${entry.id}'),
              tooltip: Copy.duplicate,
              style: iconStyle,
              onPressed: _once('duplicate', widget.onDuplicate),
              icon: const Icon(Icons.content_copy, size: 18),
            ),
          if (!deleted && widget.onDelete != null)
            IconButton(
              key: ValueKey('delete-${entry.id}'),
              tooltip: Copy.delete,
              style: iconStyle,
              onPressed: _once('delete', widget.onDelete),
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
        ],
      ],
    );

    final figure = CardType.duration(theme);
    final duration = Text(
      formatDurationMinutes(entry.durationMinutes),
      maxLines: 1,
      style: deleted ? figure.copyWith(color: muteInk) : figure,
    );
    final category = line(
      deleted ? Copy.deletedLabel : entry.categoryName,
      // Same as the Often logged cards.
      style: CardType.category(theme, face: base),
      tooltipIfOverflow: true,
    );
    final descriptionStyle = deleted
        ? theme.textTheme.bodyMedium?.copyWith(color: muteInk)
        : CardType.description(theme, fontSize: fontSizeFor(context, 16));
    // Always two lines tall. Text spans the full width; icons overlay the
    // bottom-right corner.
    // Full width: in a start-aligned Column a bare Stack shrinks to its text,
    // which dragged the icons left on cards with short descriptions.
    final description = SizedBox(
      width: double.infinity,
      child: Stack(
        children: [
          ExcludeSemantics(
            child: Opacity(
              opacity: 0,
              child: Text(' \n ', maxLines: 2, style: descriptionStyle),
            ),
          ),
          line(
            entry.description,
            style: descriptionStyle,
            tooltipIfOverflow: true,
            maxLines: 2,
          ),
          // Icons float over the text; a fade into the card face keeps them
          // legible without reserving a column.
          Positioned(
            right: 0,
            bottom: -2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [solid.withValues(alpha: 0), solid, solid],
                  stops: const [0, 0.35, 1],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: actions,
              ),
            ),
          ),
        ],
      ),
    );

    final emoji = widget.categoryEmoji;
    final mark = emoji == null
        ? Icon(
            Icons.schedule,
            key: ValueKey('entry-time-mark-${entry.id}'),
            size: 18,
            color: deleted ? Paper.mute : Paper.ink,
          )
        : Text(
            emoji,
            key: ValueKey('entry-mark-${entry.id}'),
            style: TextStyle(fontSize: fontSizeFor(context, 16), height: 1.1),
          );
    // Column 1 is the category icon or time mark, with the time under it.
    // Column 2 is category, then description, with duplicate / delete / undo
    // on the right of its second line.
    final columns = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: mark),
            const SizedBox(height: 4),
            duration,
          ],
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showProject)
                line(
                  entry.projectName,
                  style: CardType.project(
                    theme,
                    widget.projectColour ?? Paper.ink,
                  ),
                  tooltipIfOverflow: true,
                ),
              category,
              description,
            ],
          ),
        ),
      ],
    );
    // Same padding as the Often logged cards, so the two match in height.
    final phone = smallLayout(MediaQuery.sizeOf(context));
    final body = Padding(
      padding: EdgeInsets.fromLTRB(10, phone ? 5 : 8, 4, phone ? 5 : 8),
      child: columns,
    );

    // Solid project-colour outline all round: a record. The border paints
    // inside the shape, so the card keeps its size.
    final edge = widget.projectColour;
    final row = Material(
      key: ValueKey('entry-card-${entry.id}'),
      color: face,
      elevation: 1,
      shadowColor: Paper.boardShadow.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: edge == null
            ? BorderSide(color: Paper.rule)
            : BorderSide(
                color: deleted ? edge.withValues(alpha: 0.35) : edge,
                width: 2,
              ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: locked || deleted ? null : widget.onEdit,
        onHover: (h) {
          if (h != _hovered) setState(() => _hovered = h);
        },
        borderRadius: BorderRadius.circular(12),
        child: body,
      ),
    );
    // One pop. A second scale sat inside the fold's clip and cut the
    // right border, the description, and the icons.
    return SuccessBurst(play: widget.celebrate, child: row);
  }
}

class _OverflowTooltip extends StatelessWidget {
  const _OverflowTooltip({
    required this.text,
    required this.style,
    required this.child,
    this.enabled = true,
    this.maxLines = 2,
  });

  final String text;
  final TextStyle? style;
  final Widget child;
  final bool enabled;
  final int maxLines;

  static const _wrapAt = 320.0;
  static const _wait = Duration(milliseconds: 500);

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= 0) {
          return child;
        }
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        );
        late final bool overflows;
        try {
          painter.layout(maxWidth: double.infinity);
          overflows = painter.width > constraints.maxWidth + 0.5;
        } finally {
          painter.dispose();
        }
        if (!overflows) return child;
        return Tooltip(
          message: text,
          waitDuration: _wait,
          constraints: const BoxConstraints(maxWidth: _wrapAt),
          child: child,
        );
      },
    );
  }
}

/// Fades and collapses a deleted card over [Motion.collapse]; plays in
/// reverse when it is restored. Instant under reduced motion.
class _Collapse extends StatefulWidget {
  const _Collapse({
    super.key,
    required this.visible,
    required this.child,
    this.appear = false,
    this.onFolded,
  });

  final bool visible;
  final Widget child;

  /// Start folded and unfold on first frame (undo of an already-folded row).
  final bool appear;

  /// Fold finished: the row is at zero size and can leave its parent.
  final VoidCallback? onFolded;

  @override
  State<_Collapse> createState() => _CollapseState();
}

class _CollapseState extends State<_Collapse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.collapse,
    value: widget.visible && !widget.appear ? 1 : 0,
  )..addStatusListener(_onStatus);

  @override
  void initState() {
    super.initState();
    if (widget.visible && widget.appear) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          _c.value = 1;
        } else {
          _c.forward();
        }
      });
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !widget.visible) {
      widget.onFolded?.call();
    }
  }

  @override
  void didUpdateWidget(_Collapse old) {
    super.didUpdateWidget(old);
    if (old.visible == widget.visible) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = widget.visible ? 1 : 0;
      if (!widget.visible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !widget.visible) widget.onFolded?.call();
        });
      }
    } else if (widget.visible) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _c, curve: Motion.inOut);
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) {
        final t = curved.value;
        // Folded away: nothing. Unfolding from zero: keep the row built so
        // it is in the tree from the first frame of the undo.
        if (t == 0 && !widget.visible) return const SizedBox.shrink();
        // Fully open: no clip, so the log pop can paint past the card.
        if (t == 1) return child!;
        return ClipRect(
          child: Align(
            alignment: Alignment.topLeft,
            heightFactor: t,
            widthFactor: t,
            child: Opacity(opacity: t, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}
