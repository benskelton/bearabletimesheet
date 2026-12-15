/// Client-side overlay for day entries that have not yet reconciled with
/// Firestore: pending creates and in-flight amends.
///
/// Live stream rows win once they appear (or match) so the overlay can drop.
library;

import 'package:bearabletimesheet/domain/models.dart';

class OptimisticLedger {
  final Map<String, TimeEntry> pendingCreates = {};
  final Map<String, TimeEntry> overrides = {};
  final Map<String, String> pendingToServer = {};
  final Set<String> cancelledCreates = {};

  /// Undeleted rows held on the day until their restore is saved and live
  /// shows them again. Live may still list the row (delete not yet echoed)
  /// or have dropped it (restore not yet echoed); neither may hide it.
  final Map<String, TimeEntry> restoring = {};
  final Set<String> _restoreSaved = {};

  /// Ids whose live list went missing after a restore was held. A stale
  /// live row that is still present when [restoreSaved] runs must not
  /// drop the hold: the delete echo can arrive next and hide the last
  /// row of a day.
  final Set<String> _restoreSawAbsent = {};

  /// Ids already on the day when a pending row was added. A duplicate matches
  /// those rows field for field; they are not the saved echo of this create.
  final Map<String, Set<String>> _alreadyOnDay = {};

  int _seq = 0;

  String nextPendingId() => 'pending-${++_seq}';

  void putCreate(TimeEntry entry, {Set<String> alreadyOnDay = const {}}) {
    pendingCreates[entry.id] = entry;
    cancelledCreates.remove(entry.id);
    pendingToServer.remove(entry.id);
    if (alreadyOnDay.isEmpty) {
      _alreadyOnDay.remove(entry.id);
    } else {
      _alreadyOnDay[entry.id] = Set<String>.of(alreadyOnDay);
    }
  }

  /// Remap a pending create to the server id; keep showing it until [live] has it.
  /// Returns false when the create was cancelled and the caller should delete [serverId].
  bool promoteCreate({required String pendingId, required String serverId}) {
    pendingToServer[pendingId] = serverId;
    _alreadyOnDay.remove(pendingId);
    if (cancelledCreates.remove(pendingId)) {
      pendingCreates.remove(pendingId);
      return false;
    }
    final pending = pendingCreates.remove(pendingId);
    if (pending == null) {
      return !cancelledCreates.contains(pendingId);
    }
    pendingCreates[serverId] = TimeEntry(
      id: serverId,
      tenantId: pending.tenantId,
      uid: pending.uid,
      workDate: pending.workDate,
      projectId: pending.projectId,
      categoryId: pending.categoryId,
      projectName: pending.projectName,
      categoryName: pending.categoryName,
      description: pending.description,
      durationMinutes: pending.durationMinutes,
      editableUntil: pending.editableUntil,
      createdAt: pending.createdAt,
      updatedAt: pending.updatedAt,
    );
    return true;
  }

  /// Hide a pending create immediately. Returns the server id if already known.
  String? cancelCreate(String id) {
    cancelledCreates.add(id);
    pendingCreates.remove(id);
    _alreadyOnDay.remove(id);
    final serverId = pendingToServer[id];
    if (serverId != null) {
      pendingCreates.remove(serverId);
    }
    return serverId;
  }

  void holdRestore(TimeEntry entry) {
    restoring[entry.id] = entry;
    _restoreSaved.remove(entry.id);
    _restoreSawAbsent.remove(entry.id);
  }

  /// The restore write landed. Drop the hold once live lists the row
  /// after it has been seen missing (the delete echo).
  void restoreSaved(String id) {
    if (restoring.containsKey(id)) _restoreSaved.add(id);
  }

  void dropRestore(String id) {
    restoring.remove(id);
    _restoreSaved.remove(id);
    _restoreSawAbsent.remove(id);
  }

  void putOverride(TimeEntry entry) {
    overrides[entry.id] = entry;
  }

  void clearOverride(String id) {
    overrides.remove(id);
  }

  void clear() {
    pendingCreates.clear();
    overrides.clear();
    pendingToServer.clear();
    cancelledCreates.clear();
    _alreadyOnDay.clear();
    restoring.clear();
    _restoreSaved.clear();
    _restoreSawAbsent.clear();
  }

  bool _sameFields(TimeEntry a, TimeEntry b) =>
      a.projectId == b.projectId &&
      a.categoryId == b.categoryId &&
      a.description == b.description &&
      a.durationMinutes == b.durationMinutes;

