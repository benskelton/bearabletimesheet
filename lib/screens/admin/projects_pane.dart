part of '../admin_screen.dart';

class _ProjectsPane extends ConsumerStatefulWidget {
  const _ProjectsPane();

  @override
  ConsumerState<_ProjectsPane> createState() => _ProjectsPaneState();
}

class _ProjectsPaneState extends ConsumerState<_ProjectsPane> {
  late final _name = TextEditingController(text: emulatorQuery('p') ?? '');
  final _nameFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onJump(ref.read(adminJumpProvider)),
    );
  }

  /// Checklist jump: focus the new project name, or the first project's new
  /// category field (the project name when there is no project yet).
  void _onJump(AdminJumpTarget? target) {
    if (!mounted) return;
    final projects = ref.read(allProjectsProvider).value ?? const [];
    if (target == AdminJumpTarget.project ||
        (target == AdminJumpTarget.category && projects.isEmpty)) {
      _nameFocus.requestFocus();
      ref.read(adminJumpProvider.notifier).clear();
    }
    // Category with projects: the first _ProjectBlock handles and clears it.
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Every project in the workspace, archived ones included: a revived
  /// archive should not find a twin waiting.
  Iterable<({String id, String name})> _projectNames() => [
    for (final p in ref.read(allProjectsProvider).value ?? const <Project>[])
      (id: p.id, name: p.name),
  ];

  Future<void> _addProject(TenantRepo repo) async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final uid = ref.read(authUserProvider).value?.uid;
    if (uid == null) return;
    if (nameProblem(name, _projectNames()) != null) {
      // The field already says why; stay put so it can be fixed.
      _nameFocus.requestFocus();
      return;
    }
    try {
      await repo.addProject(name, createdBy: uid);
      if (mounted) setState(_name.clear);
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

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(tenantRepoProvider);
    if (repo == null) return const LoadingScene();
    final createdBy = ref.watch(authUserProvider).value?.uid;
    ref.listen(adminJumpProvider, (_, next) => _onJump(next));
    final projectsAsync = ref.watch(allProjectsProvider);
    final projects = projectsAsync.value ?? [];
    final collapsed = shouldCollapseProjectLists(projectCount: projects.length);
    final nameError = nameProblem(_name.text, [
      for (final p in projects) (id: p.id, name: p.name),
    ]);
    final canAdd =
        createdBy != null && _name.text.trim().isNotEmpty && nameError == null;
    // Slots as the timesheet deals them (active projects); archived ones
    // fall back to their place among all.
    final colours = {
      ...projectColours([
        for (final p in projects) (id: p.id, stored: p.colour),
      ]),
      ...projectColours([
        for (final p in projects)
          if (p.active) (id: p.id, stored: p.colour),
      ]),
    };
    final blocks = [
      if (projectsAsync.hasValue)
        for (final p in projects)
          _ProjectBlock(
            key: ValueKey(p.id),
            project: p,
            colour: Color(colours[p.id] ?? kProjectPalette.first),
            startCollapsed: collapsed,
            first: identical(p, projects.first),
          ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final split = constraints.maxWidth >= PageWidth.timesheetSplit;
        return ListView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
          children: [
            FieldRow(
              children: [
                CappedField(
                  width: FieldWidth.adminName,
                  child: TextField(
                    key: const ValueKey('project-name'),
                    controller: _name,
                    focusNode: _nameFocus,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: createdBy == null
                        ? null
                        : (_) => _addProject(repo),
                    decoration: InputDecoration(
                      labelText: Copy.projectName,
                      errorText: nameError,
                      errorMaxLines: 2,
                    ),
                  ),
                ),
                FilledButton(
                  key: const ValueKey('add-project'),
                  onPressed: canAdd ? () => _addProject(repo) : null,
                  child: const Text(Copy.addProject),
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (!split)
              ...blocks
            else
              for (var i = 0; i < blocks.length; i += 2)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: blocks[i]),
                    const SizedBox(width: 48),
                    Expanded(
                      child: i + 1 < blocks.length
                          ? blocks[i + 1]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
            ...adminFavouritesScrollTrail(context),
          ],
        );
      },
    );
  }
}

class _ProjectBlock extends ConsumerStatefulWidget {
  const _ProjectBlock({
    super.key,
    required this.project,
    required this.colour,
    required this.startCollapsed,
    this.first = false,
  });
  final Project project;

  /// The project's colour, as on the timesheet; its name is written in it.
  final Color colour;
  final bool startCollapsed;

  /// Takes the checklist's "add some categories" jump.
  final bool first;

  @override
  ConsumerState<_ProjectBlock> createState() => _ProjectBlockState();
}

class _ProjectBlockState extends ConsumerState<_ProjectBlock> {
  late final _catName = TextEditingController(text: emulatorQuery('c') ?? '');
  late bool _expanded = !widget.startCollapsed;
  final _catFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _onJump(ref.read(adminJumpProvider)),
    );
  }

  void _onJump(AdminJumpTarget? target) {
    if (!mounted || !widget.first || target != AdminJumpTarget.category) {
      return;
    }
    setState(() => _expanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _catFocus.requestFocus();
      ref.read(adminJumpProvider.notifier).clear();
    });
  }

  @override
  void dispose() {
    _catName.dispose();
    _catFocus.dispose();
    super.dispose();
  }

  void _toggle() => setState(() => _expanded = !_expanded);

  Future<void> _pickCategoryEmoji(
    TenantRepo repo,
    String projectId,
    TaskCategory category,
  ) async {
    final current = emojiForCategory(
      projectId: projectId,
      categoryId: category.id,
      configured: category.emoji,
    );
    final chosen = await showCalmDialog<String?>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(
            Copy.categoryEmoji,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Copy.categoryEmojiHint,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Text(
                  Copy.categoryEmojiNow(current),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in kCategoryEmojiAllowList)
                      InkWell(
                        key: ValueKey('pick-emoji-$e'),
                        onTap: () => Navigator.pop(context, e),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            e,
                            style: TextStyle(
                              fontSize: fontSizeFor(context, 22),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text(Copy.clearEmoji),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(Copy.cancel),
            ),
          ],
        );
      },
    );
    if (!mounted || chosen == null) return;
    final emoji = chosen.isEmpty ? null : chosen;
    await runWithToast(
      context,
      () => repo.setCategoryEmoji(projectId, category.id, emoji),
    );
    ref.invalidate(adminCategoriesByProjectProvider);
  }

  /// This project's categories, archived ones included. Categories live
  /// under a project, so the same name may sit under another project.
  Iterable<({String id, String name})> _categoryNames() => [
    for (final c
        in ref
                .read(adminCategoriesByProjectProvider)
                .value?[widget.project.id] ??
            const <TaskCategory>[])
      (id: c.id, name: c.name),
  ];

  Future<void> _addCategory(TenantRepo repo) async {
    final name = _catName.text.trim();
    if (name.isEmpty) return;
    if (nameProblem(name, _categoryNames()) != null) {
      _catFocus.requestFocus();
      return;
    }
    try {
      await repo.addCategory(widget.project.id, name);
      ref.invalidate(adminCategoriesByProjectProvider);
      if (mounted) setState(_catName.clear);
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

  @override
  Widget build(BuildContext context) {
    ref.listen(adminJumpProvider, (_, next) => _onJump(next));
    final repo = ref.watch(tenantRepoProvider);
    if (repo == null) return const LoadingScene();
    final project = widget.project;
    final categories =
        ref.watch(adminCategoriesByProjectProvider).value?[project.id] ??
        const <TaskCategory>[];
    final catError = nameProblem(_catName.text, [
      for (final c in categories) (id: c.id, name: c.name),
    ]);
    final canAddCategory = _catName.text.trim().isNotEmpty && catError == null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              // Phones: the switches drop under the name rather than
              // squeezing it to nothing.
              final narrow = constraints.maxWidth < 420;
              final toggles = <Widget>[
                const Text(Copy.billable),
                Switch(
                  key: ValueKey('project-billable-${project.id}'),
                  value: project.billable,
                  onChanged: (v) => runWithToast(
                    context,
                    () => repo.setProjectBillable(project.id, v),
                  ),
                ),
                const SizedBox(width: 8),
                Text(project.active ? Copy.active : Copy.inactive),
                Switch(
                  value: project.active,
                  onChanged: (v) => runWithToast(
                    context,
                    () => repo.setProjectActive(project.id, v),
                  ),
                ),
              ];
              final name = Row(
                children: [
                  IconButton(
                    key: ValueKey('project-tile-${project.id}'),
                    tooltip: _expanded
                        ? Copy.hideCategories
                        : Copy.showCategories,
                    visualDensity: VisualDensity.compact,
                    onPressed: _toggle,
                    icon: Icon(
                      _expanded ? Icons.expand_more : Icons.chevron_right,
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: _toggle,
                      child: Text(
                        project.name,
                        key: ValueKey('project-row-${project.name}'),
                        style: CardType.projectName(
                          Theme.of(context).textTheme.titleLarge,
                          // Inactive projects step back.
                          colour: project.active ? widget.colour : Paper.mute,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (!narrow) ...[const SizedBox(width: 12), ...toggles],
                ],
              );
              if (!narrow) return name;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  Padding(
                    padding: const EdgeInsets.only(left: 40),
                    child: Row(children: toggles),
                  ),
                ],
              );
            },
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.only(left: 56, bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final c in categories)
                        Row(
                          children: [
                            TextButton(
                              key: ValueKey('emoji-${project.id}-${c.id}'),
                              onPressed: () =>
                                  _pickCategoryEmoji(repo, project.id, c),
                              child: Text(
                                emojiForCategory(
                                  projectId: project.id,
                                  categoryId: c.id,
                                  configured: c.emoji,
                                ),
                                style: TextStyle(
                                  fontSize: fontSizeFor(context, 20),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                                style: c.active
                                    ? null
                                    : TextStyle(color: Paper.mute),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Switch(
                              value: c.active,
                              onChanged: (v) => runWithToast(context, () async {
                                await repo.setCategoryActive(
                                  project.id,
                                  c.id,
                                  v,
                                );
                                ref.invalidate(
                                  adminCategoriesByProjectProvider,
                                );
                              }),
                            ),
                          ],
                        ),
                    ],
                  ),
                  FieldRow(
                    children: [
                      CappedField(
                        width: FieldWidth.adminName,
                        child: TextField(
                          key: const ValueKey('category-name'),
                          controller: _catName,
                          focusNode: _catFocus,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => _addCategory(repo),
                          decoration: InputDecoration(
                            labelText: Copy.category,
                            errorText: catError,
                            errorMaxLines: 2,
                          ),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('add-category-${project.id}'),
                        tooltip: Copy.addCategory,
                        visualDensity: VisualDensity.compact,
                        onPressed: canAddCategory
                            ? () => _addCategory(repo)
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
