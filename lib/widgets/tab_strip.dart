import 'package:bearabletimesheet/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Holds a row of tabs (a [SegmentedButton]). Wide: shrinks to fit.
/// Phone: keeps the short segments and scrolls sideways instead of
/// squashing the labels.
class TabStrip extends StatelessWidget {
  const TabStrip({super.key, required this.child});

  /// Below this width the tabs scroll rather than shrink.
  static const phone = kSmallLayoutExtent;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow =
            constraints.maxWidth < phone ||
            smallLayout(MediaQuery.sizeOf(context));
        if (narrow) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: child,
          );
        }
        return Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: child,
          ),
        );
      },
    );
  }
}
