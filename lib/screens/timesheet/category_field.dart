part of '../timesheet_screen.dart';

class _CategoryField extends ConsumerWidget {
  const _CategoryField({
    required this.projectId,
    required this.personal,
    required this.controller,
    required this.focusNode,
    required this.selectedId,
    required this.onSelected,
    required this.onSubmitted,
    this.style,
  });

  final String? projectId;
  final Personalization personal;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? selectedId;
  final ValueChanged<String?> onSelected;
  final VoidCallback onSubmitted;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectId = this.projectId;
    if (projectId == null || ref.watch(tenantRepoProvider) == null) {
      return RankedCombobox(
        label: Copy.category,
        items: const [],
        focusNode: focusNode,
        controller: controller,
        enabled: false,
        style: style,
        onSelected: (_) {},
      );
    }
    // Categories come from the one batched fetch made when the page loads,
    // read synchronously, so a project change never shows the last
    // project's list while a fresh query loads.
    final categoriesAsync = ref.watch(assignedCategoriesByProjectProvider);
    final byProject = categoriesAsync.value;
    final loaded = collectionReadReady(
      hasValue: categoriesAsync.hasValue,
      hasError: categoriesAsync.hasError,
    );
    final cats = [
      for (final c in byProject?[projectId] ?? const <TaskCategory>[])
        if (c.active) c,
    ];
    final ranked = rankPickerItems([
      for (final c in cats)
        RankedItem(
          id: c.id,
          name: c.name,
          usageCount: personal.categoryCounts['$projectId:${c.id}'] ?? 0,
          lastUsed: personal.lastUsedAt['$projectId:${c.id}'],
        ),
    ]);
    final selectedValid = ranked.any((c) => c.id == selectedId);
    if (loaded && selectedValid && controller.text.isEmpty) {
      final match = ranked.firstWhere((c) => c.id == selectedId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || controller.text.isNotEmpty) return;
        controller.text = match.name;
      });
    } else if (loaded && !selectedValid) {
      final resolved = resolveCategorySelection(
        categories: ranked,
        selectedId: selectedId,
        lastCategoryId: projectId == personal.lastProjectId
            ? personal.lastCategoryId
            : null,
        currentName: controller.text,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (resolved == null) {
          if (controller.text.trim().isNotEmpty) controller.clear();
          if (selectedId != null) onSelected(null);
          return;
        }
        if (controller.text != resolved.name) {
          controller.text = resolved.name;
        }
        final wasEmpty = selectedId == null;
        if (resolved.id != selectedId) onSelected(resolved.id);
        // Sole category filled while this field holds focus — move on.
        if (wasEmpty && ranked.length == 1 && focusNode.hasFocus) {
          onSubmitted();
        }
      });
    }
    return RankedCombobox(
      // New project, fresh combobox: no options or filter carried over.
      key: ValueKey('category-combobox-$projectId'),
      label: Copy.category,
      items: ranked,
      focusNode: focusNode,
      controller: controller,
      style: style,
      emptyListLabel: loaded ? Copy.noCategories : null,
      onSelected: (item) => onSelected(item?.id),
      onSubmitted: onSubmitted,
    );
  }
}
