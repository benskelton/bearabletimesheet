import 'dart:async';
import 'dart:math' as math;

import 'package:bearabletimesheet/boot_images.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The bear (or the workspace icon). Static: an endless pulse kept Flutter
/// redrawing every frame, so the main thread never went idle.
class BearMark extends StatelessWidget {
  const BearMark({super.key, this.size = 88, this.heroTag, this.imageUrl});

  /// Header mark. Small enough to sit with the site or workspace name.
  static const double headerSize = 28;

  /// Same mark on a short or narrow window.
  static const double phoneHeaderSize = 20;

  final double size;

  /// When set, wraps the mark in a [Hero] for route transitions.
  final Object? heroTag;

  /// Workspace icon URL. When set, replaces the default bear asset.
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    Widget mark = SizedBox(
      width: size,
      height: size,
      child: _BearLogo(imageUrl: imageUrl),
    );
    final tag = heroTag;
    if (tag != null) {
      mark = Hero(
        tag: tag,
        child: Material(type: MaterialType.transparency, child: mark),
      );
    }
    return mark;
  }
}

class _BearLogo extends StatelessWidget {
  const _BearLogo({this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim();
    if (url != null && url.isNotEmpty) {
      final px = (MediaQuery.devicePixelRatioOf(context) * 64).round().clamp(
        32,
        256,
      );
      return Image.network(
        url,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        cacheWidth: px,
        cacheHeight: px,
        semanticLabel: Copy.workspaceIconAlt,
        // The slot stays blank until the file arrives. The bear is not a
        // stand-in for a mark the workspace has already chosen.
        loadingBuilder: (context, child, loading) {
          if (loading == null) return child;
          return const SizedBox.expand();
        },
        errorBuilder: (context, error, stack) => const _DefaultBear(),
      );
    }
    return const _DefaultBear();
  }
}

class _DefaultBear extends StatelessWidget {
  const _DefaultBear();

  @override
  Widget build(BuildContext context) {
    // Same provider (and cache key) that warmBootImages decodes.
    return Image(
      image: bearLogoImage(),
      fit: BoxFit.contain,
      filterQuality: FilterQuality.none,
      isAntiAlias: false,
      semanticLabel: Copy.bearAlt,
    );
  }
}

/// Loading mark: a ring of square pixels with a rotating head, and — when
/// there is room — a fine elapsed-seconds count in the centre.
class PixelSpinner extends StatefulWidget {
  const PixelSpinner({super.key, this.size = 40});

  static const Duration turn = Duration(milliseconds: 800);
  static const Duration countStep = Duration(seconds: 1);
  static const int ticks = 12;
  static const double pixel = 4;

  /// Below this, the ring is too small for a readable count (inline marks).
  static const double countMinSize = 32;

  final double size;

  /// Opacity of tick [i] when the head is at [t] (0..1).
  static double tickOpacity(int i, double t) {
    final phase = (i / ticks - t) % 1.0;
    return 0.14 + 0.86 * (1 - phase);
  }

  static bool showsCount(double size) => size >= countMinSize;

  static int countAt(Duration elapsed) => elapsed.inSeconds;

  static TextStyle countStyle(double size) => TextStyle(
    fontFamily: kBodyFontFamily,
    fontWeight: FontWeight.w300,
    fontSize: size * 0.25,
    height: 1,
    letterSpacing: 0.2,
    color: Paper.mute,
  );

  @override
  State<PixelSpinner> createState() => _PixelSpinnerState();
}

class _PixelSpinnerState extends State<PixelSpinner>
    with SingleTickerProviderStateMixin {
  var _count = 0;
  Timer? _countTimer;
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: PixelSpinner.turn,
  )..repeat();

  @override
  void initState() {
    super.initState();
    if (PixelSpinner.showsCount(widget.size)) {
      _countTimer = Timer.periodic(PixelSpinner.countStep, (_) {
        if (mounted) setState(() => _count++);
      });
    }
  }

  @override
  void dispose() {
    _countTimer?.cancel();
    _spin.dispose();
    super.dispose();
  }

  @override
  void reassemble() {
    super.reassemble();
    _spin
      ..duration = PixelSpinner.turn
      ..repeat();
  }

  @override
  Widget build(BuildContext context) {
    final ring = AnimatedBuilder(
      animation: _spin,
      builder: (context, child) {
        return Transform.rotate(
          angle: _spin.value * math.pi * 2,
          filterQuality: FilterQuality.none,
          child: child,
        );
      },
      child: CustomPaint(
        painter: const _PixelRingPainter(),
        size: Size.square(widget.size),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: PixelSpinner.showsCount(widget.size)
            ? Stack(
                alignment: Alignment.center,
                children: [
                  ring,
                  Text('$_count', style: PixelSpinner.countStyle(widget.size)),
                ],
              )
            : ring,
      ),
    );
  }
}

class _PixelRingPainter extends CustomPainter {
  const _PixelRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const ticks = PixelSpinner.ticks;
    const pixel = PixelSpinner.pixel;
    final origin = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - pixel;
    final paint = Paint()..isAntiAlias = false;
    for (var i = 0; i < ticks; i++) {
      final a = (i / ticks) * math.pi * 2 - math.pi / 2;
      paint.color = Paper.clay.withValues(
        alpha: PixelSpinner.tickOpacity(i, 0),
      );
      final x = (origin.dx + math.cos(a) * radius - pixel / 2).roundToDouble();
      final y = (origin.dy + math.sin(a) * radius - pixel / 2).roundToDouble();
      canvas.drawRect(Rect.fromLTWH(x, y, pixel, pixel), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The one loading state in the app: PixelSpinner dead centre of the
/// viewport, no copy. Matches the HTML boot placeholder in web/index.html,
/// so boot, sign-in and in-app loads look and sit the same.
class LoadingScene extends StatefulWidget {
  const LoadingScene({super.key});

  /// Same as [LoadingScene]; kept for the boot and sign-in call sites.
  const LoadingScene.bare({super.key});

  @override
  State<LoadingScene> createState() => _LoadingSceneState();
}

class _LoadingSceneState extends State<LoadingScene> {
  final _portal = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    // Paint on the root overlay so login, boot, and in-app loads all pin the
    // spinner to the same viewport centre, not the parent layout box.
    _portal.show();
    announceFirstScreen();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) =>
          const IgnorePointer(child: Center(child: PixelSpinner())),
      // Take no parent space so ListView and pane hosts do not shift; the
      // spinner lives on the overlay at a fixed viewport position.
      child: const SizedBox.shrink(),
    );
  }
}

/// Small inline busy mark for buttons and rows: the same PixelSpinner.
class InlineSpinner extends StatelessWidget {
  const InlineSpinner({super.key});

  @override
  Widget build(BuildContext context) => const PixelSpinner(size: 24);
}

class const EmptyScene({
  super.key,
  required final String message,
  final bool alert = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          const BearMark(size: 72),
          const SizedBox(height: 20),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: alert ? Paper.warning : Paper.mute),
          ),
        ],
      ),
    );
  }
}
