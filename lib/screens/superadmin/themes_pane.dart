part of '../superadmin_screen.dart';

class _ThemesPane extends ConsumerStatefulWidget {
  const _ThemesPane();

  @override
  ConsumerState<_ThemesPane> createState() => _ThemesPaneState();
}

class _ThemesPaneState extends ConsumerState<_ThemesPane> {
  List<PlatformTenant> _tenants = [];
  String? _selectedId;
  WorkspaceBranding? _branding;
  String? _error;
  var _loading = true;
  var _loadingBrand = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    try {
      final tenants = await ref.read(functionsApiProvider).listTenants();
      if (!mounted) return;
      setState(() {
        _tenants = tenants;
        _loading = false;
        _error = null;
        if (_selectedId == null || !tenants.any((t) => t.id == _selectedId)) {
          final current = ref.read(selectedTenantIdProvider);
          if (current != null && tenants.any((t) => t.id == current)) {
            _selectedId = current;
          } else {
            _selectedId = tenants.isEmpty ? null : tenants.first.id;
          }
        }
      });
      if (_selectedId != null) await _loadBranding(_selectedId!);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = publicError(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadBranding(String tenantId) async {
    setState(() {
      _loadingBrand = true;
      _branding = null;
      _error = null;
    });
    try {
      final repo = TenantRepo(
        tenantId,
        db: ref.read(firestoreProvider),
        api: ref.read(functionsApiProvider),
      );
      final branding = await repo.brandingOnce();
      if (!mounted || _selectedId != tenantId) return;
      setState(() {
        _branding = branding;
        _loadingBrand = false;
      });
    } catch (e) {
      if (!mounted || _selectedId != tenantId) return;
      setState(() {
        _error = publicError(e);
        _loadingBrand = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingScene();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
          child: Text(
            Copy.themesCaption,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(error, style: TextStyle(color: Paper.warning)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: FieldWidth.name),
              child: DropdownMenu<String>(
                key: ValueKey(_selectedId),
                label: const Text(Copy.themePickWorkspace),
                initialSelection: _selectedId,
                dropdownMenuEntries: [
                  for (final t in _tenants)
                    DropdownMenuEntry(value: t.id, label: t.name),
                ],
                onSelected: (id) {
                  if (id == null) return;
                  setState(() => _selectedId = id);
                  unawaited(_loadBranding(id));
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: _selectedId == null
              ? const EmptyScene(message: Copy.noneYet)
              : _loadingBrand || _branding == null
              ? const LoadingScene()
              : DeferredWorkspaceThemeEditor(
                  key: ValueKey(_selectedId),
                  tenantId: _selectedId!,
                  repo: TenantRepo(
                    _selectedId!,
                    db: ref.read(firestoreProvider),
                    api: ref.read(functionsApiProvider),
                  ),
                  initial: _branding!,
                  caption: Copy.themesCaption,
                ),
        ),
      ],
    );
  }
}
