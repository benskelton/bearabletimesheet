import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/analytics.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/domain/affiliate_models.dart';
import 'package:bearabletimesheet/partner_affiliates.dart';
import 'package:bearabletimesheet/platform/open_url.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Logs and counts an affiliate click. Fire-and-forget: the link is
/// already open, and a lost count must never get in the way.
void recordAffiliateClick(WidgetRef ref, String toolId) {
  unawaited(ref.read(analyticsCollectionProvider).logAffiliateClick(toolId));
  unawaited(() async {
    try {
      await ref.read(functionsApiProvider).recordAffiliateClick(toolId: toolId);
    } catch (_) {
      // Counting is best-effort; the admin has their link either way.
    }
  }());
}

/// Bottom-of-admin favourites strip. Never mount on the timesheet.
/// Width of one affiliate item: the Admin footer strip and the platform
/// admin catalogue share it.
const kAffiliateItemWidth = 200.0;

/// Height of one footer item: name plus two blurb lines, reserved even when
/// a tool has no link, so every box matches.
const kAffiliateItemHeight = 86.0;

/// Phone Admin panes append the strip to their scroll content so it cannot
/// cover the page. Desktop keeps the pinned footer in [AdminScreen].
List<Widget> adminFavouritesScrollTrail(BuildContext context) {
  if (!smallLayout(MediaQuery.sizeOf(context))) return const [];
  return const [SizedBox(height: 8), AdminFavouritesStrip()];
}

class AdminFavouritesStrip extends ConsumerStatefulWidget {
  const AdminFavouritesStrip({super.key});

  @override
  ConsumerState<AdminFavouritesStrip> createState() =>
      _AdminFavouritesStripState();
}

class _AdminFavouritesStripState extends ConsumerState<AdminFavouritesStrip> {
  List<AffiliateTool>? _tools;
  String? _error;
  var _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tools = await ref
          .read(functionsApiProvider)
          .listAffiliateFavourites();
      if (!mounted) return;
      setState(() {
        _tools = tools;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = publicError(e);
        _loading = false;
      });
    }
  }

  Future<void> _openDialog() async {
    final tools = _tools ?? const <AffiliateTool>[];
    await showDialog<void>(
      context: context,
      builder: (ctx) => _RecommendDialog(
        initialTools: tools,
        onChanged: () {
          unawaited(_reload());
        },
      ),
    );
    if (mounted) await _reload();
  }

  /// Most cards the footer ever shows, however wide the page.
  static const _maxCards = 5;
  static const _gap = 10.0;

  /// Narrowest a lone card may squeeze to beside Vote on a small phone.
  static const _minCardWidth = 140.0;

  static const _votePadding = EdgeInsets.symmetric(horizontal: 18);

  /// Vote's width: its label plus padding, measured rather than guessed so
  /// the cards beside it can be counted.
  double _voteWidth(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: Copy.adminFavouritesRecommend, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = painter.width.ceilToDouble() + _votePadding.horizontal + 2;
    painter.dispose();
    return w < 64 ? 64 : w;
  }

  /// Whole cards that fit on one row with Vote at its end. Excess cards are
  /// dropped, never wrapped.
  static int cardsThatFit(double width, double voteWidth, int available) {
    final room = width - voteWidth;
    final n = (room / (kAffiliateItemWidth + _gap)).floor();
    final capped = n.clamp(0, _maxCards).toInt();
    return capped > available ? available : capped;
  }

  Widget _voteButton(BuildContext context) => SizedBox(
    height: kAffiliateItemHeight,
    child: FilledButton(
      key: const ValueKey('admin-favourites-recommend'),
      onPressed: _openDialog,
      // The app's regular button, sized to sit level with the cards.
      style: FilledButton.styleFrom(
        padding: _votePadding,
        minimumSize: const Size(64, kAffiliateItemHeight),
      ),
      child: const Text(Copy.adminFavouritesRecommend, maxLines: 1),
    ),
  );

  Widget _row(BuildContext context, List<AffiliateTool> tools, double width) {
    final theme = Theme.of(context);
    final style =
        theme.filledButtonTheme.style?.textStyle?.resolve(const {}) ??
        theme.textTheme.labelLarge;
    final voteWidth = _voteWidth(context, style);
    final vote = _voteButton(context);
    final n = cardsThatFit(width, voteWidth, tools.length);
    if (n > 0) {
      return Row(
        key: const ValueKey('admin-favourites-row'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final tool in tools.take(n)) ...[
            SizedBox(
              width: kAffiliateItemWidth,
              height: kAffiliateItemHeight,
              child: _StripChip(tool: tool),
            ),
            const SizedBox(width: _gap),
          ],
          vote,
        ],
      );
    }
    // Too narrow for a full card: one squeezed card beside Vote, or failing
    // that, Vote underneath.
    if (width - voteWidth - _gap >= _minCardWidth) {
      return Row(
        key: const ValueKey('admin-favourites-row'),
        children: [
          Expanded(
            child: SizedBox(
              height: kAffiliateItemHeight,
              child: _StripChip(tool: tools.first),
            ),
          ),
          const SizedBox(width: _gap),
          vote,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: kAffiliateItemHeight,
          child: _StripChip(tool: tools.first),
        ),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: vote),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phone = smallLayout(MediaQuery.sizeOf(context));
    return Padding(
      key: const ValueKey('admin-favourites-strip'),
      padding: phone
          ? const EdgeInsets.fromLTRB(16, 4, 16, 12)
          : const EdgeInsets.fromLTRB(24, 8, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final tight = constraints.maxWidth < 640;
              return Text(
                tight
                    ? Copy.adminFavouritesTitleTight
                    : Copy.adminFavouritesTitle,
                style: theme.textTheme.bodySmall,
              );
            },
          ),
          const SizedBox(height: 10),
          if (_loading)
            const InlineSpinner()
          else if (_error case final error?)
            Text(error, style: TextStyle(color: Paper.warning))
          else if (_tools case final tools?) ...[
            if (tools.isEmpty)
              Text(Copy.adminFavouritesEmpty, style: theme.textTheme.bodySmall)
            else
              LayoutBuilder(
                builder: (context, constraints) =>
                    _row(context, tools, constraints.maxWidth),
              ),
          ],
        ],
      ),
    );
  }
}

