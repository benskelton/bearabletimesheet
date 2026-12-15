import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Motion {
  static const Duration micro = Duration(milliseconds: 180);
  // Every animation sits in 150-250ms. The day bar is the one exception.
  static const Duration short = Duration(milliseconds: 220);
  static const Duration page = Duration(milliseconds: 250);
  static const Duration hold = Duration(milliseconds: 900);
  static const Duration land = Duration(milliseconds: 250);

  /// A deleted card fading and folding away (and back, on undo).
  static const Duration collapse = Duration(milliseconds: 200);

  /// Snapped hour label nudge on the duration slider.
  static const Duration nudge = Duration(milliseconds: 100);

  /// Success pop on a logged card or heading.
  static const Duration pop = Duration(milliseconds: 220);

  /// Day bar fill and shrink: slower on purpose, so the change is legible.
  static const Duration bar = Duration(milliseconds: 450);
  static const Curve barCurve = Curves.easeInOut;
  static const Curve out = Curves.easeOutCubic;
  static const Curve inOut = Curves.easeInOutCubic;
  static const Curve inCurve = Curves.easeInCubic;

  /// Layout for [AnimatedSwitcher] — previous + current stacked.
  static Widget stackedSwitcher(Widget? current, List<Widget> previous) {
    return Stack(fit: StackFit.expand, children: [...previous, ?current]);
  }

  /// Cross-fade for [AnimatedSwitcher]. No empty frame between pages.
  static Widget fadeSwitch(Widget child, Animation<double> animation) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: inOut),
      child: child,
    );
  }

  /// Vertical slide + fade (replaces SharedAxisTransition.vertical).
  static Widget slideFadeSwitch(Widget child, Animation<double> animation) {
    final curved = CurvedAnimation(parent: animation, curve: out);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Active Paper colours. Prefer reading these during build under a workspace
/// [Theme]; [bind] swaps the active palette when the workspace theme changes.
abstract final class Paper {
  static PaperPalette _bound = PaperPalette.classic;

  /// Swap the active palette. Call from the workspace theme binder.
  static void bind(PaperPalette palette) {
    _bound = palette;
  }

  static Color get canvas => _bound.canvas;
  static Color get ink => _bound.ink;
  static Color get mute => _bound.mute;
  static Color get rule => _bound.rule;
  static Color get clay => _bound.clay;
  static Color get ochre => _bound.ochre;
  static Color get mist => _bound.mist;
  static Color get success => _bound.success;
  static Color get warning => _bound.warning;
  static Color get chipFace => _bound.chipFace;
  static Color get entryFace => _bound.entryFace;
  static Color get composeFace => _bound.composeFace;
  static Color get paletteWell => _bound.paletteWell;
  static Color get ledgerWell => _bound.ledgerWell;
  static Color get boardShadow => _bound.boardShadow;
  static Color get successSoft => _bound.successSoft;
}
