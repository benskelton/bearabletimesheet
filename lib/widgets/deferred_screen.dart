import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/platform/deferred_reload.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the PixelSpinner while a deferred library arrives, then [builder].
///
/// On web a failed load (typically a stale `main.dart.js_N.part.js` after a
/// deploy) reloads the page once. [sessionStorage] remembers the attempt so
/// a second failure shows the existing retry button instead of looping.
class DeferredScreen extends StatefulWidget {
  const DeferredScreen({
    super.key,
    required this.load,
    required this.builder,
    @visibleForTesting this.splitCode = kIsWeb,
    @visibleForTesting this.alreadyTried,
    @visibleForTesting this.markTried,
    @visibleForTesting this.clearTried,
    @visibleForTesting this.reloadPage,
  });

  final Future<void> Function() load;
  final Widget Function() builder;

  /// Tests pass `true` to exercise the web split path on the VM.
  final bool splitCode;
  final bool Function()? alreadyTried;
  final VoidCallback? markTried;
  final VoidCallback? clearTried;
  final VoidCallback? reloadPage;

  @override
  State<DeferredScreen> createState() => _DeferredScreenState();
}

class _DeferredScreenState extends State<DeferredScreen> {
  late Future<void> _ready = widget.splitCode ? widget.load() : Future.value();
  bool _loaded = false;
  bool _reloadStarted = false;

  bool _alreadyTried() =>
      widget.alreadyTried?.call() ?? deferredReloadAlreadyTried();

  void _markTried() => (widget.markTried ?? markDeferredReloadTried)();

  void _clearTried() => (widget.clearTried ?? clearDeferredReloadTried)();

  void _reloadPage() => (widget.reloadPage ?? reloadPageForDeferredLoad)();

  @override
  void initState() {
    super.initState();
    _watch(_ready);
  }

  void _watch(Future<void> future) {
    unawaited(
      future.then((_) {
        _clearTried();
        if (mounted) setState(() => _loaded = true);
      }, onError: (_) {
        if (!mounted) return;
        if (!_alreadyTried()) {
          _markTried();
          _reloadStarted = true;
          _reloadPage();
        }
        setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loaded || !widget.splitCode) return widget.builder();
    return FutureBuilder<void>(
      future: _ready,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.done && !snap.hasError) {
          return widget.builder();
        }
        if (snap.hasError) {
          if (_reloadStarted) {
            return const Center(child: PixelSpinner());
          }
          return Center(
            child: TextButton(
              onPressed: () {
                setState(() {
                  _ready = widget.load();
                  _watch(_ready);
                });
              },
              child: const Text(Copy.deferredFailed),
            ),
          );
        }
        return const Center(child: PixelSpinner());
      },
    );
  }
}
