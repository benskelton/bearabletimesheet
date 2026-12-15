part of '../superadmin_screen.dart';

class _ReportRequestsPane extends ConsumerStatefulWidget {
  const _ReportRequestsPane();

  @override
  ConsumerState<_ReportRequestsPane> createState() =>
      _ReportRequestsPaneState();
}

class _ReportRequestsPaneState extends ConsumerState<_ReportRequestsPane> {
  List<ReportRequest> _rows = [];
  String? _error;
  bool _loading = true;
  final _busy = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    try {
      final rows = await ref.read(functionsApiProvider).listReportRequests();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = publicError(e);
        _loading = false;
      });
    }
  }

  Future<void> _setStatus(ReportRequest row, String status) {
    if (status == row.status) return Future.value();
    return runWhileBusyKey(
      context,
      busy: _busy,
      key: row.id,
      setState: setState,
      mounted: () => mounted,
      success: Copy.reportRequestUpdated,
      action: () async {
        await ref
            .read(functionsApiProvider)
            .setReportRequestStatus(requestId: row.id, status: status);
        await _reload();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingScene();
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 80),
      children: [
        Text(Copy.reportRequestsCaption, style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        if (_error case final error?)
          Text(error, style: TextStyle(color: Paper.warning)),
        if (_rows.isEmpty && _error == null)
          Text(Copy.reportRequestsEmpty, style: theme.textTheme.bodyMedium),
        for (final row in _rows)
          Padding(
            key: ValueKey('report-request-${row.id}'),
            padding: const EdgeInsets.only(bottom: 16),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Paper.rule),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            row.tenantName.isEmpty
                                ? row.tenantId
                                : row.tenantName,
                            style: theme.textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        DropdownButton<String>(
                          key: ValueKey('report-request-status-${row.id}'),
                          value: kReportRequestStatuses.contains(row.status)
                              ? row.status
                              : null,
                          hint: Text(row.status),
                          underline: const SizedBox.shrink(),
                          onChanged: _busy.contains(row.id)
                              ? null
                              : (v) {
                                  if (v != null) {
                                    unawaited(_setStatus(row, v));
                                  }
                                },
                          items: [
                            for (final s in kReportRequestStatuses)
                              DropdownMenuItem(
                                value: s,
                                child: Text(
                                  Copy.reportRequestStatusLabel(s),
                                  style: theme.textTheme.labelLarge,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (row.requesterEmail.isNotEmpty)
                          row.requesterEmail
                        else if (row.requesterUid.isNotEmpty)
                          row.requesterUid,
                        if (row.createdAt case final at?)
                          formatYmd(at.toLocal()),
                      ].join('  ·  '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Paper.mute,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(row.description),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