  void _dropSettled(List<TimeEntry> live) {
    bool liveMatches(TimeEntry over) {
      final row = live.where((e) => e.id == over.id).firstOrNull;
      if (row == null) return false;
      return _sameFields(row, over);
    }

    // Firestore ids only. Drop the overlay when live matches it, not merely
    // when the id exists — a bump/edit can land after createEntry was sent.
    pendingCreates.removeWhere(
      (id, over) => !id.startsWith('pending-') && liveMatches(over),
    );
    overrides.removeWhere((id, over) => liveMatches(over));
    final liveIds = {for (final e in live) e.id};
    for (final id in [...restoring.keys]) {
      if (!liveIds.contains(id)) {
        _restoreSawAbsent.add(id);
        continue;
      }
      if (_restoreSaved.contains(id) && _restoreSawAbsent.contains(id)) {
        restoring.remove(id);
        _restoreSaved.remove(id);
        _restoreSawAbsent.remove(id);
      }
    }
  }

  /// A pending id and its saved id are different keys. Once [live] already
  /// has that saved row, drawing the pending row too is the extra card.
  /// A bumped pending (different duration) stays visible.
  /// Rows in [_alreadyOnDay] were there before this create (the row a
  /// duplicate copied). Another create's server id is that create's echo.
  bool _liveAlreadyShows(
    TimeEntry pending,
    List<TimeEntry> live,
    Set<String> deletedIds,
  ) {
    if (!pending.id.startsWith('pending-')) return false;
    final already = _alreadyOnDay[pending.id];
    for (final row in live) {
      if (row.id == pending.id || row.workDate != pending.workDate) continue;
      if (deletedIds.contains(row.id)) continue;
      if (already != null && already.contains(row.id)) continue;
      if (_echoOfAnother(row.id, pending.id)) continue;
      if (_sameFields(row, pending)) return true;
    }
    return false;
  }

  bool _echoOfAnother(String liveId, String pendingId) {
    for (final MapEntry(:key, :value) in pendingToServer.entries) {
      if (key != pendingId && value == liveId) return true;
    }
    return false;
  }

  /// Merge Firestore [live] with pending creates and amends for [ymd].
  /// [deletedIds] are session-deleted (optimistic delete) and stay hidden.
  List<TimeEntry> merge({
    required List<TimeEntry> live,
    required String ymd,
    required Set<String> deletedIds,
  }) {
    _dropSettled(live);
    final byId = <String, TimeEntry>{
      for (final e in live)
        if (e.workDate == ymd && !deletedIds.contains(e.id)) e.id: e,
    };
    for (final MapEntry(:key, :value) in overrides.entries) {
      if (value.workDate == ymd && !deletedIds.contains(key)) {
        byId[key] = value;
      }
    }
    for (final e in restoring.values) {
      if (e.workDate == ymd && !deletedIds.contains(e.id)) {
        byId.putIfAbsent(e.id, () => e);
      }
    }
    for (final e in pendingCreates.values) {
      if (e.workDate == ymd &&
          !deletedIds.contains(e.id) &&
          !_liveAlreadyShows(e, live, deletedIds)) {
        // Overlay wins until live matches (removed above). putIfAbsent would
        // let a stale createEntry snapshot replace a bump/edit.
        byId[e.id] = e;
      }
    }
    final list = byId.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  /// Minutes for each of [ymds], one reconcile for the whole week strip.
  Map<String, int> loggedMinutesByYmd({
    required List<TimeEntry> live,
    required Iterable<String> ymds,
    required Set<String> deletedIds,
  }) {
    _dropSettled(live);
    final wanted = {...ymds};
    final totals = {for (final ymd in wanted) ymd: 0};
    final byId = <String, TimeEntry>{};
    for (final e in live) {
      if (wanted.contains(e.workDate) && !deletedIds.contains(e.id)) {
        byId[e.id] = e;
      }
    }
    for (final MapEntry(:key, :value) in overrides.entries) {
      if (wanted.contains(value.workDate) && !deletedIds.contains(key)) {
        byId[key] = value;
      }
    }
    for (final e in restoring.values) {
      if (wanted.contains(e.workDate) && !deletedIds.contains(e.id)) {
        byId.putIfAbsent(e.id, () => e);
      }
    }
    for (final e in pendingCreates.values) {
      if (wanted.contains(e.workDate) &&
          !deletedIds.contains(e.id) &&
          !_liveAlreadyShows(e, live, deletedIds)) {
        byId[e.id] = e;
      }
    }
    for (final e in byId.values) {
      totals[e.workDate] = totals[e.workDate]! + e.durationMinutes;
    }
    return totals;
  }

  int loggedMinutes({
    required List<TimeEntry> live,
    required String ymd,
    required Set<String> deletedIds,
    String? excludeId,
  }) {
    return merge(live: live, ymd: ymd, deletedIds: deletedIds)
        .where((e) => e.id != excludeId)
        .fold<int>(0, (sum, e) => sum + e.durationMinutes);
  }
}
