import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// How long the invited-admin toast stays up.
const kAdminNoteToastDuration = Duration(seconds: 6);

/// Shows the invited-admin note once as a toast on the first visit to
/// [tenantId]. Asking the server marks it seen, so it never repeats.
/// Draws nothing itself.
class AdminNoteToast extends StatelessWidget {
  const AdminNoteToast({
    super.key,
    required this.tenantId,
    required this.child,
  });

  final String tenantId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Riverpod 3 pauses out-of-view consumers. The note must still fire when
    // this host's child has no size (tests) or is offstage.
    return TickerMode(
      enabled: true,
      child: _AdminNoteToast(tenantId: tenantId, child: child),
    );
  }
}

class _AdminNoteToast extends ConsumerStatefulWidget {
  const _AdminNoteToast({required this.tenantId, required this.child});

  final String tenantId;
  final Widget child;

  @override
  ConsumerState<_AdminNoteToast> createState() => _AdminNoteToastState();
}

class _AdminNoteToastState extends ConsumerState<_AdminNoteToast> {
  /// Tenant whose note has already been shown this visit.
  String? _shownFor;
  ProviderSubscription<AsyncValue<bool>>? _sub;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant _AdminNoteToast oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenantId != widget.tenantId) _attach();
  }

  void _attach() {
    _sub?.close();
    _sub = ref.listenManual(
      adminNoteProvider(widget.tenantId),
      _onNote,
      fireImmediately: true,
    );
  }

  void _onNote(AsyncValue<bool>? _, AsyncValue<bool> next) {
    if (_shownFor == widget.tenantId || next.value != true) return;
    _shownFor = widget.tenantId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showPaperToast(
        context,
        message: Copy.invitedAdminNote,
        duration: kAdminNoteToastDuration,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
