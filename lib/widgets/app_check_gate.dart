import 'package:bearabletimesheet/app_check.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:material_ui/material_ui.dart';

/// Holds the signed-in tree on the loading scene until [appCheckReady].
/// Already complete in tests and the emulator, so it costs one frame at most.
class AppCheckGate extends StatelessWidget {
  const AppCheckGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => appCheckIsReady
      ? child
      : FutureBuilder<void>(
          future: appCheckReady,
          builder: (context, snap) =>
              snap.connectionState == ConnectionState.done
              ? child
              : const Scaffold(body: LoadingScene.bare()),
        );
}
