import 'dart:async';
import 'dart:math' as math;

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/duration_scale.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Compact hybrid duration: − / text / + (±15), fine slider, typed parse.
class DurationField extends StatefulWidget {
  const DurationField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.minutes,
    required this.onMinutes,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int minutes;
  final ValueChanged<int> onMinutes;
  final VoidCallback? onSubmitted;

  @override
  State<DurationField> createState() => _DurationFieldState();
}

class _DurationFieldState extends State<DurationField>
    with SingleTickerProviderStateMixin {
  /// Counts the figure through the 15-minute values on a jump (a fast drag
  /// or a typed value). The value itself is reported at once.
  late final AnimationController _count = AnimationController(
    vsync: this,
    duration: Motion.short,
  )..addListener(_tickCount);
  int _countFrom = 0;
  int _countTo = 0;

  /// Own the live value so a drag does not have to rebuild the page.
  late int _minutes;

  void _tickCount() {
    final steps = (_countTo - _countFrom) ~/ kDurationStepMinutes;
    final i = (steps * _count.value).round();
    _show(_countFrom + i * kDurationStepMinutes);
  }

  void _countThrough(int from, int to) {
    if ((to - from).abs() <= kDurationStepMinutes ||
        MediaQuery.disableAnimationsOf(context)) {
      _count.stop();
      _show(to);
      return;
    }
    _countFrom = from;
    _countTo = to;
    _count.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    _minutes = widget.minutes;
    widget.focusNode.addListener(_selectAllOnFocus);
  }

  @override
  void didUpdateWidget(DurationField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.minutes != widget.minutes) {
      _minutes = widget.minutes;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_selectAllOnFocus);
      widget.focusNode.addListener(_selectAllOnFocus);
    }
  }

  @override
  void dispose() {
    _count.dispose();
    widget.focusNode.removeListener(_selectAllOnFocus);
    super.dispose();
  }

  void _selectAllOnFocus() {
    if (!widget.focusNode.hasFocus) return;
    final text = widget.controller.text;
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
  }

  void _commit(int minutes, {bool count = false}) {
    final next = snapToQuarterHour(
      minutes.clamp(kMinDurationMinutes, kMaxDurationMinutes),
    );
    if (count) {
      _countThrough(_minutes, next);
    } else {
      _count.stop();
      _show(next);
    }
    if (_minutes != next) {
      setState(() => _minutes = next);
    }
    widget.onMinutes(next);
  }

  void _nudge(int delta) {
    _commit(_minutes + delta);
  }

  void _show(int minutes) {
    final formatted = formatDurationMinutes(minutes);
    if (widget.controller.text == formatted) return;
    widget.controller.text = formatted;
  }

  void _parse({required bool commit}) {
    final parsed = parseDurationInput(widget.controller.text);
    if (parsed == null) {
      // Empty or mid-type text: keep the last good minutes; restore on blur.
      if (commit) _show(_minutes);
      return;
    }
    if (commit) _show(parsed);
    if (_minutes != parsed) {
      setState(() => _minutes = parsed);
    }
    widget.onMinutes(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSlider = !smallLayout(MediaQuery.sizeOf(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // − / typed duration / +  (±15 primary nudges on the text row).
        Row(
          children: [
            _StepButton(
              icon: Icons.remove,
              tooltip: Copy.durationLess,
              onPressed: () => _nudge(-kDurationStepMinutes),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Tooltip(
                message: Copy.durationHint,
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                        _nudge(kDurationStepMinutes),
                    const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                        _nudge(-kDurationStepMinutes),
                  },
                  child: TextField(
                    key: const ValueKey('duration'),
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 80),
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    textInputAction: TextInputAction.done,
                    textAlign: TextAlign.center,
                    style: CardType.durationInput(theme.textTheme.bodyLarge),
                    decoration: const InputDecoration(
                      labelText: Copy.duration,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    onChanged: (_) => _parse(commit: false),
                    onEditingComplete: () => _parse(commit: true),
                    onSubmitted: (_) {
                      _parse(commit: true);
                      widget.onSubmitted?.call();
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _StepButton(
              icon: Icons.add,
              tooltip: Copy.durationMore,
              onPressed: () => _nudge(kDurationStepMinutes),
            ),
          ],
        ),
        if (showSlider) ...[
          const SizedBox(height: 6),
          _ScaleSlider(minutes: _minutes, onMinutes: _slide),
        ],
      ],
    );
  }

  /// Slider moves: only report, and click, when the snapped value changes.
  void _slide(int minutes) {
    if (minutes == _minutes) return;
    unawaited(HapticFeedback.selectionClick());
    _commit(minutes, count: true);
  }
}

/// Piecewise slider with 15-minute ticks on top of the track and labelled
/// hours. Arrow keys step 15 minutes; screen readers hear the duration.
class _ScaleSlider extends StatefulWidget {
  const _ScaleSlider({required this.minutes, required this.onMinutes});

  final int minutes;
  final ValueChanged<int> onMinutes;

  @override
  State<_ScaleSlider> createState() => _ScaleSliderState();
}

class _ScaleSliderState extends State<_ScaleSlider>
    with SingleTickerProviderStateMixin {
  /// The snapped hour label hops a few px for [Motion.nudge].
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: Motion.nudge,
  );

  @override
  void didUpdateWidget(_ScaleSlider old) {
    super.didUpdateWidget(old);
    if (old.minutes != widget.minutes &&
        widget.minutes % 60 == 0 &&
        !MediaQuery.disableAnimationsOf(context)) {
      _hop.forward(from: 0);
    }
  }

  // Arrow keys step exactly 15 minutes. The focused node hears keys before
  // the Slider's own shortcuts, which would step by a fraction of the track.
  late final _focus = FocusNode(
    debugLabel: 'duration-slider',
    onKeyEvent: (node, event) {
      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      final key = event.logicalKey;
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.arrowUp) {
        _step(kDurationStepMinutes);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowDown) {
        _step(-kDurationStepMinutes);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
  );

  int get minutes => widget.minutes;
  ValueChanged<int> get onMinutes => widget.onMinutes;

  @override
  void dispose() {
    _hop.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _step(int delta) {
    final next = (minutes + delta).clamp(
      kMinDurationMinutes,
      kSliderMaxDurationMinutes,
    );
    onMinutes(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = minutes.clamp(kMinDurationMinutes, kSliderMaxDurationMinutes);
    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: Paper.ochre,
        inactiveTrackColor: Paper.rule,
        thumbColor: Paper.clay,
        overlayColor: Paper.clay.withValues(alpha: 0.12),
        valueIndicatorColor: Paper.ink,
        valueIndicatorTextStyle: theme.textTheme.labelLarge?.copyWith(
          color: Paper.canvas,
        ),
        trackHeight: 4,
        padding: EdgeInsets.zero,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 10,
          disabledThumbRadius: 10,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      child: Slider(
        key: const ValueKey('duration-slider'),
        focusNode: _focus,
        value: minutesToPosition(shown),
        label: formatDurationReadout(minutes),
        semanticFormatterCallback: (_) => formatDurationReadout(minutes),
        onChanged: (p) => onMinutes(positionToMinutes(p)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            key: const ValueKey('duration-ticks'),
            height: 26,
            child: CustomPaint(
              painter: _TickPainter(
                repaint: _hop,
                hop: _hop,
                minutes: shown,
                faint: Paper.ink.withValues(alpha: 0.22),
                strong: Paper.ink.withValues(alpha: 0.8),
                hit: Paper.clay,
                label: theme.textTheme.labelSmall!.copyWith(
                  color: Paper.ink.withValues(alpha: 0.8),
                  fontSize: 10,
                ),
              ),
            ),
          ),
        ),
        slider,
      ],
    );
  }
}

/// Ticks over the track: quarters short and faint, hours tall, dark and
/// labelled. The tick under the thumb takes the accent: the visual click.
class _TickPainter extends CustomPainter {
  _TickPainter({
    super.repaint,
    required this.hop,
    required this.minutes,
    required this.faint,
    required this.strong,
    required this.hit,
    required this.label,
  });

  final Animation<double> hop;
  final int minutes;
  final Color faint;
  final Color strong;
  final Color hit;
  final TextStyle label;

  /// The slider's track starts and ends this far in (the thumb radius).
  static const inset = 10.0;

  /// Tick heights (halved 19 Oct 2026); labels stay where they were.
  static const hourTick = 4.5;
  static const quarterTick = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width - inset * 2;
    final base = size.height;
    for (final m in scaleTickMinutes()) {
      final x = inset + width * minutesToPosition(m);
      final hour = m % 60 == 0;
      final paint = Paint()
        ..strokeWidth = hour ? 1.5 : 1
        ..color = m == minutes ? hit : (hour ? strong : faint);
      canvas.drawLine(
        Offset(x, base),
        Offset(x, base - (hour ? hourTick : quarterTick)),
        paint,
      );
      if (hour) {
        final tp = TextPainter(
          text: TextSpan(text: '${m ~/ 60}h', style: label),
          textDirection: TextDirection.ltr,
        )..layout();
        // Up 3px and back, once, when the thumb lands on this hour.
        final lift = m == minutes && hop.isAnimating
            ? 3 * math.sin(math.pi * hop.value)
            : 0.0;
        tp.paint(
          canvas,
          Offset(x - tp.width / 2, base - 11 - tp.height - lift),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.minutes != minutes || old.faint != faint || old.label != label;
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final small = smallLayout(MediaQuery.sizeOf(context));
    final side = small ? 32.0 : 40.0;
    return ExcludeFocus(
      child: Tooltip(
        message: tooltip,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            visualDensity: small ? VisualDensity.standard : null,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: Size.square(side),
            padding: EdgeInsets.zero,
          ),
          child: Icon(icon, size: small ? 16 : 18),
        ),
      ),
    );
  }
}
