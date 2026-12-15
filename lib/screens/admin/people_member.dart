part of '../admin_screen.dart';

class _MemberCard extends ConsumerStatefulWidget {
  const _MemberCard({
    super.key,
    required this.member,
    required this.tenantId,
    required this.lastActiveAdmin,
  });
  final TenantMember member;
  final String tenantId;
  final bool lastActiveAdmin;

  @override
  ConsumerState<_MemberCard> createState() => _MemberCardState();
}

class _MemberCardState extends ConsumerState<_MemberCard> {
  bool _hoursOpen = false;
  var _busy = false;

  Future<void> _run(Future<void> Function() action) {
    return runWhileBusy(
      context,
      busy: _busy,
      setBusy: (v) => setState(() => _busy = v),
      mounted: () => mounted,
      action: action,
    );
  }

  @override
  Widget build(BuildContext context) {
    final member = widget.member;
    final tenantId = widget.tenantId;
    final lastActiveAdmin = widget.lastActiveAdmin;
    final statusHint = statusActionHint(
      lastActiveAdmin: lastActiveAdmin,
      isSelf: ref.watch(authUserProvider).value?.uid == member.uid,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Paper.rule)),
        ),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FieldRow(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: FieldWidth.email,
                    ),
                    child: Text(
                      member.email,
                      style: Theme.of(context).textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      textWidthBasis: TextWidthBasis.longestLine,
                    ),
                  ),
                  if (lastActiveAdmin)
                    Text(
                      Copy.soleAdmin,
                      key: ValueKey('role-${member.uid}'),
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    SegmentedButton<String>(
                      key: ValueKey('role-${member.uid}'),
                      showSelectedIcon: false,
                      style: sectionButtonStyle(context),
                      segments: const [
                        ButtonSegment(
                          value: 'worker',
                          label: Text(Copy.roleWorkerOption),
                        ),
                        ButtonSegment(
                          value: 'admin',
                          label: Text(Copy.roleAdminOption),
                        ),
                      ],
                      selected: {member.role},
                      onSelectionChanged: _busy
                          ? null
                          : (s) => _run(
                              () => ref
                                  .read(functionsApiProvider)
                                  .setMemberRole(
                                    tenantId: tenantId,
                                    uid: member.uid,
                                    role: s.first,
                                  ),
                            ),
                    ),
                  _hintWhenDisabled(
                    hint: statusHint,
                    child: OutlinedButton(
                      key: ValueKey('status-${member.uid}'),
                      onPressed: statusHint != null || _busy
                          ? null
                          : () => _run(() async {
                              final deactivating = member.status == 'active';
                              await ref
                                  .read(functionsApiProvider)
                                  .setMemberStatus(
                                    tenantId: tenantId,
                                    uid: member.uid,
                                    status: deactivating
                                        ? 'deactivated'
                                        : 'active',
                                  );
                              if (context.mounted && deactivating) {
                                showPaperToast(
                                  context,
                                  message: Copy.memberDeactivated,
                                );
                              }
                            }),
                      child: Text(
                        member.status == 'active'
                            ? Copy.deactivate
                            : Copy.activate,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    key: ValueKey('timezone-${member.uid}'),
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _editTimezone(context, ref, member),
                    child: Text(member.timezone),
                  ),
                  IconButton(
                    key: ValueKey('hours-toggle-${member.uid}'),
                    tooltip: _hoursOpen ? Copy.hideHours : Copy.showHours,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() => _hoursOpen = !_hoursOpen),
                    icon: Icon(
                      _hoursOpen ? Icons.expand_more : Icons.chevron_right,
                      size: 18,
                    ),
                  ),
                  for (final p
                      in (ref.watch(allProjectsProvider).value ?? []).where(
                        (p) => p.active,
                      ))
                    FilterChip(
                      label: Text(p.name),
                      selected: member.assignedProjectIds.contains(p.id),
                      onSelected: _busy
                          ? null
                          : (on) {
                              final next = [...member.assignedProjectIds];
                              if (on) {
                                next.add(p.id);
                              } else {
                                next.remove(p.id);
                              }
                              unawaited(
                                _run(
                                  () => ref
                                      .read(functionsApiProvider)
                                      .setAssignments(
                                        tenantId: tenantId,
                                        uid: member.uid,
                                        assignedProjectIds: next,
                                      ),
                                ),
                              );
                            },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              _MemberRatesRow(uid: member.uid, tenantId: tenantId),
              if (_hoursOpen) ...[
                const SizedBox(height: 8),
                _ExpectedEditor(
                  key: ValueKey('expected-editor-${member.uid}'),
                  member: member,
                  enabled: !_busy,
                  onSave: (minutes) => _run(
                    () => ref
                        .read(functionsApiProvider)
                        .setExpectedHours(
                          tenantId: tenantId,
                          uid: member.uid,
                          expectedMinutes: minutes,
                        ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Widget _hintWhenDisabled({required String? hint, required Widget child}) {
  if (hint == null) return child;
  return Tooltip(
    message: hint,
    child: Listener(behavior: HitTestBehavior.opaque, child: child),
  );
}

Future<void> _editTimezone(
  BuildContext context,
  WidgetRef ref,
  TenantMember member,
) async {
  final next = await showCalmDialog<String>(
    context: context,
    builder: (context) => _TimezoneDialog(initial: member.timezone),
  );
  if (next == null || next.isEmpty) return;
  if (!knownTimeZone(next)) {
    if (context.mounted) {
      showPaperToast(
        context,
        message: Copy.unknownTimezone,
        kind: PaperToastKind.warning,
      );
    }
    return;
  }
  if (!context.mounted) return;
  await runWithToast(context, () async {
    await ref.read(tenantRepoProvider)?.setMemberTimezone(member.uid, next);
  });
}
