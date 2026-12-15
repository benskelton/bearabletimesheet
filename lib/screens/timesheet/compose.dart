part of '../timesheet_screen.dart';

/// Form field, compose, and editor-sheet helpers for [TimesheetScreen].
extension _TimesheetCompose on _TimesheetScreenState {
  void _selectDescriptionOnFocus() {
    if (!_descriptionFocus.hasFocus) return;
    final text = _descriptionController.text;
    if (text.isEmpty) return;
    _descriptionController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
  }

  void _setMinutes(int minutes, {bool syncText = true, bool rebuild = true}) {
    _minutes = minutes;
    if (syncText) {
      _durationController.text = formatDurationMinutes(minutes);
    }
    final projectId = _projectId;
    final categoryId = _categoryId;
    _durationPairKey = '$projectId:$categoryId';
    final desc = _descriptionController.text.trim();
    if (projectId != null &&
        categoryId != null &&
        desc.length >= kMinDescriptionLength) {
      _durationComboKey = comboIdentityKey(
        projectId: projectId,
        categoryId: categoryId,
        description: desc,
      );
    }
    if (rebuild) setState(() {});
  }

  void _applyPairDuration() {
    if (_editingId != null) return;
    final projectId = _projectId;
    final categoryId = _categoryId;
    if (projectId == null || categoryId == null) return;
    final key = '$projectId:$categoryId';
    if (_durationPairKey == key) return;
    final personal =
        ref.read(personalizationProvider).value ?? Personalization.empty();
    final minutes = durationMinutesForPair(
      lastDurationByPair: personal.lastDurationByPair,
      lastDurationMinutes: personal.lastDurationMinutes,
      projectId: projectId,
      categoryId: categoryId,
    );
    if (minutes == null) {
      _durationPairKey = key;
      return;
    }
    _setMinutes(minutes);
  }

  /// When project+category+description resolve a combo, seed last combo duration.
  void _applyComboDuration() {
    if (_editingId != null) return;
    final projectId = _projectId;
    final categoryId = _categoryId;
    final description = _descriptionController.text.trim();
    if (projectId == null ||
        categoryId == null ||
        description.length < kMinDescriptionLength) {
      return;
    }
    final key = comboIdentityKey(
      projectId: projectId,
      categoryId: categoryId,
      description: description,
    );
    if (_durationComboKey == key) return;
    final personal =
        ref.read(personalizationProvider).value ?? Personalization.empty();
    final history = ref.read(historyProvider).value ?? [];
    final dayEntries = ref.read(dayEntriesProvider).value ?? [];
    final minutes = durationMinutesForCombo(
      history: [
        for (final e in history) e.asHistory,
        for (final e in dayEntries) e.asHistory,
      ],
      lastDurationByPair: personal.lastDurationByPair,
      lastDurationMinutes: personal.lastDurationMinutes,
      projectId: projectId,
      categoryId: categoryId,
      description: description,
    );
    _durationComboKey = key;
    if (minutes != null) {
      _setMinutes(minutes);
    }
  }

  List<String> _chipsForCurrentPair() {
    final personal =
        ref.read(personalizationProvider).value ?? Personalization.empty();
    return visibleDescriptionChips(
      context,
      descriptionChipsForPair(
        recentByPair: personal.recentByPair,
        frequentByPair: personal.frequentByPair,
        projectId: _projectId,
        categoryId: _categoryId,
        globalRecent: personal.globalRecent,
      ),
    );
  }

  bool _chipKeysActive() {
    final text = _descriptionController.text;
    if (text.isEmpty) return true;
    final sel = _descriptionController.selection;
    return sel.isValid && sel.start == 0 && sel.end == text.length;
  }

