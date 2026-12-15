part of '../superadmin_screen.dart';

class _AffiliatesPane extends ConsumerStatefulWidget {
  const _AffiliatesPane();

  @override
  ConsumerState<_AffiliatesPane> createState() => _AffiliatesPaneState();
}

class _AffiliatesPaneState extends ConsumerState<_AffiliatesPane> {
  List<AffiliateTool> _tools = [];
  List<AffiliateSuggestion> _queue = [];
  String? _error;
  var _loading = true;
  var _testing = false;
  var _saving = false;
  String? _editingId;
  final _name = TextEditingController();
  final _blurb = TextEditingController();
  final _url = TextEditingController();
  final _logo = TextEditingController();
  final _mergeQuery = <String, String>{};
  late ClickRange _clickRange = defaultClickRange(DateTime.now());
  Map<String, int>? _clicks;
  String? _clicksError;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _loadClicks() async {
    final range = _clickRange;
    setState(() => _clicksError = null);
    try {
      final counts = await ref
          .read(functionsApiProvider)
          .affiliateClickCounts(
            start: formatYmd(range.start),
            end: formatYmd(range.end),
          );
      if (!mounted || range != _clickRange) return;
      setState(() => _clicks = counts);
    } catch (_) {
      if (!mounted) return;
      setState(() => _clicksError = Copy.affiliatesClicksFailed);
    }
  }

