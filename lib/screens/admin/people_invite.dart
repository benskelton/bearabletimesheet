part of '../admin_screen.dart';

class _InviteCard extends ConsumerStatefulWidget {
  const _InviteCard({super.key, required this.invite, required this.tenantId});

  final TenantInvite invite;
  final String tenantId;

  @override
  ConsumerState<_InviteCard> createState() => _InviteCardState();
}

class _InviteCardState extends ConsumerState<_InviteCard> {
  var _busy = false;

  Future<void> _inviteAgain() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final emailSent = await ref
          .read(functionsApiProvider)
          .resendInvite(tenantId: widget.tenantId, email: widget.invite.email);
      if (!mounted) return;
      showPaperToast(
        context,
        message: emailSent ? Copy.inviteSent : Copy.inviteSavedNoEmail,
        kind: emailSent ? PaperToastKind.success : PaperToastKind.warning,
      );
    } catch (e) {
      if (mounted) {
        showPaperToast(
          context,
          message: publicError(e),
          kind: PaperToastKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final invite = widget.invite;
    final roleLabel = invite.role == 'admin' ? Copy.roleAdmin : Copy.roleWorker;
    final expired = invite.isExpired(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Paper.rule)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: FieldRow(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: FieldWidth.email),
                child: Text(
                  invite.email,
                  style: Theme.of(context).textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  textWidthBasis: TextWidthBasis.longestLine,
                ),
              ),
              Text(
                expired ? Copy.inviteExpired : Copy.invited,
                key: ValueKey('invite-status-${invite.id}'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: expired ? Paper.warning : null),
              ),
              Text(
                roleLabel,
                key: ValueKey('invite-role-${invite.id}'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Paper.mute),
              ),
              if (invite.isPending)
                OutlinedButton(
                  key: ValueKey('invite-again-${invite.id}'),
                  onPressed: _busy ? null : _inviteAgain,
                  child: const Text(Copy.inviteAgain),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