  KeyEventResult _onDescriptionKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (!_chipKeysActive()) return KeyEventResult.ignored;
    final chips = _chipsForCurrentPair();
    if (chips.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      setState(() {
        _chipHighlight = ((_chipHighlight ?? -1) + 1) % chips.length;
      });
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      setState(() {
        final current = _chipHighlight ?? 0;
        _chipHighlight = (current - 1 + chips.length) % chips.length;
      });
      return KeyEventResult.handled;
    }
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      if (HardwareKeyboard.instance.isShiftPressed) {
        return KeyEventResult.ignored;
      }
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final i = _chipHighlight;
      if (i != null && i >= 0 && i < chips.length) {
        _pickDescriptionChip(chips[i]);
        return KeyEventResult.handled;
      }
      // Empty + Tab matches Enter: take the first chip and move to Duration.
      if (_descriptionController.text.isEmpty) {
        _pickDescriptionChip(chips.first);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter && event is KeyDownEvent) {
      final i = _chipHighlight;
      if (i != null && i >= 0 && i < chips.length) {
        _pickDescriptionChip(chips[i]);
        return KeyEventResult.handled;
      }
      if (_descriptionController.text.isEmpty) {
        _pickDescriptionChip(chips.first);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _clearFormKeepingPicks() {
    _descriptionController.clear();
    _chipHighlight = null;
    final fromSheet = _sheetShowing;
    if (fromSheet) {
      // Keep _editingId until the route completes so the page compose stays
      // unmounted while the modal is still up. Clearing amend mode first
      // remounted compose under the dialog (dual TextField attachment) and
      // flashed "A new thing", so Save could race into the create path.
      _popEditorSheet(asCancel: false);
      return;
    }
    final restoreCompose = _composeOpenBeforeEdit;
    _restoreDraft();
    setState(() {
      _editingId = null;
      _composeOpenBeforeEdit = null;
      if (restoreCompose != null) {
        _composeOpen = restoreCompose;
      } else {
        // Wide compose save: stay open. Narrow compose sheet: collapse.
        _composeOpen = true;
      }
    });
    _descriptionFocus.requestFocus();
  }

  bool _isCompactLayout() {
    final size = MediaQuery.sizeOf(context);
    return size.width < PageWidth.compact || smallLayout(size);
  }

  void _onEditorRouteComplete() {
    _sheetShowing = false;
    _sheetSetState = null;
    _sheetContext = null;
    if (!mounted) return;
    // Delete from the editor clears _editingId before this runs.
    _restoreDraft();
    if (_sheetDismissAsCancel) {
      if (_editingId != null) {
        final restore = _composeOpenBeforeEdit;
        _editingId = null;
        _composeOpenBeforeEdit = null;
        if (restore != null) _composeOpen = restore;
        _chipHighlight = null;
      } else if (_composeOpen) {
        _composeOpen = false;
      }
    } else if (_editingId != null || _composeOpenBeforeEdit != null) {
      // Save / delete / programmatic dismiss: drop amend mode once the modal
      // is gone, then restore compose.
      final restore = _composeOpenBeforeEdit;
      _editingId = null;
      _composeOpenBeforeEdit = null;
      if (restore != null) {
        _composeOpen = restore;
      } else if (!_isCompactLayout()) {
        _composeOpen = true;
      }
    }
    setState(() {});
  }

  /// Narrow compose: bottom sheet (unchanged affordance).
  Future<void> _presentEditorSheet({
    required List<RankedItem> rankedProjects,
    required Personalization personal,
  }) async {
    if (_sheetShowing || !mounted) return;
    _sheetShowing = true;
    _sheetDismissAsCancel = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Paper.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheet) {
            _sheetSetState = setSheet;
            _sheetContext = sheetContext;
            final inset = MediaQuery.viewInsetsOf(sheetContext).bottom;
            final height = MediaQuery.sizeOf(sheetContext).height;
            return SizedBox(
              height: height * 0.62 + inset,
              child: Padding(
                key: const ValueKey('editor-sheet'),
                padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + inset),
                child: Column(
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Paper.rule,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        child: _form(rankedProjects, personal),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(_onEditorRouteComplete);
  }

  /// Edit (all sizes): scale-up modal matching the add-card format.
  Future<void> _presentEditorModal({
    required List<RankedItem> rankedProjects,
    required Personalization personal,
  }) async {
    if (_sheetShowing || !mounted) return;
    _sheetShowing = true;
    _sheetDismissAsCancel = true;
    final reduced = MediaQuery.disableAnimationsOf(context);
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: Copy.cancel,
      barrierColor: Paper.ink.withValues(alpha: 0.34),
      transitionDuration: reduced ? Duration.zero : Motion.page,
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return SafeArea(
          child: StatefulBuilder(
            builder: (dialogContext, setSheet) {
              _sheetSetState = setSheet;
              _sheetContext = dialogContext;
              final inset = MediaQuery.viewInsetsOf(dialogContext).bottom;
              return Shortcuts(
                shortcuts: {
                  const SingleActivator(LogicalKeyboardKey.escape):
                      const _EscapeIntent(),
                  const SingleActivator(
                    LogicalKeyboardKey.enter,
                    control: true,
                  ): const _SaveIntent(),
                  const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                      const _SaveIntent(),
                },
                child: Actions(
                  actions: {
                    _EscapeIntent: CallbackAction<_EscapeIntent>(
                      onInvoke: (_) {
                        _cancelEdit();
                        return null;
                      },
                    ),
                    _SaveIntent: CallbackAction<_SaveIntent>(
                      onInvoke: (_) {
                        if (!_saving) unawaited(_save());
                        return null;
                      },
                    ),
                  },
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + inset),
                      child: ConstrainedBox(
                        key: const ValueKey('editor-sheet'),
                        constraints: const BoxConstraints(
                          maxWidth: FieldWidth.description + 24,
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: SingleChildScrollView(
                            child: _form(rankedProjects, personal),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Motion.out,
          reverseCurve: Motion.inCurve,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    ).whenComplete(_onEditorRouteComplete);
  }

  void _popEditorSheet({required bool asCancel}) {
    if (!_sheetShowing) return;
    _sheetDismissAsCancel = asCancel;
    // Must match showGeneralDialog(useRootNavigator: true).
    final nav = Navigator.of(context, rootNavigator: true);
    if (nav.canPop()) nav.pop();
  }

  void _openCompose() {
    if (_composeOpen) return;
    setState(() => _composeOpen = true);
    final projects = (ref.read(assignedProjectsProvider).value ?? [])
        .where((p) => p.active)
        .toList();
    final personal =
        ref.read(personalizationProvider).value ?? Personalization.empty();
    final rankedProjects = rankPickerItems([
      for (final p in projects)
        RankedItem(
          id: p.id,
          name: p.name,
          usageCount: personal.projectCounts[p.id] ?? 0,
          lastUsed: personal.lastUsedAt[p.id],
        ),
    ]);
    // Small windows keep the form on the page. A medium narrow window
    // opens it in a sheet.
    if (_isCompactLayout() && !_phone(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(
          _presentEditorSheet(
            rankedProjects: rankedProjects,
            personal: personal,
          ),
        );
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_projectId != null && _categoryId != null) {
        _descriptionFocus.requestFocus();
      } else if (_projectId != null) {
        _categoryFocus.requestFocus();
      } else {
        _projectFocus.requestFocus();
      }
    });
  }

  void _cancelEdit() {
    _chipHighlight = null;
    if (_sheetShowing) {
      // Dismiss as cancel so _onEditorRouteComplete restores compose and
      // clears amend mode after the modal is gone (no dual TextField attach).
      _popEditorSheet(asCancel: true);
      return;
    }
    _composeOpen = _composeOpenBeforeEdit ?? true;
    _editingId = null;
    _composeOpenBeforeEdit = null;
    _restoreDraft();
    setState(() {});
    _descriptionFocus.requestFocus();
  }

  /// Puts back the compose draft held by [_beginEdit]. No-op outside an edit.
  void _restoreDraft() {
    final d = _draftBeforeEdit;
    _draftBeforeEdit = null;
    if (d == null) return;
    _projectId = d.projectId;
    _categoryId = d.categoryId;
    _projectController.text = d.project;
    _categoryController.text = d.category;
    _descriptionController.text = d.description;
    _setMinutes(d.minutes, rebuild: false);
    _durationPairKey = d.pairKey;
    _durationComboKey = d.comboKey;
  }

  void _pickDescriptionChip(String text) {
    final trimmed = text.trim();
    _chipHighlight = null;
    _descriptionController.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection(baseOffset: 0, extentOffset: trimmed.length),
    );
    _durationComboKey = null;
    _applyComboDuration();
    _durationFocus.requestFocus();
    _durationController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _durationController.text.length,
    );
  }
}
