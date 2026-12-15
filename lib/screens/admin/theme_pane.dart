part of '../admin_screen.dart';

class _ThemePane extends ConsumerWidget {
  const _ThemePane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(tenantRepoProvider);
    final tenantId = ref.watch(selectedTenantIdProvider);
    if (repo == null || tenantId == null) return const LoadingScene();
    final branding = ref.watch(workspaceBrandingProvider);
    if (branding.isLoading && !branding.hasValue) {
      return const LoadingScene();
    }
    // Branding stream errors must not blank Themes: show presets + logo UI
    // with defaults, and a clear warning above.
    final initial =
        branding.value ??
        const WorkspaceBranding(themePresetId: WorkspaceThemes.defaultId);
    final loadFailed = branding.hasError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loadFailed)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(
              Copy.themeLoadFailed,
              style: TextStyle(color: Paper.warning),
            ),
          ),
        Expanded(
          child: WorkspaceThemeEditor(
            tenantId: tenantId,
            repo: repo,
            initial: initial,
          ),
        ),
      ],
    );
  }
}
