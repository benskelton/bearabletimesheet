import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/theme_cache.dart';
import 'package:bearabletimesheet/platform/web_paste.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/router.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Glass-safe frame. A short or narrow window caps type at 12pt.
/// The text scaler is left alone, so a larger system size still grows it.
Widget bearableBuilder(BuildContext context, Widget? child) {
  final content = Material(
    type: MaterialType.transparency,
    child: child ?? const SizedBox.shrink(),
  );
  final framed = !smallLayout(MediaQuery.sizeOf(context))
      ? content
      : Theme(data: phoneTheme(Theme.of(context)), child: content);
  return WebPaste(child: framed);
}

class BearableApp extends ConsumerWidget {
  const BearableApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(goRouterProvider);
    final palette = ref.watch(workspacePaletteProvider);
    Paper.bind(palette);
    paintThemeSurface(palette);
    return MaterialApp.router(
      title: Copy.appName,
      debugShowCheckedModeBanner: false,
      theme: paperTheme(palette),
      // A correction must not tween through Classic on the way.
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
      // Text under glass needs a Material ancestor (avoids yellow underlines).
      builder: bearableBuilder,
    );
  }
}
