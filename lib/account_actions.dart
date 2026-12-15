import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/theme_cache.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/calm_dialog.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shared account destructive / session actions used by the shell menu and
/// the profile screen so confirm + blocked wait + toasts stay in one place.

Future<void> signOutAccount(
  BuildContext context,
  WidgetRef ref, {
  bool popRoute = false,
}) async {
  try {
    await ref.read(firebaseAuthProvider).signOut();
    forgetWorkspaceIcon();
    if (!context.mounted) return;
    showPaperToast(
      context,
      message: Copy.signedOut,
      kind: PaperToastKind.success,
    );
    if (popRoute) await Navigator.of(context).maybePop();
  } catch (e) {
    if (!context.mounted) return;
    showPaperToast(
      context,
      message: publicError(e),
      kind: PaperToastKind.warning,
    );
  }
}

Future<void> leaveWorkspaceAccount(
  BuildContext context,
  WidgetRef ref,
  String tenantId, {
  bool popRoute = false,
}) async {
  final ok = await confirmCalm(context, message: Copy.leaveConfirm);
  if (!ok || !context.mounted) return;
  try {
    await runBlockedAction(
      context,
      () => ref.read(functionsApiProvider).leaveWorkspace(tenantId: tenantId),
    );
  } catch (e) {
    if (!context.mounted) return;
    showPaperToast(
      context,
      message: publicError(e),
      kind: PaperToastKind.warning,
    );
    return;
  }
  ref.invalidate(sessionProvider);
  if (!context.mounted) return;
  showPaperToast(
    context,
    message: Copy.leftWorkspace,
    kind: PaperToastKind.success,
  );
  if (popRoute) await Navigator.of(context).maybePop();
}

Future<void> deleteAccountAction(BuildContext context, WidgetRef ref) async {
  final ok = await confirmCalm(context, message: Copy.deleteConfirm);
  if (!ok || !context.mounted) return;
  try {
    await runBlockedAction(
      context,
      () => ref.read(functionsApiProvider).deleteAccount(),
    );
  } catch (e) {
    if (!context.mounted) return;
    showPaperToast(
      context,
      message: publicError(e),
      kind: PaperToastKind.warning,
    );
    return;
  }
  if (!context.mounted) return;
  showPaperToast(
    context,
    message: Copy.accountDeleted,
    kind: PaperToastKind.success,
  );
  await ref.read(firebaseAuthProvider).signOut();
  forgetWorkspaceIcon();
}

Future<void> runBlockedAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  final nav = Navigator.of(context, rootNavigator: true);
  nav.push(
    DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Paper.canvas.withValues(alpha: 0.92),
      builder: (_) => const PopScope(
        canPop: false,
        child: LoadingScene(key: ValueKey('blocking-wait')),
      ),
    ),
  );
  try {
    await action();
  } finally {
    if (context.mounted && nav.canPop()) nav.pop();
  }
}
