import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Live state of the three setup items, from the workspace's own data.
class SetupProgress {
  const SetupProgress({
    required this.project,
    required this.category,
    required this.invite,
  });
  final bool project;
  final bool category;
  final bool invite;

  bool done(AdminJumpTarget t) => switch (t) {
    AdminJumpTarget.project => project,
    AdminJumpTarget.category => category,
    AdminJumpTarget.invite => invite,
  };
}

/// Null until projects, invites and members have all loaded.
final setupProgressProvider = Provider.autoDispose<SetupProgress?>((ref) {
  final projects = ref.watch(allProjectsProvider);
  final invites = ref.watch(invitesProvider);
  final members = ref.watch(membersProvider);
  final hasCategory = ref.watch(hasCategoryProvider);
  if (!projects.hasValue ||
      !invites.hasValue ||
      !members.hasValue ||
      !hasCategory.hasValue) {
    return null;
  }
  final list = projects.value!;
  return SetupProgress(
    project: list.isNotEmpty,
    category: hasCategory.value!,
    invite: invites.value!.isNotEmpty || members.value!.length > 1,
  );
});

/// Owner-only setup card. Inline above the page content, never an overlay.
/// Items tick themselves from live data, then pop away; no dismiss.
class OwnerChecklist extends ConsumerStatefulWidget {
  const OwnerChecklist({super.key, required this.tenantId});

  final String tenantId;

  @override
  ConsumerState<OwnerChecklist> createState() => _OwnerChecklistState();
}

class _OwnerChecklistState extends ConsumerState<OwnerChecklist>
    with SingleTickerProviderStateMixin {
  /// Items still on the card. Seeded once, from the first loaded progress.
  List<AdminJumpTarget>? _items;
  bool _gone = false;
  bool _reported = false;
  SetupProgress? _last;
  late final AnimationController _cardOut = AnimationController(
    vsync: this,
    duration: _ChecklistItemState.popDuration,
  );

  @override
  void dispose() {
    _cardOut.dispose();
    super.dispose();
  }

  void _complete() {
    if (_reported) return;
    _reported = true;
    ref
        .read(functionsApiProvider)
        .ownerSetup(tenantId: widget.tenantId, complete: true)
        .ignore();
  }

  Future<void> _itemGone(AdminJumpTarget t) async {
    if (!mounted) return;
    setState(() => _items!.remove(t));
    if (_items!.isNotEmpty) return;
    _complete();
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _cardOut.forward();
    }
    if (mounted) setState(() => _gone = true);
  }

  @override
  Widget build(BuildContext context) {
    final show = ref.watch(ownerSetupProvider(widget.tenantId)).value;
    // Keep the last known progress so a reload (a new project's categories)
    // does not drop the card and its running animations.
    final progress = _last = ref.watch(setupProgressProvider) ?? _last;
    if (_gone || show != true || progress == null) {
      return const SizedBox.shrink();
    }
    final items = _items ??= [
      for (final t in AdminJumpTarget.values)
        if (!progress.done(t)) t,
    ];
    if (items.isEmpty && _cardOut.isDismissed) {
      // Already complete on arrival: retire it quietly.
      _complete();
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return _PopOut(
      animation: _cardOut,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Align(
          alignment: Alignment.topLeft,
          child: Material(
            key: const ValueKey('owner-checklist'),
            color: Paper.chipFace,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Copy.setupTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Paper.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final t in items)
                    _ChecklistItem(
                      key: ValueKey('setup-${t.name}'),
                      target: t,
                      done: progress.done(t),
                      onGone: () => _itemGone(t),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChecklistItem extends ConsumerStatefulWidget {
  const _ChecklistItem({
    super.key,
    required this.target,
    required this.done,
    required this.onGone,
  });

  final AdminJumpTarget target;
  final bool done;
  final VoidCallback onGone;

  @override
  ConsumerState<_ChecklistItem> createState() => _ChecklistItemState();
}

class _ChecklistItemState extends ConsumerState<_ChecklistItem>
    with TickerProviderStateMixin {
  static const tickDuration = Duration(milliseconds: 220);
  static const pause = Duration(milliseconds: 600);
  static const popDuration = Duration(milliseconds: 240);

  late final _tick = AnimationController(vsync: this, duration: tickDuration);
  late final _pop = AnimationController(vsync: this, duration: popDuration);
  bool _started = false;

  @override
  void initState() {
    super.initState();
    if (widget.done) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_run());
      });
    }
  }

  @override
  void didUpdateWidget(covariant _ChecklistItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.done && !_started) {
      _started = true;
      // Start after this frame: removal rebuilds the parent card.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_run());
      });
    }
  }

  Future<void> _run() async {
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.onGone();
      return;
    }
    await _tick.forward();
    await Future<void>.delayed(pause);
    if (!mounted) return;
    await _pop.forward();
    if (mounted) widget.onGone();
  }

  @override
  void dispose() {
    _tick.dispose();
    _pop.dispose();
    super.dispose();
  }

  (String, String) get _copy => switch (widget.target) {
    AdminJumpTarget.project => (Copy.setupProject, Copy.setupProjectHint),
    AdminJumpTarget.category => (Copy.setupCategory, Copy.setupCategoryHint),
    AdminJumpTarget.invite => (Copy.setupInvite, Copy.setupInviteHint),
  };

  @override
  Widget build(BuildContext context) {
    final (label, hint) = _copy;
    final theme = Theme.of(context);
    return _PopOut(
      animation: _pop,
      child: InkWell(
        key: ValueKey('setup-go-${widget.target.name}'),
        borderRadius: BorderRadius.circular(8),
        onTap: widget.done
            ? null
            : () => ref.read(adminJumpProvider.notifier).go(widget.target),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 18,
                child: CustomPaint(
                  painter: _TickBox(
                    progress: _tick,
                    border: Paper.mute,
                    tick: Paper.success,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '$label '),
                      TextSpan(
                        text: hint,
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          color: Paper.mute,
                        ),
                      ),
                    ],
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(color: Paper.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Quick scale-up then shrink with a fade, then the space closes.
class _PopOut extends StatelessWidget {
  const _PopOut({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.08), weight: 30),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.08,
          end: 0.6,
        ).chain(CurveTween(curve: Motion.inCurve)),
        weight: 70,
      ),
    ]).animate(animation);
    final fade = Tween(
      begin: 1.0,
      end: 0.0,
    ).chain(CurveTween(curve: const Interval(0.3, 1))).animate(animation);
    final size = Tween(begin: 1.0, end: 0.0)
        .chain(CurveTween(curve: const Interval(0.4, 1, curve: Motion.inOut)))
        .animate(animation);
    return SizeTransition(
      sizeFactor: size,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: fade,
        child: ScaleTransition(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: child,
        ),
      ),
    );
  }
}

/// Rounded box with a green tick drawn in as [progress] runs 0 to 1.
class _TickBox extends CustomPainter {
  _TickBox({required this.progress, required this.border, required this.tick})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color border;
  final Color tick;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final rect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(4),
    );
    canvas.drawRRect(
      rect.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(border, tick, t)!,
    );
    if (t == 0) return;
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.72)
      ..lineTo(size.width * 0.8, size.height * 0.3);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = tick,
    );
  }

  @override
  bool shouldRepaint(_TickBox old) => old.border != border || old.tick != tick;
}
