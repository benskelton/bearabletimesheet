import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Day bar under the heading: one segment per project in that project's
/// colour, proportional to its hours, with a faint tick at the expected
/// hours. Fill and shrink take [Motion.bar]; instant under reduced motion.
class DayProgressBar extends StatelessWidget {
  const DayProgressBar({
    super.key,
    required this.loggedMinutes,
    required this.expectedMinutes,
    this.segments = const [],
  });

  final int loggedMinutes;
  final int expectedMinutes;

  /// In display order. Empty falls back to one ochre segment of [loggedMinutes].
  final List<({Color colour, int minutes})> segments;

  @override
  Widget build(BuildContext context) {
    if (expectedMinutes <= 0 && loggedMinutes <= 0) {
      return const SizedBox.shrink();
    }
    final parts = segments.isEmpty
        ? [(colour: Paper.ochre, minutes: loggedMinutes)]
        : segments;
    // The bar spans the expected day, or the logged day once it runs over.
    final span = expectedMinutes > loggedMinutes
        ? expectedMinutes
        : loggedMinutes;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : Motion.bar;
    final gap = smallLayout(MediaQuery.sizeOf(context)) ? 6.0 : 10.0;
    return Padding(
      padding: EdgeInsets.only(top: gap),
      child: SizedBox(
        key: const ValueKey('day-bar'),
        height: 8,
        child: LayoutBuilder(
          builder: (context, c) {
            final width = c.maxWidth;
            return ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(color: Paper.rule.withValues(alpha: 0.7)),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < parts.length; i++)
                        TweenAnimationBuilder<double>(
                          key: ValueKey(
                            'day-bar-seg-${parts[i].colour.toARGB32()}-$i',
                          ),
                          tween: Tween(
                            begin: 0,
                            end: span == 0
                                ? 0
                                : width * parts[i].minutes / span,
                          ),
                          duration: duration,
                          curve: Motion.barCurve,
                          builder: (context, w, _) => SizedBox(
                            width: w,
                            height: 8,
                            child: ColoredBox(color: parts[i].colour),
                          ),
                        ),
                    ],
                  ),
                  if (expectedMinutes > 0)
                    TweenAnimationBuilder<double>(
                      tween: Tween(
                        begin: width * expectedMinutes / span,
                        end: width * expectedMinutes / span,
                      ),
                      duration: duration,
                      curve: Motion.barCurve,
                      builder: (context, x, _) => Positioned(
                        key: const ValueKey('day-bar-expected'),
                        left: width <= 1.5 ? 0 : (x - 1).clamp(0.0, width - 1.5),
                        top: 0,
                        bottom: 0,
                        width: 1.5,
                        child: ColoredBox(
                          color: Paper.ink.withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
