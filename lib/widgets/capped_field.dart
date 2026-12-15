import 'package:material_ui/material_ui.dart';

/// Content-sized widths for desktop inputs. Narrow viewports clamp to the row.
abstract final class FieldWidth {
  static const date = 168.0;
  static const name = 260.0;

  /// Admin project / category create fields (1.5× [name]).
  static const adminName = 390.0;
  static const email = 320.0;

  /// Hourly rate fields.
  static const rate = 150.0;
  static const timezone = 400.0;
  static const description = 360.0;
}

/// Page column widths. Work screens use the full viewport with side padding.
abstract final class PageWidth {
  /// Login / marketing-style column. Matches static `site.css` `.wrap` (45rem).
  /// Keep auth off [timesheetSplit] so two-column ledger widths never leak
  /// into the sign-in screen.
  static const auth = 720.0;

  /// Timesheet puts the log beside the day when the ledger is at least this wide.
  static const timesheetSplit = 900.0;

  /// Entry rows become stacked tiles below this.
  static const compact = 640.0;

  /// Often-logged card. The log column is two of these across.
  static const comboCard = 164.0;

  /// Gap between Often-logged cards, and between logged cards.
  static const comboGap = 8.0;

  /// Logged entry card. Two Often-logged cards and the gap between them,
  /// so a span that held two now holds one.
  static const loggedCard = comboCard * 2 + comboGap;

  /// Floor for a third logged column (and later ones). Two columns still
  /// need [loggedCard]; the next slot starts at this width so two cards
  /// do not keep stretching until a full third [loggedCard] fits.
  static const loggedCardExtra = 240.0;

  /// How many logged cards share a row in [maxWidth].
  static int loggedCardColumns(
    double maxWidth, {
    double oneColumnBelow = 480,
  }) {
    if (!maxWidth.isFinite || maxWidth <= 0 || maxWidth < oneColumnBelow) {
      return 1;
    }
    if (maxWidth < loggedCard * 2 + comboGap) return 1;
    var columns = 2;
    while (true) {
      final next = columns + 1;
      final need =
          loggedCard * 2 +
          loggedCardExtra * (next - 2) +
          comboGap * (next - 1);
      if (maxWidth < need) return columns;
      columns = next;
    }
  }

  /// Often logged padding inside its border, each side.
  static const paletteInset = 12.0;

  /// Wide Often logged scrollbar thickness.
  static const paletteScrollbar = 10.0;

  /// Clearance between the cards and that scrollbar.
  static const paletteScrollbarClearance = 4.0;

  /// Log column on a large timesheet. Two [comboCard]s, one [comboGap],
  /// the section inset, and the scrollbar gutter.
  static const timesheetForm =
      comboCard * 2 +
      comboGap +
      paletteInset * 2 +
      paletteScrollbar +
      paletteScrollbarClearance;
}

/// Keeps an input at [width] instead of stretching across a wide page.
class const CappedField({
  super.key,
  required final double width,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: .centerLeft,
      widthFactor: 1,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: child,
      ),
    );
  }
}

/// Related controls on one line when there is room; wraps when there is not.
class const FieldRow({
  super.key,
  required final List<Widget> children,
  final WrapAlignment alignment = WrapAlignment.start,
  final WrapCrossAlignment crossAxisAlignment = WrapCrossAlignment.end,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      alignment: alignment,
      crossAxisAlignment: crossAxisAlignment,
      children: children,
    );
  }
}
