import 'package:bearabletimesheet/motion.dart';
import 'package:material_ui/material_ui.dart';

/// Soft warm wallpaper — solid paper with a subtle wash.
Widget paperWallpaper({Widget? child}) {
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Paper.canvas, Paper.chipFace, Paper.mist],
        stops: const [0.0, 0.55, 1.0],
      ),
    ),
    child: child ?? const SizedBox.expand(),
  );
}

/// Shared Material chrome for Paper screens (replaces former glass scaffold).
class PaperScaffold extends StatelessWidget {
  const PaperScaffold({super.key, required this.body, this.appBar});

  final Widget body;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Paper.canvas,
      appBar: appBar,
      body: paperWallpaper(child: body),
    );
  }
}
