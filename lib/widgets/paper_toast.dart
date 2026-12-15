import 'dart:async';

import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/success_burst.dart';
import 'package:material_ui/material_ui.dart';

enum PaperToastKind { success, warning, neutral }

const _briefToast = Duration(seconds: 3);

/// A toast with a button stays long enough to reach it. At 5-6s a live Undo
/// often landed after the toast had gone, and the click did nothing.
const _actionToast = Duration(seconds: 10);

/// Long lines wrap here. Short ones ("Noted.") stay only as wide as the words.
const _toastMaxWidth = 480.0;

OverlayEntry? _activeToast;

void showPaperToast(
  BuildContext context, {
  required String message,
  PaperToastKind kind = PaperToastKind.neutral,
  SnackBarAction? action,
  Duration? duration,
  bool clear = false,
}) {
  if (clear) {
    _dismissToast();
    ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
  }

  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay != null) {
    _showOverlayToast(
      overlay,
      message: message,
      kind: kind,
      action: action,
      duration: duration ?? (action == null ? _briefToast : _actionToast),
    );
    return;
  }

  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final keyboard = EdgeInsets.fromViewPadding(
    View.of(context).viewInsets,
    View.of(context).devicePixelRatio,
  ).bottom;
  // SnackBar itself is a full-width bar. Keep it clear and draw the same
  // content-sized card the overlay uses.
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: const Color(0x00000000),
      elevation: 0,
      padding: EdgeInsets.zero,
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.only(bottom: 16 + keyboard),
      shape: const RoundedRectangleBorder(),
      clipBehavior: Clip.none,
      duration: duration ?? (action == null ? _briefToast : _actionToast),
      persist: false,
      content: _centeredToast(
        _ToastCard(
          message: message,
          kind: kind,
          action: action,
          onAction: action == null
              ? null
              : () {
                  messenger.hideCurrentSnackBar();
                  action.onPressed();
                },
        ),
      ),
    ),
  );
}

(Color, Color) _colors(PaperToastKind kind) => switch (kind) {
  PaperToastKind.success => (Paper.success, Paper.canvas),
  PaperToastKind.warning => (Paper.warning, Paper.canvas),
  PaperToastKind.neutral => (Paper.ink, Paper.canvas),
};

Widget _toastBody(String message, PaperToastKind kind, Color fg) {
  final text = Text(message, style: TextStyle(color: fg));
  if (kind == PaperToastKind.success) {
    return SuccessBurst(play: true, child: text);
  }
  return text;
}

/// Centers a toast and lets it stay only as wide as its words, up to
/// [_toastMaxWidth].
Widget _centeredToast(Widget child) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _toastMaxWidth),
        child: child,
      ),
    ),
  );
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({
    required this.message,
    required this.kind,
    this.action,
    this.onAction,
  });

  final String message;
  final PaperToastKind kind;
  final SnackBarAction? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _colors(kind);
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      color: bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: _toastBody(message, kind, fg)),
            if (action != null) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(foregroundColor: fg),
                child: Text(action!.label),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

void _dismissToast() {
  _activeToast?.remove();
  _activeToast = null;
}

void _showOverlayToast(
  OverlayState overlay, {
  required String message,
  required PaperToastKind kind,
  required Duration duration,
  SnackBarAction? action,
}) {
  _dismissToast();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _PaperToastBanner(
      message: message,
      kind: kind,
      duration: duration,
      action: action,
      onClosed: () {
        if (_activeToast == entry) {
          entry.remove();
          _activeToast = null;
        }
      },
    ),
  );
  _activeToast = entry;
  overlay.insert(entry);
}

class _PaperToastBanner extends StatefulWidget {
  const _PaperToastBanner({
    required this.message,
    required this.kind,
    required this.duration,
    required this.onClosed,
    this.action,
  });

  final String message;
  final PaperToastKind kind;
  final Duration duration;
  final SnackBarAction? action;
  final VoidCallback onClosed;

  @override
  State<_PaperToastBanner> createState() => _PaperToastBannerState();
}

class _PaperToastBannerState extends State<_PaperToastBanner> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, widget.onClosed);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 16 + bottom,
      child: _centeredToast(
        _ToastCard(
          message: widget.message,
          kind: widget.kind,
          action: widget.action,
          onAction: widget.action == null
              ? null
              : () {
                  _timer?.cancel();
                  final action = widget.action!;
                  widget.onClosed();
                  action.onPressed();
                },
        ),
      ),
    );
  }
}

/// Runs [action] and toasts [publicError] on failure. No toast if it succeeds
/// unless [success] is set.
Future<void> runWithToast(
  BuildContext context,
  Future<void> Function() action, {
  String? success,
}) async {
  try {
    await action();
    if (success != null && context.mounted) {
      showPaperToast(context, message: success, kind: PaperToastKind.success);
    }
  } catch (e) {
    if (context.mounted) {
      showPaperToast(
        context,
        message: publicError(e),
        kind: PaperToastKind.warning,
      );
    }
  }
}

/// Skips if already busy; otherwise marks busy, runs [runWithToast], then clears.
Future<void> runWhileBusy(
  BuildContext context, {
  required bool busy,
  required void Function(bool busy) setBusy,
  // A getter, not a bool: it is read after the action, when the caller may
  // have gone (a bool would still say true).
  required bool Function() mounted,
  required Future<void> Function() action,
  String? success,
}) async {
  if (busy) return;
  setBusy(true);
  try {
    await runWithToast(context, action, success: success);
  } finally {
    if (mounted()) setBusy(false);
  }
}

/// Like [runWhileBusy] for a set of row keys (e.g. one busy flag per tenant).
Future<void> runWhileBusyKey(
  BuildContext context, {
  required Set<String> busy,
  required String key,
  required void Function(VoidCallback fn) setState,
  // A getter, not a bool: it is read after the action, when the caller may
  // have gone (a bool would still say true).
  required bool Function() mounted,
  required Future<void> Function() action,
  String? success,
}) async {
  if (busy.contains(key)) return;
  setState(() => busy.add(key));
  try {
    await runWithToast(context, action, success: success);
  } finally {
    if (mounted()) setState(() => busy.remove(key));
  }
}