  Future<void> _pickClickRange() async {
    final today = defaultClickRange(DateTime.now()).end;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.utc(2025),
      lastDate: today,
      initialDateRange: DateTimeRange(
        start: _clickRange.start,
        end: _clickRange.end,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _clickRange = (
        start: DateTime.utc(
          picked.start.year,
          picked.start.month,
          picked.start.day,
        ),
        end: DateTime.utc(picked.end.year, picked.end.month, picked.end.day),
      );
      _clicks = null;
    });
    await _loadClicks();
  }

  @override
  void dispose() {
    _name.dispose();
    _blurb.dispose();
    _url.dispose();
    _logo.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref.read(functionsApiProvider).listAffiliateAdmin();
      if (!mounted) return;
      setState(() {
        _tools = result.tools;
        _queue = result.queue;
        _loading = false;
      });
      unawaited(_loadClicks());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = publicError(e);
        _loading = false;
      });
    }
  }

  void _edit(AffiliateTool tool) {
    setState(() {
      _editingId = tool.id;
      _name.text = tool.name;
      _blurb.text = tool.blurb;
      _url.text = tool.affiliateUrl;
      _logo.text = tool.logoUrl;
    });
  }

  Future<void> _save({bool archive = false}) async {
    final id = _editingId;
    if (id == null || _saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(functionsApiProvider)
          .saveAffiliateTool(
            toolId: id,
            name: _name.text.trim(),
            blurb: _blurb.text.trim(),
            affiliateUrl: _url.text.trim(),
            logoUrl: _logo.text.trim(),
            archived: archive,
          );
      if (!mounted) return;
      showPaperToast(
        context,
        message: archive
            ? Copy.affiliatesArchivedSnack
            : Copy.affiliatesSavedSnack,
        kind: PaperToastKind.success,
      );
      setState(() => _editingId = null);
      await _reload();
    } catch (e) {
      if (mounted) {
        showPaperToast(
          context,
          message: publicError(e),
          kind: PaperToastKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _moderate(
    AffiliateSuggestion suggestion, {
    required String action,
    String mergeInto = '',
  }) async {
    try {
      await ref
          .read(functionsApiProvider)
          .moderateAffiliateSuggestion(
            suggestionId: suggestion.id,
            action: action,
            mergeIntoToolId: mergeInto,
            name: suggestion.rawName,
            affiliateUrl: suggestion.rawUrl,
          );
      if (!mounted) return;
      final message = switch (action) {
        'approve' => Copy.affiliatesApprovedSnack,
        'reject' => Copy.affiliatesRejectedSnack,
        'merge' => Copy.affiliatesMergedSnack,
        _ => Copy.affiliatesSavedSnack,
      };
      showPaperToast(context, message: message, kind: PaperToastKind.success);
      await _reload();
    } catch (e) {
      if (mounted) {
        showPaperToast(
          context,
          message: publicError(e),
          kind: PaperToastKind.warning,
        );
      }
    }
  }

  Future<void> _testLinks() async {
    setState(() => _testing = true);
    try {
      final result = await ref.read(functionsApiProvider).testAffiliateLinks();
      if (!mounted) return;
      final live = result.results.where((t) => t.linkStatus == 'live').length;
      // Six seconds, not three: the check answers in a blink and the brief
      // toast was gone before anyone looked.
      showPaperToast(
        context,
        message: result.checked + result.unanswered == 0
            ? Copy.affiliatesTestLinksNone
            : Copy.affiliatesTestLinksDone(
                live: live,
                broken: result.checked - live,
                unanswered: result.unanswered,
              ),
        kind: result.unanswered > 0
            ? PaperToastKind.neutral
            : PaperToastKind.success,
        duration: const Duration(seconds: 6),
      );
      await _reload();
    } catch (e) {
      if (mounted) {
        showPaperToast(
          context,
          message: Copy.affiliatesTestLinksFailed,
          kind: PaperToastKind.warning,
          duration: const Duration(seconds: 6),
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  String _statusLabel(String status) => switch (status) {
    'live' => Copy.affiliatesLinkLive,
    'broken' => Copy.affiliatesLinkBroken,
    _ => Copy.affiliatesLinkUnknown,
  };

  List<AffiliateTool> _mergeMatches(String query) {
    final q = query.trim().toLowerCase();
    return [
      for (final t in _tools)
        if (!t.archived && (q.isEmpty || t.name.toLowerCase().contains(q))) t,
    ].take(8).toList();
  }

  /// Live tools, most votes first, then most clicks, then by name.
  List<AffiliateTool> _byVotesThenClicks() {
    int clicks(AffiliateTool t) => _clicks?[t.id] ?? 0;
    return [
      for (final t in _tools)
        if (!t.archived) t,
    ]..sort((a, b) {
      final v = b.votes.compareTo(a.votes);
      if (v != 0) return v;
      final c = clicks(b).compareTo(clicks(a));
      if (c != 0) return c;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingScene();
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 80),
      children: [
        Text(Copy.affiliatesCaption, style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        if (_error case final error?)
          Text(error, style: TextStyle(color: Paper.warning)),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _testing ? null : _testLinks,
            child: _testing
                ? const InlineSpinner()
                : const Text(Copy.affiliatesTestLinks),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          Copy.affiliatesClicksHeading,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              clickRangeLabel(_clickRange),
              key: const ValueKey('affiliate-clicks-range'),
              style: theme.textTheme.bodySmall,
            ),
            TextButton(
              key: const ValueKey('affiliate-clicks-pick'),
              onPressed: _pickClickRange,
              child: const Text(Copy.affiliatesClicksChangeRange),
            ),
          ],
        ),
        if (_clicksError case final error?)
          Text(error, style: TextStyle(color: Paper.warning)),
        for (final tool in _byVotesThenClicks())
          Padding(
            key: ValueKey('affiliate-clicks-${tool.id}'),
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Text(tool.name)),
                SizedBox(
                  width: 90,
                  child: Text(
                    Copy.affiliatesVotes(tool.votes),
                    key: ValueKey('affiliate-votes-${tool.id}'),
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    _clicks == null
                        ? '…'
                        : Copy.affiliatesClicks(_clicks![tool.id] ?? 0),
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 28),
        Text(
          Copy.affiliatesQueueHeading,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (_queue.isEmpty)
          Text(Copy.affiliatesQueueEmpty, style: theme.textTheme.bodySmall)
        else
          for (final item in _queue) ...[
            Card(
              key: ValueKey('affiliate-queue-${item.id}'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.rawName, style: theme.textTheme.titleSmall),
                    if (item.rawUrl.isNotEmpty)
                      Text(item.rawUrl, style: theme.textTheme.bodySmall),
                    if (item.why.isNotEmpty)
                      Text(item.why, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () =>
                              _moderate(item, action: 'approve'),
                          child: const Text(Copy.affiliatesApprove),
                        ),
                        TextButton(
                          onPressed: () =>
                              _moderate(item, action: 'reject'),
                          child: const Text(Copy.affiliatesReject),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      Copy.affiliatesMerge,
                      style: theme.textTheme.labelLarge,
                    ),
                    TextField(
                      decoration: const InputDecoration(
                        hintText: Copy.affiliatesMergeHint,
                      ),
                      onChanged: (v) =>
                          setState(() => _mergeQuery[item.id] = v),
                    ),
                    for (final match in _mergeMatches(
                      _mergeQuery[item.id] ?? '',
                    ))
                      ListTile(
                        dense: true,
                        title: Text(match.name),
                        trailing: TextButton(
                          onPressed: () => _moderate(
                            item,
                            action: 'merge',
                            mergeInto: match.id,
                          ),
                          child: const Text(Copy.affiliatesMergeConfirm),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        const SizedBox(height: 16),
        Text(
          Copy.affiliatesCatalogueHeading,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final tool in _tools)
              SizedBox(
                // Same width as the Admin footer items; an open editor
                // takes more room for its fields.
                width: _editingId == tool.id ? 420 : kAffiliateItemWidth,
                child: Card(
                  margin: EdgeInsets.zero,
                  key: ValueKey('affiliate-tool-${tool.id}'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: _editingId == tool.id
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                controller: _name,
                                decoration: const InputDecoration(
                                  labelText:
                                      Copy.affiliatesDisplayNameLabel,
                                ),
                              ),
                              TextField(
                                controller: _blurb,
                                decoration: const InputDecoration(
                                  labelText: Copy.affiliatesBlurbLabel,
                                  hintText: Copy.affiliatesBlurbHint,
                                ),
                              ),
                              TextField(
                                controller: _url,
                                decoration: const InputDecoration(
                                  labelText: Copy.affiliatesUrlLabel,
                                  hintText: Copy.affiliatesUrlHint,
                                ),
                              ),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey(
                                        'affiliate-logo-url',
                                      ),
                                      controller: _logo,
                                      onChanged: (_) => setState(() {}),
                                      decoration: const InputDecoration(
                                        labelText:
                                            Copy.affiliatesLogoUrlLabel,
                                        hintText:
                                            Copy.affiliatesLogoUrlHint,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: 6,
                                    ),
                                    child: AffiliateLogo(
                                      name: _name.text,
                                      logoUrl: _logo.text,
                                      size: 28,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment:
                                    WrapCrossAlignment.center,
                                children: [
                                  if (_saving)
                                    const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: PixelSpinner(size: 20),
                                    ),
                                  FilledButton(
                                    onPressed: _saving
                                        ? null
                                        : () => _save(),
                                    child: const Text(
                                      Copy.affiliatesSaveTool,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _saving
                                        ? null
                                        : () => _save(archive: true),
                                    child: const Text(
                                      Copy.affiliatesArchive,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _editingId = null),
                                    child: const Text(
                                      Copy.adminFavouritesDialogClose,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  AffiliateLogo(
                                    name: tool.name,
                                    logoUrl: tool.logoUrl,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${tool.name}${tool.archived ? ' (archived)' : ''}',
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '${Copy.affiliatesLinkStatusLabel}: ${_statusLabel(tool.linkStatus)} · ${tool.count}',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (tool.affiliateUrl.isNotEmpty)
                                Tooltip(
                                  message: tool.affiliateUrl,
                                  child: Text(
                                    tool.affiliateUrl,
                                    style: theme.textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              if (tool.blurb.isNotEmpty)
                                Text(
                                  tool.blurb,
                                  style: theme.textTheme.bodySmall,
                                ),
                              TextButton(
                                onPressed: () => _edit(tool),
                                child: const Text(Copy.affiliatesEdit),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
