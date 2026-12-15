part of '../timesheet_screen.dart';

/// Save, usual-day, undo, and row mutation helpers for [TimesheetScreen].
extension _TimesheetMutations on _TimesheetScreenState {
  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    setState(() {});
    try {
      final repo = ref.read(tenantRepoProvider);
      final member = ref.read(memberProvider).value;
      final uid = ref.read(authUserProvider).value?.uid;
      final day = ref.read(selectedDayProvider);
      final projects = ref.read(assignedProjectsProvider).value ?? [];
      if (repo == null || member == null || uid == null) return;
      if (projects.isEmpty) {
        _warn(Copy.noProjects);
        return;
      }
      if (isFutureWorkDate(workDate: day, ianaTimeZone: member.timezone)) {
        _warn(_notYetCopy());
        return;
      }
      if (_writeBlock(member, day) case final reason?) {
        _warn(reason);
        return;
      }

      final personal =
          ref.read(personalizationProvider).value ?? Personalization.empty();
      final projectPick = _commitTyped(
        rankPickerItems([
          for (final p in projects)
            RankedItem(
              id: p.id,
              name: p.name,
              usageCount: personal.projectCounts[p.id] ?? 0,
              lastUsed: personal.lastUsedAt[p.id],
            ),
        ]),
        _projectController,
        _projectId,
      );
      _projectId = projectPick?.id;

      final project = projects.where((p) => p.id == _projectId).firstOrNull;
      final description = _descriptionController.text.trim();
      // A typed name that matches no project counts as no project.
      final missing = missingRequiredFields(
        project: project?.name ?? '',
        category: _categoryController.text,
        description: description,
      );
      if (missing.isNotEmpty) {
        _warn(missingFieldsMessage(missing));
        _focusFor(missing.first).requestFocus();
        return;
      }
      if (project == null) return; // Covered by missing above; promotes type.
      if (description.length < kMinDescriptionLength ||
          description.length > kMaxDescriptionLength) {
        _warn(
          description.length > kMaxDescriptionLength
              ? Copy.longDescription
              : Copy.shortDescription,
        );
        _descriptionFocus.requestFocus();
        return;
      }
      final parsedDuration = parseDurationInput(_durationController.text);
      if (parsedDuration == null) {
        _warn(Copy.badDuration);
        _durationFocus.requestFocus();
        return;
      }
      _setMinutes(parsedDuration);
      // Same one-shot batch the category field reads.
      final catSnap = ref.read(assignedCategoriesByProjectProvider);
      if (catSnap.hasError) {
        _warn(publicError(catSnap.error));
        return;
      }
      var cats = [
        for (final c in catSnap.value?[project.id] ?? const <TaskCategory>[])
          if (c.active) c,
      ];
      if (!catSnap.hasValue) {
        cats =
            (await repo.categoriesByProject({
              project.id,
            }))[project.id]?.where((c) => c.active).toList() ??
            const [];
        if (!mounted) return;
      }
      final rankedCats = rankPickerItems([
        for (final c in cats)
          RankedItem(
            id: c.id,
            name: c.name,
            usageCount: personal.categoryCounts['${project.id}:${c.id}'] ?? 0,
            lastUsed: personal.lastUsedAt['${project.id}:${c.id}'],
          ),
      ]);
      final catPick = _commitTyped(
        rankedCats,
        _categoryController,
        _categoryId,
      );
      _categoryId = catPick?.id;
      if (_categoryId == null) {
        _warn(missingFieldsMessage(const [RequiredField.category]));
        _categoryFocus.requestFocus();
        return;
      }
      final category = cats.where((c) => c.id == _categoryId).firstOrNull;
      if (category == null) {
        _warn(Copy.badCategory);
        _categoryFocus.requestFocus();
        return;
      }

      if (exceedsDayCap(_loggedMinutes(excludeId: _editingId), _minutes)) {
        _warn(Copy.dayTooLong);
        return;
      }
      final entries = ref.read(dayEntriesProvider).value ?? [];

      if (_editingId == null) {
        // Same identity/bump path as palette Add (_addFromCombo → _logCombo).
        final logged = await _logCombo(
          RankedCombo(
            projectId: project.id,
            categoryId: category.id,
            projectName: project.name,
            categoryName: category.name,
            description: description,
            durationMinutes: _minutes,
            score: 0,
            emojiConfigured: category.emoji,
          ),
        );
        if (logged && mounted) _clearFormKeepingPicks();
      } else {
        final editingId = _editingId;
        if (editingId == null) return;
        final current =
            _ledger.overrides[editingId] ??
            entries.where((e) => e.id == editingId).firstOrNull ??
            _ledger.pendingCreates[editingId] ??
            _ledger.restoring[editingId];
        if (current == null) {
          if (mounted) {
            setState(() => _editingId = null);
            _warn(Copy.deleted);
          }
          return;
        }
        final previous = current;
        final amended = TimeEntry(
          id: current.id,
          tenantId: current.tenantId,
          uid: current.uid,
          workDate: current.workDate,
          projectId: project.id,
          categoryId: category.id,
          projectName: project.name,
          categoryName: category.name,
          description: description,
          durationMinutes: _minutes,
          editableUntil: current.editableUntil,
          createdAt: current.createdAt,
          updatedAt: DateTime.now().toUtc(),
        );
        setState(() => _ledger.putOverride(amended));
        _clearFormKeepingPicks();
        _cheer(Copy.logged);
        // The row already shows the amend. The callable must not keep
        // Save and the palette disabled until it returns.
        if (current.id.startsWith('pending-')) {
          _ledger.pendingCreates[current.id] = amended;
          _ledger.clearOverride(current.id);
          _repaintLedger();
        } else {
          _commitAmended(repo, amended, previous);
        }
      }
    } catch (e) {
      _createFailed();
      if (mounted) _warn(publicError(e));
    } finally {
      _saving = false;
      if (mounted) setState(() {});
    }
  }

  void _enqueueEntryWrite(String id, Future<void> Function() write) {
    final previous = _entryWrites[id] ?? Future<void>.value();
    final next = previous.then<void>((_) {}, onError: (_, _) {}).then((
      _,
    ) async {
      if (!mounted) return;
      await write();
    });
    _entryWrites[id] = next;
    unawaited(
      next
          .whenComplete(() {
            if (identical(_entryWrites[id], next)) {
              unawaited(_entryWrites.remove(id));
            }
          })
          .catchError((Object _) {}),
    );
  }

  void _commitAmended(TenantRepo repo, TimeEntry amended, TimeEntry previous) {
    final tenantId = repo.tenantId;
    _enqueueEntryWrite(amended.id, () async {
      if (!mounted || ref.read(selectedTenantIdProvider) != tenantId) return;
      final current = _ledger.overrides[amended.id];
      // A newer edit is already on the card. Skip this body.
      if (current != null && !_sameLoggedFields(current, amended)) return;
      try {
        await repo.updateEntry(amended);
      } catch (e) {
        if (!mounted || ref.read(selectedTenantIdProvider) != tenantId) return;
        final still = _ledger.overrides[amended.id];
        if (still != null && !_sameLoggedFields(still, amended)) return;
        _ledger.putOverride(previous);
        if (_justLoggedId == previous.id) _justLoggedId = null;
        _repaintLedger();
        _warn(publicError(e));
      }
    });
  }

  void _createSucceeded(String id) {
    _awaitingEntryId = id;
    _awaitingDay = formatYmd(ref.read(selectedDayProvider));
  }

  void _createFailed() {
    _awaitingEntryId = null;
    _awaitingDay = null;
  }

  bool _savingCaptionVisible(String ymd, List<TimeEntry> listed) {
    if (_awaitingDay != ymd) return false;
    final id = _awaitingEntryId;
    if (id == null) return false;
    final resolved = _ledger.pendingToServer[id] ?? id;
    return listed.every((e) => e.id != id && e.id != resolved);
  }

  void _resolveAwaitingEntry(List<TimeEntry> listed) {
    final id = _awaitingEntryId;
    if (id == null) return;
    final resolved = _ledger.pendingToServer[id] ?? id;
    if (listed.any((e) => e.id == id || e.id == resolved)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _awaitingEntryId != id) return;
        _awaitingEntryId = null;
        _awaitingDay = null;
        _repaintLedger();
      });
    }
  }

  void _markLogged(String id) {
    // Clear first so a same-id bump restarts SuccessBurst / scale pulse.
    if (_justLoggedId == id) {
      _justLoggedId = null;
      _repaintLedger();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _markLogged(id);
      });
      return;
    }
    _justLoggedId = id;
    _repaintLedger();
    _justLoggedTimer?.cancel();
    _justLoggedTimer = Timer(Motion.hold + Motion.page, () {
      if (mounted && _justLoggedId == id) {
        _justLoggedId = null;
        _repaintLedger();
      }
    });
    _maybeAnnounceDayComplete();
  }

  /// Toast stand-down once when the day first crosses expected hours.
  void _maybeAnnounceDayComplete() {
    final member = ref.read(memberProvider).value;
    final day = ref.read(selectedDayProvider);
    final ymd = formatYmd(day);
    final expected = member?.expectedForWeekday(day.weekday) ?? 0;
    final logged = _loggedMinutes();
    if (expected <= 0 || logged < expected) return;
    if (_dayCompleteToastedYmd == ymd) return;
    _dayCompleteToastedYmd = ymd;
    _cheer(Copy.dayComplete);
  }

  void _savedToast(TenantRepo repo, String id) {
    showPaperToast(
      context,
      message: Copy.logged,
      kind: PaperToastKind.success,
      clear: true,
      action: SnackBarAction(
        label: Copy.undo,
        textColor: Paper.canvas,
        onPressed: () => _undoLogged(repo, id),
      ),
    );
  }

  void _savedBumpToast(TenantRepo repo, TimeEntry previous) {
    showPaperToast(
      context,
      message: Copy.logged,
      kind: PaperToastKind.success,
      clear: true,
      action: SnackBarAction(
        label: Copy.undo,
        textColor: Paper.canvas,
        onPressed: () => _undoBump(repo, previous),
      ),
    );
  }

  Future<void> _undoBump(TenantRepo repo, TimeEntry previous) async {
    final bumped = previous.id.startsWith('pending-')
        ? _ledger.pendingCreates[previous.id]
        : (_ledger.overrides[previous.id] ??
              (ref.read(dayEntriesProvider).value ?? const <TimeEntry>[])
                  .where((e) => e.id == previous.id)
                  .firstOrNull);
    setState(() {
      if (previous.id.startsWith('pending-')) {
        _ledger.pendingCreates[previous.id] = previous;
      } else {
        _ledger.putOverride(previous);
      }
      if (_justLoggedId == previous.id) _justLoggedId = null;
    });
    final tenantId = repo.tenantId;
    _enqueueEntryWrite(previous.id, () async {
      if (!mounted || ref.read(selectedTenantIdProvider) != tenantId) return;
      final current = previous.id.startsWith('pending-')
          ? _ledger.pendingCreates[previous.id]
          : _ledger.overrides[previous.id];
      if (current == null || !_sameLoggedFields(current, previous)) return;
      try {
        if (!previous.id.startsWith('pending-')) {
          await repo.updateEntry(previous);
        }
      } catch (e) {
        if (!mounted || ref.read(selectedTenantIdProvider) != tenantId) return;
        final still = previous.id.startsWith('pending-')
            ? _ledger.pendingCreates[previous.id]
            : _ledger.overrides[previous.id];
        if (bumped != null &&
            still != null &&
            _sameLoggedFields(still, previous)) {
          if (previous.id.startsWith('pending-')) {
            _ledger.pendingCreates[previous.id] = bumped;
          } else {
            _ledger.putOverride(bumped);
          }
          _repaintLedger();
        }
        _warn(publicError(e));
      }
    });
  }

  Future<void> _undoLogged(TenantRepo repo, String id) async {
    final knownServer = _ledger.pendingToServer[id];
    final job = _createJobs[id];
    if (id.startsWith('pending-') || job != null || knownServer != null) {
      setState(() {
        _ledger.cancelCreate(id);
        if (_justLoggedId == id) _justLoggedId = null;
      });
      String? serverId = knownServer;
      if (job != null) {
        serverId = await job ?? serverId;
      }
      serverId ??= _ledger.pendingToServer[id];
      if (serverId != null) {
        try {
          await repo.deleteEntry(serverId);
        } catch (e) {
          final message = publicError(e);
          await Future<void>.delayed(Motion.short);
          if (mounted) _warn(message);
        }
      }
      return;
    }
    TimeEntry? row;
    setState(() {
      final live = (ref.read(dayEntriesProvider).value ?? [])
          .where((e) => e.id == id)
          .firstOrNull;
      final overlay = _ledger.pendingCreates[id] ?? _ledger.overrides[id];
      row = live ?? overlay;
      final captured = row;
      if (captured != null) _sessionDeleted[id] = captured;
      _ledger.pendingCreates.remove(id);
      _ledger.clearOverride(id);
    });
    if (row != null) _scheduleDestroy(id);
    try {
      await repo.deleteEntry(id);
    } catch (e) {
      final message = publicError(e);
      await Future<void>.delayed(Motion.short);
      if (mounted) {
        _cancelDestroy(id);
        setState(() => _sessionDeleted.remove(id));
        _warn(message);
      }
    }
  }

  void _cheer(String message) {
    showPaperToast(context, message: message, kind: PaperToastKind.success);
  }

  FocusNode _focusFor(RequiredField field) => switch (field) {
    RequiredField.project => _projectFocus,
    RequiredField.category => _categoryFocus,
    RequiredField.description => _descriptionFocus,
  };

  void _warn(String message) {
    showPaperToast(context, message: message, kind: PaperToastKind.warning);
  }

  /// Overlay a create onto this screen only while it is still the origin workspace.
  bool _sameLoggedFields(TimeEntry a, TimeEntry b) =>
      a.projectId == b.projectId &&
      a.categoryId == b.categoryId &&
      a.description == b.description &&
      a.durationMinutes == b.durationMinutes;

  Future<String?> _finishCreate({
    required TenantRepo repo,
    required String pendingId,
    required String serverId,
    TimeEntry? sent,
  }) async {
    // Saved on the workspace that was current when the user confirmed it.
    // A later switch must leave that row. Cancel still deletes below, when
    // promoteCreate reports the overlay was dropped.
    if (ref.read(selectedTenantIdProvider) != repo.tenantId) {
      return null;
    }
    final kept = _ledger.promoteCreate(
      pendingId: pendingId,
      serverId: serverId,
    );
    if (!kept) {
      await _deleteOrphanServerEntry(repo, serverId);
      if (mounted) _repaintLedger();
      return null;
    }
    final overlay = _ledger.pendingCreates[serverId];
    if (overlay != null && sent != null && !_sameLoggedFields(overlay, sent)) {
      try {
        await repo.updateEntry(overlay);
      } catch (e) {
        if (mounted) _warn(publicError(e));
      }
    }
    if (mounted) _repaintLedger();
    return serverId;
  }

  Future<void> _deleteOrphanServerEntry(TenantRepo repo, String id) async {
    try {
      await repo.deleteEntry(id);
    } catch (e) {
      if (mounted) _warn(publicError(e));
    }
  }

  Future<void> _confirmRows(
    List<ProposedEntry> rows,
    String title, {
    bool usualDay = false,
  }) async {
    // _saving drops once the rows are on the card, before the writes land.
    // A second tap then found a full day and asked Replace or Add.
    if (_saving || _dealing) return;
    _dealing = true;
    try {
      await _confirmRowsOnce(rows, title, usualDay: usualDay);
    } finally {
      _dealing = false;
    }
  }

  Future<void> _confirmRowsOnce(
    List<ProposedEntry> rows,
    String title, {
    bool usualDay = false,
  }) async {
    // Ignore incomplete compose draft: do not validate/save it, and drop focus
    // so dialog Enter/Space cannot race into the compose Add/Save path.
    FocusManager.instance.primaryFocus?.unfocus();
    _saving = true;
    setState(() {});
    try {
      final day = ref.read(selectedDayProvider);
      final existing = _ledger.merge(
        live: ref.read(dayEntriesProvider).value ?? [],
        ymd: formatYmd(day),
        deletedIds: {..._sessionDeleted.keys, ..._sessionGone},
      );
      var replace = false;
      final remainingForDialog = skipCombosAlreadyOnDay(
        proposed: rows,
        onDay: existing,
      );
      if (existing.isNotEmpty) {
        final previewRows = remainingForDialog.isEmpty
            ? rows
            : remainingForDialog;
        final preview = previewRows
            .map(
              (r) =>
                  '• ${r.description} (${formatDurationMinutes(r.durationMinutes)})',
            )
            .join('\n');
        final nothingToAdd = remainingForDialog.isEmpty;
        final countNote = nothingToAdd
            ? Copy.nothingToAdd
            : Copy.usualToAdd(remainingForDialog.length);
        final choice = await showCalmDialog<String>(
          context: context,
          builder: (context) => CalmAlert(
            title: title,
            body:
                '${Copy.alreadyHasRows(existing.length)}\n$countNote\n\n$preview',
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, 'cancel'),
                child: const Text(Copy.cancel),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'replace'),
                child: const Text(Copy.replace),
              ),
              FilledButton(
                key: const ValueKey('deal-add'),
                autofocus: !nothingToAdd,
                onPressed: nothingToAdd
                    ? null
                    : () => Navigator.pop(context, 'append'),
                child: const Text(Copy.add),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (choice == null || choice == 'cancel') return;
        replace = choice == 'replace';
        if (!replace && remainingForDialog.isEmpty) {
          _cheer(Copy.usualAlreadyLogged);
          return;
        }
      }

      final repo = ref.read(tenantRepoProvider);
      final member = ref.read(memberProvider).value;
      final uid = ref.read(authUserProvider).value?.uid;
      final projects = ref.read(assignedProjectsProvider).value ?? [];
      if (repo == null || member == null || uid == null) return;
      if (isFutureWorkDate(workDate: day, ianaTimeZone: member.timezone)) {
        _warn(_notYetCopy());
        return;
      }
      if (_writeBlock(member, day) case final reason?) {
        _warn(reason);
        return;
      }
      var writable =
          <({ProposedEntry row, Project project, TaskCategory category})>[];
      final projectFor = {for (final p in projects) p.id: p};
      final needed = {
        for (final row in rows)
          if (projectFor.containsKey(row.projectId)) row.projectId,
      };
      // Prefer already-loaded palette batch + compose category streams. Avoid
      // collectionGroup refetch first - that path can fail hard and toast
      // Copy.error even when Usual/Copy data is fine and the draft is empty.
      final batched =
          ref.read(assignedCategoriesByProjectProvider).value ??
          const <String, List<TaskCategory>>{};
      final catsByProject = <String, List<TaskCategory>>{};
      for (final id in needed) {
        final live = ref.read(categoriesProvider(id)).value;
        final batch = batched[id];
        if (live != null) {
          catsByProject[id] = live;
        } else if (batch != null) {
          catsByProject[id] = batch;
        }
      }
      final missing = needed.difference(catsByProject.keys.toSet());
      if (missing.isNotEmpty) {
        // Per-project subcollection (same as the category field), not
        // collectionGroup — keep going when the batch query is unavailable.
        final loaded = await Future.wait(
          missing.map((id) async {
            try {
              return MapEntry(id, await repo.categories(id).first);
            } catch (_) {
              // Writable filter below warns with a clear toast if still empty.
              return null;
            }
          }),
        );
        catsByProject.addEntries(loaded.nonNulls);
        if (!mounted) return;
      }
      for (final row in rows) {
        final project = projectFor[row.projectId];
        if (project == null) continue;
        final category = (catsByProject[project.id] ?? const <TaskCategory>[])
            .where((c) => c.id == row.categoryId && c.active)
            .firstOrNull;
        if (category == null) continue;
        writable.add((row: row, project: project, category: category));
      }
      if (writable.isEmpty) {
        _warn(needed.isEmpty ? Copy.noProjects : Copy.badCategory);
        return;
      }
      // Demo MVP: Usual day / Copy last skip exact combos already on the day.
      // Pass Firestore rows, not [existing]: that list already includes overlay
      // pending-* ids, and merge would treat them as live.
      final onDay = _ledger.merge(
        live: ref.read(dayEntriesProvider).value ?? [],
        ymd: formatYmd(day),
        deletedIds: {..._sessionDeleted.keys, ..._sessionGone},
      );
      final proposedOnly = [
        for (final w in writable)
          ProposedEntry(
            projectId: w.row.projectId,
            categoryId: w.row.categoryId,
            description: w.row.description,
            durationMinutes: w.row.durationMinutes,
          ),
      ];
      final keptProposed = skipCombosAlreadyOnDay(
        proposed: proposedOnly,
        onDay: replace ? const <TimeEntry>[] : onDay,
      );
      if (keptProposed.isEmpty) {
        _cheer(Copy.usualAlreadyLogged);
        return;
      }
      final keptKeys = {
        for (final p in keptProposed)
          comboIdentityKey(
            projectId: p.projectId,
            categoryId: p.categoryId,
            description: p.description,
          ),
      };
      writable = [
        for (final w in writable)
          if (keptKeys.contains(
            comboIdentityKey(
              projectId: w.row.projectId,
              categoryId: w.row.categoryId,
              description: w.row.description,
            ),
          ))
            w,
      ];
      final skippedSome =
          writable.length < rows.length ||
          keptProposed.length < proposedOnly.length;
      final incoming = writable.fold<int>(
        0,
        (s, w) => s + w.row.durationMinutes,
      );
      final existingNow = _ledger.merge(
        live: ref.read(dayEntriesProvider).value ?? [],
        ymd: formatYmd(day),
        deletedIds: {..._sessionDeleted.keys, ..._sessionGone},
      );
      final existingTotal = replace
          ? 0
          : existingNow.fold<int>(0, (s, e) => s + e.durationMinutes);
      if (exceedsDayCap(existingTotal, incoming)) {
        _warn(Copy.dayTooLong);
        return;
      }
      final removed = <TimeEntry>[];
      var serverWrote = 0;
      try {
        final deleteJobs = <Future<void>>[];
        if (replace) {
          final ymd = formatYmd(day);
          _sessionDeleted.removeWhere((_, e) => e.workDate == ymd);
          for (final e in existingNow) {
            if (e.id.startsWith('pending-')) {
              final serverId = _ledger.cancelCreate(e.id);
              _createJobs.remove(e.id)?.ignore();
              if (serverId != null) {
                deleteJobs.add(repo.deleteEntry(serverId));
              }
              continue;
            }
            // Hide at once. The server delete joins the creates below.
            _sessionGone.add(e.id);
            removed.add(e);
            deleteJobs.add(() async {
              try {
                await repo.deleteEntry(e.id);
              } catch (_) {
                // Still on the server: put it back on the day.
                if (mounted) {
                  _sessionGone.remove(e.id);
                  _repaintLedger();
                }
                rethrow;
              }
            }());
          }
        }
        String? lastPendingId;
        final workDate = formatYmd(day);
        final batchJobs = <Future<String?>>[];
        for (final item in writable) {
          final pendingId = _ledger.nextPendingId();
          final now = DateTime.now().toUtc();
          final pending = TimeEntry(
            id: pendingId,
            tenantId: repo.tenantId,
            uid: uid,
            workDate: workDate,
            projectId: item.project.id,
            categoryId: item.category.id,
            projectName: item.project.name,
            categoryName: item.category.name,
            description: item.row.description,
            durationMinutes: item.row.durationMinutes,
            editableUntil: editableUntilUtc(
              workDate: day,
              ianaTimeZone: member.timezone,
            ),
            createdAt: now,
            updatedAt: now,
          );
          _ledger.putCreate(pending);
          lastPendingId = pendingId;
          final job = () async {
            try {
              final sent = _ledger.pendingCreates[pendingId];
              if (sent == null) return null;
              final id = await repo.createEntry(
                uid: uid,
                workDate: workDate,
                projectId: sent.projectId,
                categoryId: sent.categoryId,
                projectName: sent.projectName,
                categoryName: sent.categoryName,
                description: sent.description,
                durationMinutes: sent.durationMinutes,
              );
              serverWrote++;
              return await _finishCreate(
                repo: repo,
                pendingId: pendingId,
                serverId: id,
                sent: sent,
              );
            } catch (e) {
              if (mounted) {
                _ledger.pendingCreates.remove(pendingId);
                _repaintLedger();
              }
              rethrow;
            } finally {
              _createJobs.remove(pendingId)?.ignore();
            }
          }();
          _createJobs[pendingId] = job;
          batchJobs.add(job);
        }
        // The day already shows the deal. Writes finish without holding
        // the form, the palette, or the copy buttons.
        _saving = false;
        if (mounted) {
          setState(() {});
        } else {
          _repaintLedger();
        }
        if (!mounted) {
          if (replace && removed.isNotEmpty) {
            await settleAll(removed.map(repo.restoreEntry));
          }
          return;
        }
        // Deletes and creates together. Restore runs only after both
        // settle, so a late delete cannot erase a restored row.
        final deleteError = await settleAll(deleteJobs);
        final createError = await settleAll(batchJobs);
        final firstError = deleteError ?? createError;
        if (firstError != null) throw firstError;
        if (!mounted) return;
        if (ref.read(selectedTenantIdProvider) != repo.tenantId) {
          // The deal already landed on the origin workspace. Restoring
          // [removed] would undo a Replace that succeeded there.
          return;
        }
        if (lastPendingId != null) {
          final shownId =
              _ledger.pendingToServer[lastPendingId] ?? lastPendingId;
          _markLogged(shownId);
          _createSucceeded(shownId);
        } else {
          _createFailed();
        }
        _cheer(skippedSome ? Copy.someRowsSkipped : Copy.logged);
      } catch (e) {
        _createFailed();
        if (replace && serverWrote == 0 && removed.isNotEmpty) {
          // Restore is best-effort; the original error is the one to show.
          for (final e in removed) {
            _sessionGone.remove(e.id);
          }
          _repaintLedger();
          await settleAll(removed.map(repo.restoreEntry));
        }
        if (mounted) _warn(publicError(e));
      }
    } catch (e) {
      _createFailed();
      if (mounted) _warn(publicError(e));
    } finally {
      if (_saving) {
        _saving = false;
        if (mounted) setState(() {});
      }
    }
  }

  Future<void> _addFromCombo(RankedCombo combo) async {
    if (_saving) return;
    final member = ref.read(memberProvider).value;
    final day = ref.read(selectedDayProvider);
    if (ref.read(tenantRepoProvider) == null ||
        member == null ||
        ref.read(authUserProvider).value?.uid == null) {
      return;
    }
    if (isFutureWorkDate(workDate: day, ianaTimeZone: member.timezone)) {
      _warn(_notYetCopy());
      return;
    }
    if (_writeBlock(member, day) case final reason?) {
      _warn(reason);
      return;
    }
    await _logCombo(combo);
  }

  /// Shared palette/compose commit: bump duration on an exact live combo, else create.
  /// Returns false when validation blocked the write (form stays).
  Future<bool> _logCombo(RankedCombo combo) async {
    final repo = ref.read(tenantRepoProvider);
    final member = ref.read(memberProvider).value;
    final uid = ref.read(authUserProvider).value?.uid;
    final day = ref.read(selectedDayProvider);
    if (repo == null || member == null || uid == null) return false;
    final workDate = formatYmd(day);
    final live = ref.read(dayEntriesProvider).value ?? [];
    final listed = _ledger.merge(
      live: live,
      ymd: workDate,
      deletedIds: {..._sessionDeleted.keys, ..._sessionGone},
    );
    final existing = findComboOnDay(
      day: listed,
      projectId: combo.projectId,
      categoryId: combo.categoryId,
      description: combo.description,
    );
    if (existing != null) {
      final bumped = existing.durationMinutes + combo.durationMinutes;
      // excludeId already omits this row — add the new total, don't subtract again.
      if (exceedsDayCap(_loggedMinutes(excludeId: existing.id), bumped)) {
        _warn(Copy.dayTooLong);
        return false;
      }
      final previous = existing;
      final amended = TimeEntry(
        id: existing.id,
        tenantId: existing.tenantId,
        uid: existing.uid,
        workDate: existing.workDate,
        projectId: existing.projectId,
        categoryId: existing.categoryId,
        projectName: existing.projectName,
        categoryName: existing.categoryName,
        description: existing.description,
        durationMinutes: bumped,
        editableUntil: existing.editableUntil,
        createdAt: existing.createdAt,
        updatedAt: DateTime.now().toUtc(),
      );
      setState(() {
        if (existing.id.startsWith('pending-')) {
          _ledger.pendingCreates[existing.id] = amended;
        } else {
          _ledger.putOverride(amended);
        }
      });
      // Bounce onto the bumped row, then pulse. Undo restores prior duration.
      _markLogged(existing.id);
      _savedBumpToast(repo, previous);
      final tenantId = repo.tenantId;
      _enqueueEntryWrite(existing.id, () async {
        if (!mounted || ref.read(selectedTenantIdProvider) != tenantId) return;
        final current = existing.id.startsWith('pending-')
            ? _ledger.pendingCreates[existing.id]
            : _ledger.overrides[existing.id];
        if (current == null || !_sameLoggedFields(current, amended)) return;
        try {
          if (!existing.id.startsWith('pending-')) {
            await repo.updateEntry(amended);
          }
        } catch (e) {
          if (!mounted || ref.read(selectedTenantIdProvider) != tenantId) {
            return;
          }
          final still = existing.id.startsWith('pending-')
              ? _ledger.pendingCreates[existing.id]
              : _ledger.overrides[existing.id];
          if (still != null && !_sameLoggedFields(still, amended)) return;
          if (previous.id.startsWith('pending-')) {
            _ledger.pendingCreates[previous.id] = previous;
          } else {
            _ledger.putOverride(previous);
          }
          if (_justLoggedId == previous.id) _justLoggedId = null;
          _repaintLedger();
          showPaperToast(
            context,
            message: publicError(e),
            kind: PaperToastKind.warning,
            clear: true,
          );
        }
      });
      return true;
    }

    if (exceedsDayCap(_loggedMinutes(), combo.durationMinutes)) {
      _warn(Copy.dayTooLong);
      return false;
    }
    final pendingId = _ledger.nextPendingId();
    final now = DateTime.now().toUtc();
    final pending = TimeEntry(
      id: pendingId,
      tenantId: repo.tenantId,
      uid: uid,
      workDate: workDate,
      projectId: combo.projectId,
      categoryId: combo.categoryId,
      projectName: combo.projectName,
      categoryName: combo.categoryName,
      description: combo.description,
      durationMinutes: combo.durationMinutes,
      editableUntil: editableUntilUtc(
        workDate: day,
        ianaTimeZone: member.timezone,
      ),
      createdAt: now,
      updatedAt: now,
    );
    setState(() => _ledger.putCreate(pending));
    _markLogged(pendingId);
    _savedToast(repo, pendingId);
    final job = () async {
      try {
        final sent = _ledger.pendingCreates[pendingId];
        if (sent == null) return null;
        final id = await repo.createEntry(
          uid: uid,
          workDate: workDate,
          projectId: sent.projectId,
          categoryId: sent.categoryId,
          projectName: sent.projectName,
          categoryName: sent.categoryName,
          description: sent.description,
          durationMinutes: sent.durationMinutes,
        );
        return await _finishCreate(
          repo: repo,
          pendingId: pendingId,
          serverId: id,
          sent: sent,
        );
      } catch (e) {
        if (mounted) {
          _ledger.pendingCreates.remove(pendingId);
          _repaintLedger();
          showPaperToast(
            context,
            message: publicError(e),
            kind: PaperToastKind.warning,
            clear: true,
          );
        }
        return null;
      } finally {
        _createJobs.remove(pendingId)?.ignore();
      }
    }();
    _createJobs[pendingId] = job;
    return true;
  }

  RankedItem? _commitTyped(
    List<RankedItem> ranked,
    TextEditingController controller,
    String? selectedId,
  ) {
    final current = ranked.where((item) => item.id == selectedId).firstOrNull;
    final typed = controller.text.trim();
    if (current != null &&
        halfwidthAsciiGlyphs(current.name).toLowerCase() ==
            halfwidthAsciiGlyphs(typed).toLowerCase()) {
      return current;
    }
    final pick = typeaheadCommit(ranked, controller.text);
    if (pick != null) {
      if (controller.text != pick.name) controller.text = pick.name;
      return pick;
    }
    if (typed.isEmpty) return current;
    return null;
  }

  void _beginEdit(TimeEntry entry) {
    if (_sessionDeleted.containsKey(entry.id)) return;
    // Drop focus and hide compose before touching shared controllers. Updating
    // TextEditingController while the page form is still mounted, then
    // unmounting it in the same frame, races Flutter web TextInput.updateConfig
    // (null check on the detached input element).
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _draftBeforeEdit ??= (
        projectId: _projectId,
        categoryId: _categoryId,
        project: _projectController.text,
        category: _categoryController.text,
        description: _descriptionController.text,
        minutes: _minutes,
        pairKey: _durationPairKey,
        comboKey: _durationComboKey,
      );
      _composeOpenBeforeEdit = _composeOpen;
      _editingId = entry.id;
      _composeOpen = false;
      _projectId = entry.projectId;
      _categoryId = entry.categoryId;
    });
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _editingId != entry.id) return;
      _projectController.text = entry.projectName;
      _categoryController.text = entry.categoryName;
      final description = entry.description;
      _descriptionController.value = TextEditingValue(
        text: description,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: description.length,
        ),
      );
      _setMinutes(entry.durationMinutes);
      unawaited(
        _presentEditorModal(rankedProjects: rankedProjects, personal: personal),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editingId == entry.id) {
          _descriptionFocus.requestFocus();
        }
      });
    });
  }

  /// Delete from the amend modal: dismiss the sheet, then soft-delete.
  Future<void> _deleteFromEditor() async {
    final id = _editingId;
    if (id == null || _saving) return;
    final entries = ref.read(dayEntriesProvider).value ?? [];
    final entry =
        _ledger.overrides[id] ??
        entries.where((e) => e.id == id).firstOrNull ??
        _ledger.pendingCreates[id] ??
        _ledger.restoring[id];
    if (entry == null) {
      _cancelEdit();
      return;
    }
    // Cancel-dismiss clears amend mode after the modal is gone.
    _popEditorSheet(asCancel: true);
    await _deleteRow(entry);
  }

  Future<void> _deleteRow(TimeEntry entry) async {
    final repo = ref.read(tenantRepoProvider);
    if (repo == null) return;
    if (entry.id.startsWith('pending-') ||
        _createJobs.containsKey(entry.id) ||
        _ledger.pendingToServer.containsKey(entry.id)) {
      await _undoLogged(repo, entry.id);
      return;
    }
    setState(() {
      _ledger.dropRestore(entry.id);
      _sessionDeleted[entry.id] = entry;
      if (_editingId == entry.id) _editingId = null;
    });
    _scheduleDestroy(entry.id);
    // No confirm: the card folds away and the toast offers it back. Undo
    // outlives the grace (the row is only gone from the list by then). The
    // server soft-deletes now; Undo restores the same row through
    // save_entry, so writes stay server-side.
    showPaperToast(
      context,
      message: Copy.goneUndo,
      clear: true,
      action: SnackBarAction(
        label: Copy.undo,
        onPressed: () => _undeleteRow(entry),
      ),
    );
    final job = () async {
      try {
        await repo.deleteEntry(entry.id);
        return true;
      } catch (e) {
        if (mounted) {
          _cancelDestroy(entry.id);
          setState(() => _sessionDeleted.remove(entry.id));
          _warn(publicError(e));
        }
        return false;
      }
    }();
    _deleteJobs[entry.id] = job;
    await job;
    // Undelete treats a missing job as already succeeded; drop the future.
    if (identical(_deleteJobs[entry.id], job)) {
      _deleteJobs.remove(entry.id)?.ignore();
    }
  }

  Future<void> _undeleteRow(TimeEntry entry) async {
    final repo = ref.read(tenantRepoProvider);
    final member = ref.read(memberProvider).value;
    if (member != null) {
      if (_writeBlock(member, ref.read(selectedDayProvider))
          case final reason?) {
        _warn(reason);
        return;
      }
    }
    if (exceedsDayCap(_loggedMinutes(), entry.durationMinutes)) {
      _warn(Copy.dayTooLong);
      return;
    }
    _cancelDestroy(entry.id);
    // Back on the card at once, before the delete or the restore echo. Live
    // can still list the row (delete not echoed) or have dropped it (restore
    // not echoed); neither requires the member snapshot or a finished
    // delete_entry. The hold is the local overlay until save_entry confirms.
    setState(() {
      _sessionDeleted.remove(entry.id);
      _sessionGone.remove(entry.id);
      _sessionGoneEntries.remove(entry.id);
      _foldedIds.remove(entry.id);
      _ledger.holdRestore(entry);
    });
    if (repo == null) {
      _warn(Copy.error);
      return;
    }
    // A client-side delete_entry error is not "still on the server": pass 9
    // wrote deletedAt (HTTP 200) and skipping save_entry left the doc gone.
    await (_deleteJobs.remove(entry.id) ?? Future<bool>.value(true));
    if (!mounted) return;
    try {
      // Soft-delete left the doc with deletedAt; save_entry full-set clears it.
      await repo.updateEntry(entry);
      if (mounted) setState(() => _ledger.restoreSaved(entry.id));
    } catch (e) {
      if (!mounted) return;
      _warn(publicError(e));
    }
  }

  Future<void> _duplicate(TimeEntry entry) async {
    if (_saving) return;
    final repo = ref.read(tenantRepoProvider);
    final member = ref.read(memberProvider).value;
    final uid = ref.read(authUserProvider).value?.uid;
    final day = ref.read(selectedDayProvider);
    if (repo == null || member == null || uid == null) return;
    if (isFutureWorkDate(workDate: day, ianaTimeZone: member.timezone)) {
      _warn(_notYetCopy());
      return;
    }
    if (_writeBlock(member, day) case final reason?) {
      _warn(reason);
      return;
    }
    if (exceedsDayCap(_loggedMinutes(), entry.durationMinutes)) {
      _warn(Copy.dayTooLong);
      return;
    }
    final workDate = formatYmd(day);
    final alreadyOnDay = <String>{entry.id};
    final live = ref.read(dayEntriesProvider).asData?.value;
    if (live != null) {
      for (final row in live) {
        if (row.workDate != workDate) continue;
        if (_sessionDeleted.containsKey(row.id) ||
            _sessionGone.contains(row.id)) {
          continue;
        }
        if (row.projectId == entry.projectId &&
            row.categoryId == entry.categoryId &&
            row.description == entry.description &&
            row.durationMinutes == entry.durationMinutes) {
          alreadyOnDay.add(row.id);
        }
      }
    }
    final pendingId = _ledger.nextPendingId();
    final now = DateTime.now().toUtc();
    final pending = TimeEntry(
      id: pendingId,
      tenantId: repo.tenantId,
      uid: uid,
      workDate: workDate,
      projectId: entry.projectId,
      categoryId: entry.categoryId,
      projectName: entry.projectName,
      categoryName: entry.categoryName,
      description: entry.description,
      durationMinutes: entry.durationMinutes,
      editableUntil: editableUntilUtc(
        workDate: day,
        ianaTimeZone: member.timezone,
      ),
      createdAt: now,
      updatedAt: now,
    );
    setState(() => _ledger.putCreate(pending, alreadyOnDay: alreadyOnDay));
    _markLogged(pendingId);
    _savedToast(repo, pendingId);
    final job = () async {
      try {
        final sent = _ledger.pendingCreates[pendingId];
        if (sent == null) return null;
        final id = await repo.createEntry(
          uid: uid,
          workDate: workDate,
          projectId: sent.projectId,
          categoryId: sent.categoryId,
          projectName: sent.projectName,
          categoryName: sent.categoryName,
          description: sent.description,
          durationMinutes: sent.durationMinutes,
        );
        return await _finishCreate(
          repo: repo,
          pendingId: pendingId,
          serverId: id,
          sent: sent,
        );
      } catch (e) {
        if (mounted) {
          _ledger.pendingCreates.remove(pendingId);
          _repaintLedger();
          showPaperToast(
            context,
            message: publicError(e),
            kind: PaperToastKind.warning,
            clear: true,
          );
        }
        return null;
      } finally {
        _createJobs.remove(pendingId)?.ignore();
      }
    }();
    _createJobs[pendingId] = job;
  }
}
