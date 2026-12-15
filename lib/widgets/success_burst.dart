import 'package:bearabletimesheet/motion.dart';
import 'package:material_ui/material_ui.dart';

/// A brief scale pop. Plays once when [play] becomes true; instant (no pop)
/// under reduced motion.
class SuccessBurst extends StatefulWidget {
  const SuccessBurst({
    super.key,
    required this.child,
    this.play = false,
  });

  final Widget child;
  final bool play;

  @override
  State<SuccessBurst> createState() => _SuccessBurstState();
}

class _SuccessBurstState extends State<SuccessBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.pop,
  );

  @override
  void initState() {
    super.initState();
    if (widget.play) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.forward(from: 0);
      });
    }
  }

  @override
  void didUpdateWidget(SuccessBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.play && !oldWidget.play) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = MediaQuery.disableAnimationsOf(context)
            ? 0.0
            : _controller.value;
        final pop = _popScale(t);
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [Transform.scale(scale: pop, child: child)],
        );
      },
      child: widget.child,
    );
  }
}

double _popScale(double t) {
  if (t == 0) return 1;
  if (t < 0.38) {
    return 1.0 + Curves.easeOutCubic.transform(t / 0.38) * 0.16;
  }
  final back = ((t - 0.38) / 0.32).clamp(0.0, 1.0);
  return 1.16 - Curves.easeInOutCubic.transform(back) * 0.16;
}
