part of '../admin_screen.dart';

class _PeoplePane extends ConsumerStatefulWidget {
  const _PeoplePane();

  @override
  ConsumerState<_PeoplePane> createState() => _PeoplePaneState();
}

class _PeoplePaneState extends ConsumerState<_PeoplePane> {
  final _email = TextEditingController();
  final _emailFocus = FocusNode();
  final _filter = TextEditingController();
  final _inviteBilling = TextEditingController();
  final _invitePay = TextEditingController();
  String _role = 'worker';
  final _inviteProjects = <String>{};
  final _inviteExpected = Map<String, int>.from(kDefaultExpectedMinutes);
  bool _seededInviteProject = false;
  bool _inviteProjectsTouched = false;
  InvitePattern? _sessionInvite;
  var _inviteHoursStamp = 0;
  var _inviting = false;

  @override
  void initState() {
    super.initState();
    final seeded = emulatorQuery('inv');
    if (seeded != null && seeded.contains('@')) {
      _email.text = seeded;
    }
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onJump(ref.read(adminJumpProvider)),
    );
  }

  /// Checklist "invite someone": focus the invite email.
  void _onJump(AdminJumpTarget? target) {
    if (!mounted || target != AdminJumpTarget.invite) return;
    _emailFocus.requestFocus();
    ref.read(adminJumpProvider.notifier).clear();
  }

  @override
  void dispose() {
    _email.dispose();
    _emailFocus.dispose();
    _filter.dispose();
    _inviteBilling.dispose();
    _invitePay.dispose();
    super.dispose();
  }

  Future<void> _inviteMember({
    required String tenantId,
    required List<TenantMember> members,
    required List<TenantInvite> invites,
  }) async {
    if (_inviting) return;
    final conflict = inviteConflict(
      email: _email.text,
      members: members,
      invites: invites,
    );
    if (conflict != null) {
      showPaperToast(
        context,
        message: conflict,
        kind: PaperToastKind.warning,
        clear: true,
      );
      return;
    }
    final rates = _readRates(context, _inviteBilling, _invitePay);
    if (rates == null) return;
    setState(() => _inviting = true);
    try {
      final api = ref.read(functionsApiProvider);
      final emailSent = await api.inviteMember(
        tenantId: tenantId,
        email: _email.text.trim(),
        role: _role,
        assignedProjectIds: _inviteProjects.toList(),
        expectedMinutes: Map<String, int>.from(_inviteExpected),
        billingRateCents: rates.billing,
        payRateCents: rates.pay,
      );
      if (!mounted) return;
      setState(() {
        _sessionInvite = InvitePattern(
          expectedMinutes: Map<String, int>.from(_inviteExpected),
          assignedProjectIds: _inviteProjects.toList(),
        );
        _email.clear();
        _inviteBilling.clear();
        _invitePay.clear();
      });
      _emailFocus.requestFocus();
      if (!context.mounted) return;
      showPaperToast(
        context,
        message: emailSent ? Copy.inviteSent : Copy.inviteSavedNoEmail,
        kind: emailSent ? PaperToastKind.success : PaperToastKind.warning,
      );
    } catch (e) {
      if (context.mounted) {
        showPaperToast(
          context,
          message: publicError(e),
          kind: PaperToastKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  void _applyInvitePattern(
    InvitePattern pattern, {
    Iterable<String> activeIds = const [],
  }) {
    final keep = activeIds.isEmpty
        ? pattern.assignedProjectIds
        : pattern.assignedProjectIds.where(activeIds.contains);
    setState(() {
      _inviteExpected
        ..clear()
        ..addAll(kDefaultExpectedMinutes)
        ..addAll(pattern.expectedMinutes);
      _inviteProjects
        ..clear()
        ..addAll(keep);
      _inviteProjectsTouched = true;
      _inviteHoursStamp++;
      _email.clear();
    });
    _emailFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(adminJumpProvider, (_, next) => _onJump(next));
    final repo = ref.watch(tenantRepoProvider);
    if (repo == null) return const LoadingScene();
    final members = ref.watch(membersProvider).value ?? [];
    final invites = ref.watch(invitesProvider).value ?? [];
    final projects = (ref.watch(allProjectsProvider).value ?? []).where(
      (p) => p.active,
    );
    final visible = membersMatchingEmail(members, _filter.text);
    final visibleInvites = invitesMatchingEmail(invites, _filter.text);
    final invitePattern = lastInvitePattern(
      session: _sessionInvite,
      members: members,
      selfUid: ref.watch(authUserProvider).value?.uid,
    );
    final seedProject = emulatorQuery('p');
    if (!_seededInviteProject && seedProject != null) {
      final match = projects.where((p) => p.name == seedProject).firstOrNull;
      if (match != null) {
        _seededInviteProject = true;
        _inviteProjectsTouched = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() => _inviteProjects.add(match.id));
          }
        });
      }
    } else if (!_inviteProjectsTouched) {
      // A new person may log every active project until the chips are changed.
      final ids = [for (final project in projects) project.id];
      final same =
          _inviteProjects.length == ids.length &&
          ids.every(_inviteProjects.contains);
      if (!same) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _inviteProjectsTouched) return;
          setState(() {
            _inviteProjects
              ..clear()
              ..addAll(ids);
          });
        });
      }
    }
    return ListView(
      // Room above the first field so its floating label is not clipped.
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
      children: [
        const _WorkspaceCurrency(),
        _InviteRow(
          label: Copy.inviteCaption,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CappedField(
                width: FieldWidth.email,
                child: TextField(
                  key: const ValueKey('invite-email'),
                  controller: _email,
                  focusNode: _emailFocus,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  enableIMEPersonalizedLearning: false,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _inviting
                      ? null
                      : (_) => _inviteMember(
                          tenantId: repo.tenantId,
                          members: members,
                          invites: invites,
                        ),
                  decoration: const InputDecoration(
                    labelText: Copy.inviteEmail,
                  ),
                ),
              ),
              SegmentedButton<String>(
                key: const ValueKey('invite-role'),
                showSelectedIcon: false,
                style: sectionButtonStyle(context),
                segments: const [
                  ButtonSegment(value: 'worker', label: Text(Copy.roleWorkerOption)),
                  ButtonSegment(value: 'admin', label: Text(Copy.roleAdminOption)),
                ],
                selected: {_role},
                onSelectionChanged: (s) => setState(() => _role = s.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _InviteRow(
          label: Copy.expectedWeekdayHours,
          child: _ExpectedHoursRow(
            key: ValueKey('invite-hours-$_inviteHoursStamp'),
            minutes: _inviteExpected,
            keyPrefix: 'invite-hours',
          ),
        ),
        const SizedBox(height: 16),
        _InviteRow(
          label: Copy.inviteRates,
          child: _RateFields(
            keyPrefix: 'invite-rates',
            billing: _inviteBilling,
            pay: _invitePay,
            enabled: !_inviting,
          ),
        ),
        const SizedBox(height: 16),
        _InviteRow(
          label: Copy.assignProjects,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final p in projects)
                FilterChip(
                  key: ValueKey('invite-project-${p.name}'),
                  label: Text(p.name),
                  selected: _inviteProjects.contains(p.id),
                  onSelected: (on) {
                    setState(() {
                      _inviteProjectsTouched = true;
                      if (on) {
                        _inviteProjects.add(p.id);
                      } else {
                        _inviteProjects.remove(p.id);
                      }
                    });
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Actions sit in one place, right-aligned on their own row.
        Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              if (invitePattern == null)
                const Tooltip(
                  message: Copy.sameAsLastEmpty,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    child: OutlinedButton(
                      onPressed: null,
                      child: Text(Copy.sameAsLast),
                    ),
                  ),
                )
              else
                OutlinedButton(
                  key: const ValueKey('same-as-last'),
                  onPressed: () => _applyInvitePattern(
                    invitePattern,
                    activeIds: projects.map((p) => p.id),
                  ),
                  child: const Text(Copy.sameAsLast),
                ),
              FilledButton(
                key: const ValueKey('invite-member'),
                onPressed: _inviting
                    ? null
                    : () => _inviteMember(
                        tenantId: repo.tenantId,
                        members: members,
                        invites: invites,
                      ),
                child: const Text(Copy.invite),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Divider(height: 1, thickness: 1),
        const SizedBox(height: 20),
        CappedField(
          width: FieldWidth.email,
          child: TextField(
            key: const ValueKey('people-email-filter'),
            controller: _filter,
            onChanged: (_) => setState(() {}),
            keyboardType: TextInputType.emailAddress,
            enableIMEPersonalizedLearning: false,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(labelText: Copy.findByEmail),
          ),
        ),
        const SizedBox(height: 16),
        if (visible.isEmpty &&
            visibleInvites.isEmpty &&
            _filter.text.trim().isNotEmpty)
          Text(Copy.noEmailMatch, style: Theme.of(context).textTheme.bodySmall)
        else ...[
          for (final m in visible)
            _MemberCard(
              key: ValueKey(m.uid),
              member: m,
              tenantId: repo.tenantId,
              lastActiveAdmin: m.isLastActiveAdminAmong(members),
            ),
          for (final invite in visibleInvites)
            _InviteCard(
              key: ValueKey('invite-${invite.id}'),
              invite: invite,
              tenantId: repo.tenantId,
            ),
        ],
        ...adminFavouritesScrollTrail(context),
      ],
    );
  }
}

/// One row of the invite form: a fixed label column, vertically centred on
/// its fields, so every row's fields start at the same x. Narrow screens put
/// the label above.
class _InviteRow extends StatelessWidget {
  const _InviteRow({required this.label, required this.child});

  final String label;
  final Widget child;

  static const labelWidth = 200.0;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Paper.mute),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [text, const SizedBox(height: 10), child],
          );
        }
        return Row(
          children: [
            SizedBox(width: labelWidth, child: text),
            const SizedBox(width: 12),
            Expanded(child: child),
          ],
        );
      },
    );
  }
}
