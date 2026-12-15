import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/workspace_theme_editor.dart'
    deferred as theme_editor;
import 'package:material_ui/material_ui.dart';

/// Loads [WorkspaceThemeEditor] (and its deferred icon-upload deps) on demand
/// when the Themes UI is first shown — keeps that code out of the main web
/// bundle until an admin opens Theme editor.
class DeferredWorkspaceThemeEditor extends StatefulWidget {
  const DeferredWorkspaceThemeEditor({
    super.key,
    required this.tenantId,
    required this.repo,
    required this.initial,
    this.caption,
  });

  final String tenantId;
  final TenantRepo repo;
  final WorkspaceBranding initial;
  final String? caption;

  @override
  State<DeferredWorkspaceThemeEditor> createState() =>
      _DeferredWorkspaceThemeEditorState();
}

class _DeferredWorkspaceThemeEditorState
    extends State<DeferredWorkspaceThemeEditor> {
  var _ready = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load({bool retry = false}) async {
    if (retry && mounted) {
      setState(() {
        _ready = false;
        _error = null;
      });
    }
    try {
      await theme_editor.loadLibrary();
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              Copy.themeEditorLoadFailed,
              style: TextStyle(color: Paper.warning),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _load(retry: true),
              child: const Text(Copy.themeEditorRetry),
            ),
          ],
        ),
      );
    }
    if (!_ready) return const LoadingScene();
    return theme_editor.WorkspaceThemeEditor(
      tenantId: widget.tenantId,
      repo: widget.repo,
      initial: widget.initial,
      caption: widget.caption,
    );
  }
}
