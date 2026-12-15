part of '../superadmin_screen.dart';

class _SupportRead extends ConsumerStatefulWidget {
  const _SupportRead({required this.tenantId, required this.tenantName});
  final String tenantId;
  final String tenantName;

  @override
  ConsumerState<_SupportRead> createState() => _SupportReadState();
}

class _SupportReadState extends ConsumerState<_SupportRead> {
  final _busy = <String>{};

  Future<void> _promote(TenantMember member) async {
    if (_busy.contains(member.uid)) return;
    setState(() => _busy.add(member.uid));
    try {
      await runWithToast(
        context,
        () => ref
            .read(functionsApiProvider)
            .promoteTenantAdmin(
              tenantId: widget.tenantId,
              uid: member.uid,
              admin: member.role != 'admin',
            ),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(member.uid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = calendarToday(browserTimeZone());
    final start = formatYmd(addDays(today, -14));
    final end = formatYmd(today);
    final members =
        ref.watch(supportMembersProvider(widget.tenantId)).value ?? [];
    final entries =
        ref
            .watch(
              supportEntriesProvider((
                tenantId: widget.tenantId,
                start: start,
                end: end,
              )),
            )
            .value ??
        [];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            Copy.supportReadTitle(widget.tenantName),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final m in members)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FieldRow(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: FieldWidth.email,
                        ),
                        child: Text(m.email, overflow: TextOverflow.ellipsis),
                      ),
                      Text(
                        m.role,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        m.status,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      TextButton(
                        onPressed: _busy.contains(m.uid)
                            ? null
                            : () => _promote(m),
                        child: Text(
                          m.role == 'admin'
                              ? Copy.demoteToWorker
                              : Copy.promoteToAdmin,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final size = MediaQuery.sizeOf(context);
              final stacked =
                  constraints.maxWidth < PageWidth.compact || smallLayout(size);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final e in entries.take(40))
                    stacked
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '${e.workDate}  ·  ${e.uid}  ·  ${e.projectName}  ·  ${formatDurationMinutes(e.durationMinutes)}  ·  ${e.description}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 100,
                                  child: Text(
                                    e.workDate,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    e.projectName,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                                SizedBox(
                                  width: 56,
                                  child: Text(
                                    formatDurationMinutes(e.durationMinutes),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    e.description,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