class _StripChip extends ConsumerWidget {
  const _StripChip({required this.tool});

  final AffiliateTool tool;

  void _open(WidgetRef ref) {
    final url = tool.affiliateUrl;
    if (!tool.isLiveAffiliate || !isHttpsAffiliateUrl(url)) return;
    openUrl(url);
    recordAffiliateClick(ref, tool.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final live = tool.isLiveAffiliate;
    return Material(
      key: ValueKey('favourite-strip-${tool.id}'),
      color: Paper.mist,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Paper.rule),
      ),
      child: InkWell(
        onTap: live ? () => _open(ref) : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AffiliateLogo(name: tool.name, logoUrl: tool.logoUrl),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tool.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: live ? Paper.clay : null,
                        fontWeight: live ? null : FontWeight.w400,
                      ),
                    ),
                    if (tool.blurb.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        tool.blurb,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tool's logo at a small fixed size, or its initial when there is no
/// logo (or the brand's rules don't allow one). Never recoloured or
/// stretched: the image is fitted inside the square as supplied.
class AffiliateLogo extends StatelessWidget {
  const AffiliateLogo({
    super.key,
    required this.name,
    this.logoUrl = '',
    this.size = 26,
  });

  final String name;
  final String logoUrl;
  final double size;

  Widget _initial(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Container(
      key: const ValueKey('affiliate-logo-initial'),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Paper.rule,
        borderRadius: BorderRadius.circular(size / 4),
      ),
      child: Text(
        letter,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontSize: size * 0.5, height: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = logoUrl.trim();
    if (url.isEmpty) return _initial(context);
    final px = (MediaQuery.devicePixelRatioOf(context) * size).round().clamp(
      32,
      256,
    );
    return SizedBox(
      key: const ValueKey('affiliate-logo-image'),
      width: size,
      height: size,
      child: Image.network(
        url,
        width: size,
        height: size,
        cacheWidth: px,
        cacheHeight: px,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: '$name logo',
        errorBuilder: (context, _, _) => _initial(context),
      ),
    );
  }
}

class _RecommendDialog extends ConsumerStatefulWidget {
  const _RecommendDialog({required this.initialTools, required this.onChanged});

  final List<AffiliateTool> initialTools;
  final VoidCallback onChanged;

  @override
  ConsumerState<_RecommendDialog> createState() => _RecommendDialogState();
}

class _RecommendDialogState extends ConsumerState<_RecommendDialog> {
  late List<AffiliateTool> _tools = List.of(widget.initialTools);
  final _search = TextEditingController();
  var _busyId = '';
  var _suggestOpen = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<AffiliateTool> get _filtered {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _tools;
    return [
      for (final t in _tools)
        if (t.name.toLowerCase().contains(q)) t,
    ];
  }

  /// [tools] with [id] voted for (or not), count adjusted and re-ranked.
  static List<AffiliateTool> _withVote(
    List<AffiliateTool> tools,
    String id,
    bool on,
  ) =>
      [
        for (final t in tools)
          if (t.id == id && t.recommendedByMe != on)
            AffiliateTool(
              id: t.id,
              name: t.name,
              slug: t.slug,
              count: on ? t.count + 1 : (t.count > 0 ? t.count - 1 : 0),
              votes: on ? t.votes + 1 : (t.votes > 0 ? t.votes - 1 : 0),
              recommendedByMe: on,
              affiliate: t.affiliate,
              affiliateUrl: t.affiliateUrl,
              blurb: t.blurb,
              logoUrl: t.logoUrl,
              linkStatus: t.linkStatus,
              archived: t.archived,
            )
          else
            t,
      ]..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        if (byCount != 0) return byCount;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

  /// Optimistic: the tick, count and order change at once; the server call
  /// follows, and a failure puts everything back with a short toast. One
  /// call at a time, so a double tap cannot vote twice.
  Future<void> _toggle(AffiliateTool tool) async {
    if (_busyId.isNotEmpty) return;
    final before = _tools;
    final want = !tool.recommendedByMe;
    setState(() {
      _busyId = tool.id;
      _tools = _withVote(_tools, tool.id, want);
    });
    try {
      final recommended = await ref
          .read(functionsApiProvider)
          .recommendFavourite(toolId: tool.id);
      if (!mounted) return;
      if (recommended != want) {
        setState(() => _tools = _withVote(before, tool.id, recommended));
      }
      showPaperToast(
        context,
        message: recommended
            ? Copy.adminFavouritesRecommendedSnack
            : Copy.adminFavouritesUnrecommendedSnack,
        kind: recommended ? PaperToastKind.success : PaperToastKind.neutral,
      );
      widget.onChanged();
    } catch (e) {
      if (mounted) {
        setState(() => _tools = before);
        showPaperToast(
          context,
          message: Copy.adminFavouritesVoteFailed,
          kind: PaperToastKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _filtered;
    return AlertDialog(
      key: const ValueKey('admin-favourites-dialog'),
      title: const Text(Copy.adminFavouritesDialogTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              Copy.adminFavouritesDialogIntro,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                labelText: Copy.adminFavouritesDialogSearchHint,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: rows.isEmpty
                  ? Text(
                      Copy.adminFavouritesDialogEmptySearch,
                      style: theme.textTheme.bodySmall,
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final tool = rows[i];
                        final recommended = tool.recommendedByMe;
                        return ListTile(
                          key: ValueKey('favourite-row-${tool.id}'),
                          selected: recommended,
                          selectedTileColor: Paper.mist,
                          title: Text(tool.name),
                          subtitle: Text(
                            tool.affiliate
                                ? Copy.adminFavouritesAffiliateLabel
                                : Copy.adminFavouritesFavouriteLabel,
                            style: theme.textTheme.labelSmall,
                          ),
                          trailing: Text(
                            '${tool.count}',
                            style: theme.textTheme.bodySmall,
                          ),
                          leading: Icon(
                            recommended
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: recommended ? Paper.clay : Paper.rule,
                          ),
                          onTap: _busyId.isNotEmpty
                              ? null
                              : () => _toggle(tool),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
            if (_suggestOpen)
              _SuggestForm(onDone: () => setState(() => _suggestOpen = false))
            else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('admin-favourites-suggest'),
                  onPressed: () => setState(() => _suggestOpen = true),
                  child: const Text(Copy.adminFavouritesSuggestCta),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(Copy.adminFavouritesDialogClose),
        ),
      ],
    );
  }
}

class _SuggestForm extends ConsumerStatefulWidget {
  const _SuggestForm({required this.onDone});

  final VoidCallback onDone;

  @override
  ConsumerState<_SuggestForm> createState() => _SuggestFormState();
}

class _SuggestFormState extends ConsumerState<_SuggestForm> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _why = TextEditingController();
  var _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _why.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = Copy.adminFavouritesSuggestNameRequired);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(functionsApiProvider)
          .suggestFavourite(
            name: name,
            url: _url.text.trim(),
            why: _why.text.trim(),
          );
      if (!mounted) return;
      showPaperToast(
        context,
        message: Copy.adminFavouritesSuggestSuccess,
        kind: PaperToastKind.success,
      );
      widget.onDone();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = Copy.adminFavouritesSuggestError;
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          Copy.adminFavouritesSuggestIntro,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: Copy.adminFavouritesSuggestNameLabel,
            hintText: Copy.adminFavouritesSuggestNameHint,
          ),
        ),
        TextField(
          controller: _url,
          decoration: const InputDecoration(
            labelText: Copy.adminFavouritesSuggestUrlLabel,
            hintText: Copy.adminFavouritesSuggestUrlHint,
          ),
        ),
        TextField(
          controller: _why,
          decoration: const InputDecoration(
            labelText: Copy.adminFavouritesSuggestWhyLabel,
            hintText: Copy.adminFavouritesSuggestWhyHint,
          ),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(error, style: TextStyle(color: Paper.warning)),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _saving ? null : _submit,
            child: const Text(Copy.adminFavouritesSuggestSubmit),
          ),
        ),
      ],
    );
  }
}
