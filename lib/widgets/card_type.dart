import 'package:bearabletimesheet/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Shared type for the logged and Often logged cards (and, in CSS, the
/// marketing demo): project in bold small capitals and its own colour (the
/// palette is dark enough for text); category in a darker grey; description
/// in full-strength ink at regular weight. Duration is the same ink, in the
/// Bold face, with tabular figures.
abstract final class CardType {
  /// Bundled small-caps face for project names (700 and 900 only).
  static const projectFamily = 'AlegreyaSansSC';

  /// Theme Source Sans stops at SemiBold, so a real bold figure uses this face.
  static const durationFamily = 'SourceSans3Bold';

  static const durationFeatures = [FontFeature.tabularFigures()];

  /// A project name wherever one is displayed: group headers, cards, the
  /// compose and edit project field, admin Projects rows. Small capitals in
  /// the project's [colour], used as is; null keeps the inherited ink.
  /// Fields where a name is typed from scratch keep the body font.
  static TextStyle projectName(
    TextStyle? base, {
    Color? colour,
    FontWeight weight = FontWeight.w700,
  }) => (base ?? const TextStyle()).copyWith(
    fontFamily: projectFamily,
    fontWeight: weight,
    color: colour,
  );

  /// Description text: full-strength ink.
  static Color get descriptionInk => Paper.ink;

  static TextStyle project(ThemeData theme, Color colour) => projectName(
    theme.textTheme.bodySmall,
    colour: colour,
  ).copyWith(
    fontSize: theme.textTheme.bodySmall?.fontSize ?? 13,
    height: 1.2,
    letterSpacing: 0.4,
  );

  /// Card grey for [face]: the theme's mute, darkened toward ink until it
  /// clears WCAG AA (4.5:1, with a hair to spare) on that face. The card
  /// icons use it.
  static Color muteOn(Color face) {
    return _towardInk(face, Paper.mute, 4.6, 0.15);
  }

  /// Category on [face]: the mute grey, taken further toward ink so it
  /// reads darker, and still short of the description.
  static Color categoryOn(Color face) {
    return _towardInk(face, muteOn(face), 8, 0.22);
  }

  static Color _towardInk(
    Color face,
    Color from,
    double minContrast,
    double step,
  ) {
    final bg = face.withValues(alpha: 1);
    double contrast(Color fg) {
      final a = fg.computeLuminance() + 0.05;
      final b = bg.computeLuminance() + 0.05;
      return a > b ? a / b : b / a;
    }

    var ink = from.withValues(alpha: 1);
    for (var i = 0; i < 12 && contrast(ink) < minContrast; i++) {
      ink = Color.lerp(ink, Paper.ink, step)!;
    }
    return ink;
  }

  static TextStyle category(ThemeData theme, {Color? face}) =>
      (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
        fontWeight: FontWeight.w400,
        color: categoryOn(face ?? Paper.chipFace),
      );

  static TextStyle description(ThemeData theme, {double fontSize = 16}) =>
      (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
        fontSize: fontSize,
        fontWeight: FontWeight.w400,
        color: descriptionInk,
      );

  /// Logged and Often logged figures: body-small, full ink, bold, tabular.
  static TextStyle duration(ThemeData theme) =>
      (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
        fontFamily: durationFamily,
        fontWeight: FontWeight.w700,
        color: descriptionInk,
        fontFeatures: durationFeatures,
      );

  /// Compose field: the same face, at the text field's own size.
  static TextStyle durationInput(TextStyle? field) =>
      (field ?? const TextStyle()).copyWith(
        fontFamily: durationFamily,
        fontWeight: FontWeight.w700,
        color: descriptionInk,
        fontFeatures: durationFeatures,
      );

  /// Day total beside the date: the figure face, grown to that line.
  static TextStyle dayTotal(ThemeData theme, TextStyle? date) =>
      duration(theme).copyWith(fontSize: date?.fontSize, height: date?.height);
}
