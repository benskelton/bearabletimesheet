import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/widgets/bear_mark.dart';
import 'package:bearabletimesheet/widgets/paper_toast.dart';
import 'package:image_picker/image_picker.dart' deferred as img_picker;
import 'package:material_ui/material_ui.dart';

/// Shared theme + icon editor for workspace admin and platform Themes.
class WorkspaceThemeEditor extends StatefulWidget {
  const WorkspaceThemeEditor({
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
  State<WorkspaceThemeEditor> createState() => _WorkspaceThemeEditorState();
}

class _WorkspaceThemeEditorState extends State<WorkspaceThemeEditor> {
  late String _presetId;
  String? _iconUrl;
  String? _iconPath;
  var _saving = false;
  var _uploading = false;

  @override
  void initState() {
    super.initState();
    _presetId = widget.initial.themePresetId;
    _iconUrl = widget.initial.iconUrl;
    _iconPath = widget.initial.iconPath;
  }

  @override
  void didUpdateWidget(covariant WorkspaceThemeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenantId != widget.tenantId ||
        oldWidget.initial.themePresetId != widget.initial.themePresetId ||
        oldWidget.initial.iconUrl != widget.initial.iconUrl) {
      _presetId = widget.initial.themePresetId;
      _iconUrl = widget.initial.iconUrl;
      _iconPath = widget.initial.iconPath;
    }
  }

  Future<void> _selectPreset(String id) async {
    // A save in flight does not swallow the next swatch. Firestore keeps one
    // client's writes in order, so the last tap wins.
    if (_uploading || id == _presetId) return;
    final previous = _presetId;
    setState(() {
      _presetId = id;
      _saving = true;
    });
    // Do not Paper.bind here: AppShell owns the live palette from
    // workspaceBrandingProvider. Binding from this editor (especially platform
    // Themes editing another tenant, or during a failed mark upload) flipped
    // global Paper colours without a durable branding write.
    try {
      await widget.repo.updateBranding(
        themePresetId: id,
        iconUrl: _iconUrl,
        iconPath: _iconPath,
      );
      if (mounted) {
        showPaperToast(
          context,
          message: Copy.themeSaved,
          kind: PaperToastKind.success,
        );
      }
    } catch (e) {
      if (mounted) {
        if (_presetId == id) setState(() => _presetId = previous);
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

  Future<void> _pickIcon() async {
    if (_uploading || _saving) return;
    await img_picker.loadLibrary();
    final picker = img_picker.ImagePicker();
    final file = await picker.pickImage(
      source: img_picker.ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 95,
    );
    if (file == null) return;
    if (!mounted) return;
    // Snapshot preset so a failed upload cannot race a swatch tap into a
    // branding write, and so UI selection is unchanged on failure.
    final presetAtStart = _presetId;
    setState(() => _uploading = true);
    try {
      final bytes = await file.readAsBytes();
      final uploaded = await widget.repo.uploadWorkspaceIcon(bytes);
      if (!mounted) return;
      // Branding write uses the preset snapshotted at pick time so a failed or
      // raced upload never persists a different swatch selection.
      await widget.repo.updateBranding(
        themePresetId: presetAtStart,
        iconUrl: uploaded.url,
        iconPath: uploaded.path,
      );
      if (!mounted) return;
      setState(() {
        _iconUrl = uploaded.url;
        _iconPath = uploaded.path;
        _presetId = presetAtStart;
      });
      showPaperToast(
        context,
        message: Copy.themeSaved,
        kind: PaperToastKind.success,
      );
    } catch (e) {
      if (mounted) {
        // Leave _presetId / icon fields as they were; no Paper.bind, no write.
        showPaperToast(
          context,
          message: publicError(e),
          kind: PaperToastKind.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _clearIcon() async {
    if (_uploading || _saving || _iconUrl == null) return;
    setState(() => _saving = true);
    try {
      await widget.repo.updateBranding(
        themePresetId: _presetId,
        clearIcon: true,
      );
      if (!mounted) return;
      setState(() {
        _iconUrl = null;
        _iconPath = null;
      });
      showPaperToast(
        context,
        message: Copy.themeSaved,
        kind: PaperToastKind.success,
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
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 80),
      children: [
        Text(
          widget.caption ?? Copy.themeCaption,
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 24),
        Text(Copy.themePresets, style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final preset in WorkspaceThemes.presets)
              _ThemeSwatch(
                preset: preset,
                selected: preset.id == _presetId,
                onTap: _uploading ? null : () => _selectPreset(preset.id),
              ),
          ],
        ),
        const SizedBox(height: 32),
        Text(Copy.themeIcon, style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(Copy.themeIconHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            BearMark(size: 64, imageUrl: _iconUrl),
            const SizedBox(width: 20),
            Flexible(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _uploading || _saving ? null : _pickIcon,
                    child: _uploading
                        ? const InlineSpinner()
                        : const Text(Copy.themeIconUpload),
                  ),
                  if (_iconUrl != null)
                    TextButton(
                      onPressed: _uploading || _saving ? null : _clearIcon,
                      child: const Text(Copy.themeIconClear),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final PaperPalette preset;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: preset.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: preset.label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: Motion.short,
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? preset.clay : preset.rule,
                width: selected ? 2.2 : 1,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [preset.ochre, preset.clay],
                ),
              ),
              child: selected
                  ? Icon(Icons.check, size: 18, color: preset.canvas)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
