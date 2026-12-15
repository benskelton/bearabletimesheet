import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Phone layout when either side is under this.
///
/// An iPhone X on its side is wider than this and shorter than this.
/// A desktop window dragged this short is the same case.
const kSmallLayoutExtent = 520.0;

/// Reading text on that layout, before the system text scaler is applied.
const kPhoneFontMax = 12.0;

/// Toolbar on a small window: mark, workspace name, account button.
const kPhoneToolbarHeight = 40.0;

/// Section switch inside the bar on a narrow window.
const kPhoneSectionBarHeight = 32.0;

bool smallLayout(Size size) =>
    size.width < kSmallLayoutExtent || size.height < kSmallLayoutExtent;

/// Horizontal page inset. Narrow phones use 16; tablet and desktop use 24.
///
/// [smallLayout] is also true when a desktop window is merely short (height
/// under [kSmallLayoutExtent]). That must not shrink this inset: 16 is for
/// a narrow phone, not a 1280-wide browser that happens to be short.
double pageSidePadding(Size size) => size.width < kSmallLayoutExtent ? 16 : 24;

/// Base size for a small window. The ambient text scaler still enlarges it.
double fontSizeFor(BuildContext context, double fontSize) {
  if (!smallLayout(MediaQuery.sizeOf(context))) return fontSize;
  if (fontSize <= kPhoneFontMax) return fontSize;
  return kPhoneFontMax;
}

TextStyle? _capStyle(TextStyle? style) {
  if (style == null) return null;
  var next = style;
  final size = style.fontSize;
  if (size != null && size > kPhoneFontMax) {
    next = next.copyWith(fontSize: kPhoneFontMax);
  }
  final height = next.height;
  if (height != null && height > 1.25) {
    next = next.copyWith(height: 1.25);
  }
  return next;
}

