import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:material_ui/material_ui.dart';

Future<T?> showCalmDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: Paper.ink.withValues(alpha: 0.28),
    transitionDuration: Motion.page,
    pageBuilder: (context, animation, secondary) => builder(context),
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(parent: animation, curve: Motion.out);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.98, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Simple cancel / confirm. Returns true only when confirm is pressed.
Future<bool> confirmCalm(
  BuildContext context, {
  required String message,
  String cancelLabel = Copy.cancel,
  String confirmLabel = Copy.confirm,
  Key? cancelKey,
  Key? confirmKey,
}) async {
  final result = await showCalmDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text(message, style: Theme.of(context).textTheme.titleMedium),
        actions: [
          TextButton(
            key: cancelKey,
            onPressed: () => Navigator.pop(context, false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.pop(context, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result == true;
}

class const CalmAlert({
  super.key,
  required final String title,
  required final String body,
  required final List<Widget> actions,
  final Widget? below,

  /// Replaces the plain [body] text when set (e.g. text with links).
  final Widget? content,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title, style: Theme.of(context).textTheme.headlineSmall),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            content ?? Text(body),
            if (below != null) ...[const SizedBox(height: 12), below!],
          ],
        ),
      ),
      actions: actions,
    );
  }
}