/// Section and filter switches. A small window uses a 28-tall row.
/// A wide window keeps the compact control.
ButtonStyle sectionButtonStyle(BuildContext context) {
  if (!smallLayout(MediaQuery.sizeOf(context))) {
    return const ButtonStyle(visualDensity: VisualDensity.compact);
  }
  final label = Theme.of(context).textTheme.labelLarge?.copyWith(
    fontSize: kPhoneFontMax,
    height: 1,
    fontWeight: FontWeight.w600,
  );
  return ButtonStyle(
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const WidgetStatePropertyAll(Size(0, 28)),
    maximumSize: const WidgetStatePropertyAll(Size(double.infinity, 28)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
    textStyle: WidgetStatePropertyAll(label),
  );
}

/// [theme] with every text style brought down to [kPhoneFontMax].
ThemeData phoneTheme(ThemeData theme) {
  final text = theme.textTheme;
  return theme.copyWith(
    visualDensity: VisualDensity.compact,
    textTheme: text.copyWith(
      displayLarge: _capStyle(text.displayLarge),
      displayMedium: _capStyle(text.displayMedium),
      displaySmall: _capStyle(text.displaySmall),
      headlineLarge: _capStyle(text.headlineLarge),
      headlineMedium: _capStyle(text.headlineMedium),
      headlineSmall: _capStyle(text.headlineSmall),
      titleLarge: _capStyle(text.titleLarge),
      titleMedium: _capStyle(text.titleMedium),
      titleSmall: _capStyle(text.titleSmall),
      bodyLarge: _capStyle(text.bodyLarge),
      bodyMedium: _capStyle(text.bodyMedium),
      bodySmall: _capStyle(text.bodySmall),
      labelLarge: _capStyle(text.labelLarge),
      labelMedium: _capStyle(text.labelMedium),
      labelSmall: _capStyle(text.labelSmall),
    ),
    appBarTheme: theme.appBarTheme.copyWith(
      titleTextStyle: _capStyle(theme.appBarTheme.titleTextStyle),
    ),
    inputDecorationTheme: theme.inputDecorationTheme.copyWith(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: theme.filledButtonTheme.style?.copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: theme.outlinedButtonTheme.style?.copyWith(
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    ),
    chipTheme: theme.chipTheme.copyWith(
      labelStyle: _capStyle(theme.chipTheme.labelStyle),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
  );
}

/// Picks [a] or [b] for text/icon on [bg] based on WCAG contrast.
Color _onFor(Color bg, Color a, Color b) {
  return _contrast(bg, a) >= _contrast(bg, b) ? a : b;
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final light = la > lb ? la : lb;
  final dark = la > lb ? lb : la;
  return (light + 0.05) / (dark + 0.05);
}

/// Source Sans 3 (Light, Regular, SemiBold). Registered as "Roboto" in
/// pubspec so CanvasKit loads each file once and never fetches Google's Roboto.
const kBodyFontFamily = 'Roboto';

ThemeData paperTheme([PaperPalette palette = PaperPalette.classic]) {
  final display = TextStyle(
    fontFamily: 'Fraunces',
    color: palette.ink,
    fontWeight: FontWeight.w500,
    height: 1.15,
  );
  final body = TextStyle(
    fontFamily: kBodyFontFamily,
    color: palette.ink,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );
  final onClay = _onFor(palette.clay, palette.canvas, palette.ink);
  final onOchre = _onFor(palette.ochre, palette.canvas, palette.ink);
  final onSuccess = _onFor(palette.success, palette.canvas, palette.ink);
  final onWarning = _onFor(palette.warning, palette.canvas, palette.ink);
  final scheme = palette.isDark
      ? ColorScheme.dark(
          primary: palette.clay,
          onPrimary: onClay,
          secondary: palette.ochre,
          onSecondary: onOchre,
          tertiary: palette.success,
          onTertiary: onSuccess,
          surface: palette.canvas,
          onSurface: palette.ink,
          onSurfaceVariant: palette.mute,
          outline: palette.rule,
          error: palette.warning,
          onError: onWarning,
        )
      : ColorScheme.light(
          primary: palette.clay,
          onPrimary: onClay,
          secondary: palette.ochre,
          onSecondary: onOchre,
          tertiary: palette.success,
          onTertiary: onSuccess,
          surface: palette.canvas,
          onSurface: palette.ink,
          onSurfaceVariant: palette.mute,
          outline: palette.rule,
          error: palette.warning,
          onError: onWarning,
        );
  return ThemeData(
    colorScheme: scheme,
    brightness: palette.isDark ? Brightness.dark : Brightness.light,
    extensions: [palette],
    // Opaque Paper canvas; PaperScaffold adds a light wash wallpaper.
    scaffoldBackgroundColor: palette.canvas,
    canvasColor: palette.canvas,
    textTheme: TextTheme(
      displayLarge: display.copyWith(fontSize: 56),
      displayMedium: display.copyWith(fontSize: 40),
      headlineMedium: display.copyWith(fontSize: 28),
      headlineSmall: display.copyWith(fontSize: 22),
      titleLarge: body.copyWith(fontSize: 20, fontWeight: FontWeight.w600),
      titleMedium: body.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
      bodyLarge: body.copyWith(fontSize: 16),
      bodyMedium: body.copyWith(fontSize: 15),
      bodySmall: body.copyWith(fontSize: 13, color: palette.mute),
      labelLarge: body.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: palette.canvas,
      foregroundColor: palette.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: body.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.canvas,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.rule),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: palette.ink,
      contentTextStyle: body.copyWith(color: palette.canvas),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      isDense: true,
      fillColor: palette.canvas,
      hintStyle: body.copyWith(color: palette.mute),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.rule),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.rule),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.clay, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.warning),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: palette.warning, width: 1.4),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: palette.clay,
        foregroundColor: onClay,
        elevation: 0,
        shadowColor: palette.boardShadow.withValues(alpha: 0.35),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: palette.ink,
        side: BorderSide(color: palette.rule),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: palette.mute),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: palette.chipFace,
      selectedColor: palette.success.withValues(alpha: 0.35),
      showCheckmark: false,
      side: BorderSide.none,
      labelStyle: body.copyWith(fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    cardTheme: CardThemeData(
      color: palette.chipFace,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.rule),
      ),
      shadowColor: palette.boardShadow.withValues(alpha: 0.2),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: palette.ochre,
      linearTrackColor: palette.rule,
    ),
    dividerColor: palette.rule,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        .android: FadeUpwardsPageTransitionsBuilder(),
        .iOS: FadeUpwardsPageTransitionsBuilder(),
        .macOS: FadeUpwardsPageTransitionsBuilder(),
        .windows: FadeUpwardsPageTransitionsBuilder(),
        .linux: FadeUpwardsPageTransitionsBuilder(),
        .fuchsia: FadeUpwardsPageTransitionsBuilder(),
      },
    ),
  );
}
