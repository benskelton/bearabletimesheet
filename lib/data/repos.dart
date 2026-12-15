import 'dart:async';
import 'dart:typed_data';

import 'package:bearabletimesheet/data/api.dart';
import 'package:bearabletimesheet/platform/load_trace.dart';
import 'package:bearabletimesheet/data/icon_upload.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Firestore `whereIn` / `notIn` / `arrayContainsAny` limit.
const kFirestoreWhereInLimit = 30;

/// Disk cache emits before the server. An empty cache snapshot is a cold
/// miss, not an empty day, an empty project list, or an empty category
/// list. A cache snapshot that already has documents is safe to paint;
/// the server snapshot still follows.
bool publishFirestoreSnapshot({
  required bool fromCache,
  required bool hasDocuments,
}) => !fromCache || hasDocuments;

/// A provider collection (projects, categories, history) may be shown as
/// empty only when it has a value and is not in error. Loading and error
/// are not "none yet".
bool collectionReadReady({required bool hasValue, required bool hasError}) =>
    hasValue && !hasError;

List<List<String>> whereInChunks(
  List<String> ids, {
  int limit = kFirestoreWhereInLimit,
}) {
  if (ids.isEmpty) return const [];
  return [
    for (var i = 0; i < ids.length; i += limit)
      ids.sublist(i, i + limit > ids.length ? ids.length : i + limit),
  ];
}

/// In-flight one-shot project reads, shared across providers that rebuild.
final _inflightProjectReads = <String, Future<List<Project>>>{};

/// How many [_getProjects] calls started. Tests use this to prove sharing.
int debugProjectReadAttempts = 0;

void debugResetProjectReadSharing() {
  _inflightProjectReads.clear();
  debugProjectReadAttempts = 0;
}

Future<List<Project>> _sharedProjectRead(
  String key,
  Future<List<Project>> Function() read,
) {
  final existing = _inflightProjectReads[key];
  if (existing != null) return existing;
  // Future.sync so a read that throws before its first await still lands in
  // the map first and is then cleared, rather than sticking there failed.
  // Block body: Map.remove returns this Future, and waiting on it deadlocks.
  final future = Future.sync(read).whenComplete(() {
    unawaited(_inflightProjectReads.remove(key));
  });
  _inflightProjectReads[key] = future;
  return future;
}

/// Tests drive the in-flight map without going through Firestore.
Future<List<Project>> debugSharedProjectRead(
  String key,
  Future<List<Project>> Function() read,
) => _sharedProjectRead(key, read);

class TenantRepo {
  TenantRepo(this.tenantId, {FirebaseFirestore? db, FunctionsApi? api})
    : _db = db ?? FirebaseFirestore.instance,
      _api = api ?? FunctionsApi.instance;

  final String tenantId;
  final FirebaseFirestore _db;
  final FunctionsApi _api;

  DocumentReference<Map<String, dynamic>> get _tenant =>
      _db.collection('tenants').doc(tenantId);

  Stream<TenantMember> member(String uid) => _tenant
      .collection('members')
      .doc(uid)
      .snapshots()
      .map(TenantMember.fromDoc);

  Stream<List<TenantMember>> members() => _tenant
      .collection('members')
      .snapshots()
      .map((s) => s.docs.map(TenantMember.fromDoc).toList());

  Stream<List<TenantInvite>> invites() => _tenant
      .collection('invites')
      .snapshots()
      .map(
        (s) => [
          for (final d in s.docs)
            if (TenantInvite.fromDoc(d) case final invite when invite.isPending)
              invite,
        ],
      );

  Stream<List<Project>> allProjects() => _tenant
      .collection('projects')
      .snapshots(includeMetadataChanges: true)
      .map((s) {
        loadTrace('projects-listen', 'fromCache=${s.metadata.isFromCache}');
        return (
          projects: s.docs.map(Project.fromDoc).toList(),
          fromCache: s.metadata.isFromCache,
        );
      })
      .where(
        (snap) => publishFirestoreSnapshot(
          fromCache: snap.fromCache,
          hasDocuments: snap.projects.isNotEmpty,
        ),
      )
      .map((snap) => snap.projects);

  /// Prefer the disk cache so a hard reload can paint projects at once.
  /// The server is queried only when the cache is empty (a cold visit).
  /// Use a one-shot Source.server get, not Listen: a proxy that drops the
  /// WebChannel stream can leave the SDK in offline mode, and
  /// serverAndCache then answers from an empty cache.
  Future<List<Project>> loadAllProjects() {
    return _sharedProjectRead(
      '$tenantId|all',
      () => _getProjects(_tenant.collection('projects')),
    );
  }

  Future<List<Project>> loadAssignedProjects(List<String> ids) {
    final ordered = _orderedIds(ids);
    if (ordered.isEmpty) return Future.value(const []);
    return _sharedProjectRead('$tenantId|${ordered.join(',')}', () async {
      final snaps = await Future.wait([
        for (final part in whereInChunks(ordered))
          _getProjects(
            _tenant
                .collection('projects')
                .where(FieldPath.documentId, whereIn: part),
          ),
      ]);
      final byId = <String, Project>{
        for (final list in snaps)
          for (final p in list) p.id: p,
      };
      return [for (final id in ordered) ?byId[id]];
    });
  }

  static const _projectCacheTimeout = Duration(seconds: 2);
  static const _projectReadTimeout = Duration(seconds: 10);

  List<Project>? _projectsIfAuthoritative(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) {
    if (!publishFirestoreSnapshot(
      fromCache: snap.metadata.isFromCache,
      hasDocuments: snap.docs.isNotEmpty,
    )) {
      return null;
    }
    return [for (final d in snap.docs) Project.fromDoc(d)];
  }

  Future<List<Project>> _getProjects(Query<Map<String, dynamic>> query) async {
    debugProjectReadAttempts++;
    loadTrace('project-cache-start');
    final cacheStarted = DateTime.now();
    try {
      final snap = await query
          .get(const GetOptions(source: Source.cache))
          .timeout(_projectCacheTimeout);
      final cached = _projectsIfAuthoritative(snap);
      final ms = DateTime.now().difference(cacheStarted).inMilliseconds;
      loadTrace(
        'project-cache-end',
        cached != null
            ? 'count=${cached.length} hit ms=$ms'
            : 'count=${snap.docs.length} miss ms=$ms',
      );
      if (cached != null) return cached;
    } catch (e) {
      final ms = DateTime.now().difference(cacheStarted).inMilliseconds;
      loadTrace(
        'project-cache-end',
        '${e is TimeoutException ? 'timeout' : 'error'} ms=$ms',
      );
    }
    Object? last;
    for (var attempt = 0; attempt < 2; attempt++) {
      loadTrace('project-server-start', 'attempt=${attempt + 1}');
      final started = DateTime.now();
      try {
        // One-shot HTTP. Do not call enableNetwork() here: a redundant
        // enable while the client is already online races the watch
        // stream (firebase-js-sdk#9968, #10405 → assertions ca9/b815).
        final snap = await query
            .get(const GetOptions(source: Source.server))
            .timeout(_projectReadTimeout);
        final projects = _projectsIfAuthoritative(snap);
        final ms = DateTime.now().difference(started).inMilliseconds;
        if (projects != null) {
          loadTrace(
            'project-server-end',
            'attempt=${attempt + 1} ok count=${projects.length} ms=$ms',
          );
          return projects;
        }
        loadTrace('project-server-end', 'attempt=${attempt + 1} error ms=$ms');
        last = StateError('projects snapshot was not authoritative');
      } catch (e) {
        final ms = DateTime.now().difference(started).inMilliseconds;
        loadTrace(
          'project-server-end',
          'attempt=${attempt + 1} '
              '${e is TimeoutException ? 'timeout' : 'error'} ms=$ms',
        );
        last = e;
      }
    }
    Error.throwWithStackTrace(last!, StackTrace.current);
  }

  List<String> _orderedIds(List<String> ids) {
    final seen = <String>{};
    return [
      for (final id in ids)
        if (id.isNotEmpty && seen.add(id)) id,
    ];
  }

  Stream<List<Project>> assignedProjects(List<String> ids) {
    final ordered = _orderedIds(ids);
    if (ordered.isEmpty) return Stream.value(const []);
    final chunks = [
      for (final part in whereInChunks(ordered)) _assignedChunk(part),
    ];
    if (chunks.length == 1) return chunks.single;
    return _combineLatest(chunks)
        .map((parts) => [for (final part in parts) ...part]);
  }

  Stream<List<Project>> _assignedChunk(List<String> ids) => _tenant
      .collection('projects')
      .where(FieldPath.documentId, whereIn: ids)
      .snapshots(includeMetadataChanges: true)
      .map((s) {
        loadTrace('projects-listen', 'fromCache=${s.metadata.isFromCache}');
        final byId = {for (final d in s.docs) d.id: Project.fromDoc(d)};
        return (
          projects: [for (final id in ids) ?byId[id]],
          fromCache: s.metadata.isFromCache,
        );
      })
      .where(
        (snap) => publishFirestoreSnapshot(
          fromCache: snap.fromCache,
          hasDocuments: snap.projects.isNotEmpty,
        ),
      )
      .map((snap) => snap.projects);

  CollectionReference<Map<String, dynamic>> _categoriesCol(String projectId) =>
      _tenant.collection('projects').doc(projectId).collection('categories');

  Stream<List<TaskCategory>> categories(String projectId) =>
      _categoriesCol(projectId).snapshots().map(
        (s) => s.docs.map((d) => TaskCategory.fromDoc(projectId, d)).toList(),
      );

  /// One collection-group query per 30 project ids (Firestore whereIn limit).
  Future<Map<String, List<TaskCategory>>> categoriesByProject(
    Iterable<String> projectIds,
  ) async {
    final unique = {
      for (final id in projectIds)
        if (id.isNotEmpty) id,
    };
    if (unique.isEmpty) return {};
    final out = {for (final id in unique) id: <TaskCategory>[]};
    final snaps = await Future.wait([
      for (final ids in whereInChunks([...unique]))
        _db
            .collectionGroup('categories')
            .where('tenantId', isEqualTo: tenantId)
            .where('projectId', whereIn: ids)
            .get(),
    ]);
    for (final snap in snaps) {
      if (!publishFirestoreSnapshot(
        fromCache: snap.metadata.isFromCache,
        hasDocuments: snap.docs.isNotEmpty,
      )) {
        throw StateError('categories snapshot was not authoritative');
      }
      for (final doc in snap.docs) {
        final projectId = doc.reference.parent.parent?.id;
        if (projectId == null || !unique.contains(projectId)) continue;
        out[projectId]?.add(TaskCategory.fromDoc(projectId, doc));
      }
    }
    // Categories are stamped with tenantId/projectId on write; no per-project
    // legacy fallback (that was an N+1 on every empty/unstamped project).
    return out;
  }

  /// One collection-group listen: any category in this workspace.
  Stream<bool> hasAnyCategory() => _db
      .collectionGroup('categories')
      .where('tenantId', isEqualTo: tenantId)
      .limit(1)
      .snapshots()
      .map((s) => s.docs.isNotEmpty);

  Stream<List<TimeEntry>> entriesForDay(String uid, String workDate) => _tenant
      .collection('entries')
      .where('uid', isEqualTo: uid)
      .where('workDate', isEqualTo: workDate)
      .snapshots()
      .map((s) {
        final list = [for (final d in s.docs) ?TimeEntry.tryFromDoc(d)];
        list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        return list;
      });

  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) => entriesInRangeLive(
    uid: uid,
    start: start,
    end: end,
  ).map((snap) => snap.entries);

  /// Cache rows paint immediately. An empty cache snapshot is dropped so a
  /// cold visit stays loading until the server, instead of looking like a
  /// blank day. [fromServer] is false while the snapshot is still the cache.
  Stream<({List<TimeEntry> entries, bool fromServer})> entriesInRangeLive({
    required String uid,
    required String start,
    required String end,
  }) => _tenant
      .collection('entries')
      .where('uid', isEqualTo: uid)
      .where('workDate', isGreaterThanOrEqualTo: start)
      .where('workDate', isLessThanOrEqualTo: end)
      // An empty cache snapshot is dropped below. Without metadata changes the
      // server's matching empty answer never arrives, and the week spins on.
      .snapshots(includeMetadataChanges: true)
      .map((s) {
        loadTraceOnce('entries-listen', 'fromCache=${s.metadata.isFromCache}');
        final entries = [for (final d in s.docs) ?TimeEntry.tryFromDoc(d)];
        return (entries: entries, fromServer: !s.metadata.isFromCache);
      })
      .where(
        (snap) => publishFirestoreSnapshot(
          fromCache: !snap.fromServer,
          hasDocuments: snap.entries.isNotEmpty,
        ),
      );

  Query<Map<String, dynamic>> _entriesRangeQuery({
    required String uid,
    required String start,
    required String end,
  }) => _tenant
      .collection('entries')
      .where('uid', isEqualTo: uid)
      .where('workDate', isGreaterThanOrEqualTo: start)
      .where('workDate', isLessThanOrEqualTo: end);

  /// Non-empty cache snapshot only. A cold miss or timeout returns null.
  Future<({List<TimeEntry> entries, bool fromServer})?>
  readEntriesInRangeFromCache({
    required String uid,
    required String start,
    required String end,
  }) async {
    try {
      final snap = await _entriesRangeQuery(uid: uid, start: start, end: end)
          .get(const GetOptions(source: Source.cache))
          .timeout(_projectCacheTimeout);
      final entries = [for (final d in snap.docs) ?TimeEntry.tryFromDoc(d)];
      if (publishFirestoreSnapshot(
        fromCache: snap.metadata.isFromCache,
        hasDocuments: entries.isNotEmpty,
      )) {
        return (entries: entries, fromServer: !snap.metadata.isFromCache);
      }
    } catch (_) {}
    return null;
  }

  /// One server get. Throws on timeout or a non-authoritative snapshot so
  /// the caller can retry with backoff. An empty server result is a value.
  Future<({List<TimeEntry> entries, bool fromServer})?>
  readEntriesInRangeFromServer({
    required String uid,
    required String start,
    required String end,
  }) async {
    final snap = await _entriesRangeQuery(uid: uid, start: start, end: end)
        .get(const GetOptions(source: Source.server))
        .timeout(_projectReadTimeout);
    final entries = [for (final d in snap.docs) ?TimeEntry.tryFromDoc(d)];
    if (!snap.metadata.isFromCache || entries.isNotEmpty) {
      return (entries: entries, fromServer: !snap.metadata.isFromCache);
    }
    throw StateError('entries snapshot was not authoritative');
  }

  /// Cache-first one-shot used by prefetch. Cache and server run together;
  /// a non-empty cache may return before the server finishes.
  Future<({List<TimeEntry> entries, bool fromServer})?> readEntriesInRangeOnce({
    required String uid,
    required String start,
    required String end,
  }) async {
    final server = () async {
      var delay = const Duration(milliseconds: 800);
      const maxDelay = Duration(seconds: 8);
      for (var attempt = 0; attempt < 5; attempt++) {
        try {
          return await readEntriesInRangeFromServer(
            uid: uid,
            start: start,
            end: end,
          );
        } catch (_) {
          if (attempt == 4) return null;
          await Future<void>.delayed(delay);
          final next = delay * 2;
          delay = next > maxDelay ? maxDelay : next;
        }
      }
      return null;
    }();
    final cached = await readEntriesInRangeFromCache(
      uid: uid,
      start: start,
      end: end,
    );
    if (cached != null) return cached;
    return server;
  }

  Stream<List<TimeEntry>> tenantEntriesInRange({
    required String start,
    required String end,
  }) => _tenant
      .collection('entries')
      .where('workDate', isGreaterThanOrEqualTo: start)
      .where('workDate', isLessThanOrEqualTo: end)
      .snapshots()
      .map((s) => [for (final d in s.docs) ?TimeEntry.tryFromDoc(d)]);

  Stream<Personalization> personalization(String uid) => _tenant
      .collection('personalization')
      .doc(uid)
      .snapshots()
      .where(
        (d) => publishFirestoreSnapshot(
          fromCache: d.metadata.isFromCache,
          hasDocuments: d.exists,
        ),
      )
      .map((d) => Personalization.fromMap(d.data()));

  Stream<DateTime?> unlockUntil(String uid, String workDate) => _tenant
      .collection('dayUnlocks')
      .doc('${uid}_$workDate')
      .snapshots()
      .map((d) {
        final data = d.data();
        if (data == null ||
            data['uid'] != uid ||
            data['workDate'] != workDate) {
          return null;
        }
        final ts = data['unlockedUntil'];
        if (ts is Timestamp) return ts.toDate().toUtc();
        return null;
      });

  Stream<Map<String, DateTime>> unlocksForUser(
    String uid, {
    String? start,
    String? end,
  }) {
    var query = _tenant.collection('dayUnlocks').where('uid', isEqualTo: uid);
    if (start != null) {
      query = query.where('workDate', isGreaterThanOrEqualTo: start);
    }
    if (end != null) {
      query = query.where('workDate', isLessThanOrEqualTo: end);
    }
    return query.snapshots().map((s) {
      final out = <String, DateTime>{};
      for (final doc in s.docs) {
        final data = doc.data();
        final date = data['workDate'];
        final ts = data['unlockedUntil'];
        if (data['uid'] == uid && date is String && ts is Timestamp) {
          out[date] = ts.toDate().toUtc();
        }
      }
      return out;
    });
  }

  Stream<List<UnlockAuditEntry>> unlockAudit() => _tenant
      .collection('unlockAudit')
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map((s) => [for (final d in s.docs) ?UnlockAuditEntry.tryFromDoc(d)]);

  Future<void> setMemberTimezone(String uid, String timezone) async {
    await _tenant.collection('members').doc(uid).update({
      'timezone': timezone,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> addProject(String name, {required String createdBy}) async {
    await _tenant.collection('projects').add({
      'name': name.trim(),
      'active': true,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': createdBy,
    });
  }

  /// Admin-only rates, keyed by uid. Workers are refused by the rules.
  Stream<Map<String, MemberRates>> memberRates() => _tenant
      .collection('memberRates')
      .snapshots()
      .map(
        (s) => {for (final d in s.docs) d.id: MemberRates.fromMap(d.data())},
      );

  Future<void> setProjectBillable(String id, bool billable) async {
    await _tenant.collection('projects').doc(id).update({'billable': billable});
  }

  Future<void> setProjectActive(String id, bool active) async {
    await _tenant.collection('projects').doc(id).update({'active': active});
  }

  Future<void> addCategory(String projectId, String name) async {
    await _tenant
        .collection('projects')
        .doc(projectId)
        .collection('categories')
        .add({
          'name': name.trim(),
          'active': true,
          'createdAt': FieldValue.serverTimestamp(),
          'tenantId': tenantId,
          'projectId': projectId,
        });
  }

  Future<void> setCategoryActive(
    String projectId,
    String categoryId,
    bool active,
  ) async {
    await _tenant
        .collection('projects')
        .doc(projectId)
        .collection('categories')
        .doc(categoryId)
        .update({'active': active});
  }

  Future<void> setCategoryEmoji(
    String projectId,
    String categoryId,
    String? emoji,
  ) async {
    final trimmed = emoji?.trim();
    await _tenant
        .collection('projects')
        .doc(projectId)
        .collection('categories')
        .doc(categoryId)
        .update({
          'emoji': (trimmed == null || trimmed.isEmpty)
              ? FieldValue.delete()
              : trimmed,
        });
  }

  Future<String> createEntry({
    required String uid,
    required String workDate,
    required String projectId,
    required String categoryId,
    required String projectName,
    required String categoryName,
    required String description,
    required int durationMinutes,
  }) async {
    assert(uid.isNotEmpty);
    final id = await _api.saveEntry(
      tenantId: tenantId,
      workDate: workDate,
      projectId: projectId,
      categoryId: categoryId,
      projectName: projectName,
      categoryName: categoryName,
      description: description.trim(),
      durationMinutes: durationMinutes,
    );
    _refreshPersonalization();
    return id;
  }

  Future<void> updateEntry(TimeEntry entry) async {
    await _api.saveEntry(
      tenantId: tenantId,
      entryId: entry.id,
      workDate: entry.workDate,
      projectId: entry.projectId,
      categoryId: entry.categoryId,
      projectName: entry.projectName,
      categoryName: entry.categoryName,
      description: entry.description.trim(),
      durationMinutes: entry.durationMinutes,
    );
    _refreshPersonalization();
  }

  Future<void> deleteEntry(String id) async {
    await _api.deleteEntry(tenantId: tenantId, entryId: id);
    _refreshPersonalization();
  }

  /// Restores a soft-deleted [entry] with its original [TimeEntry.id].
  Future<void> restoreEntry(TimeEntry entry) => updateEntry(entry);

  /// Set once a burst has asked for a scan, until that scan is actually running.
  bool _refreshArmed = false;

  /// Set for the whole personalization call, so a row saved during it does
  /// not start a second scan of its own.
  bool _refreshInFlight = false;

  /// A row landed after the in-flight scan's read. One follow-up covers it.
  bool _refreshDirty = false;

  void _refreshPersonalization() {
    if (_refreshArmed || _refreshInFlight) {
      _refreshDirty = true;
      return;
    }
    _refreshArmed = true;
    scheduleMicrotask(() async {
      _refreshArmed = false;
      _refreshInFlight = true;
      // Rows queued before this scan are in the read. Only a row that
      // lands after the read starts needs another pass.
      _refreshDirty = false;
      try {
        await _api.refreshPersonalization(tenantId: tenantId);
      } catch (_) {
        // Ranking is derived. The entry write already finished.
      } finally {
        _refreshInFlight = false;
        if (_refreshDirty) _refreshPersonalization();
      }
    });
  }

  Stream<WorkspaceBranding> branding() =>
      _tenant.snapshots().map((snap) => WorkspaceBranding.fromMap(snap.data()));

  Future<WorkspaceBranding> brandingOnce() async {
    final snap = await _tenant.get();
    return WorkspaceBranding.fromMap(snap.data());
  }

  /// Tenant admin / platform admin: theme preset and optional icon fields.
  Future<void> updateBranding({
    required String themePresetId,
    String? iconUrl,
    String? iconPath,
    bool clearIcon = false,
  }) async {
    if (!WorkspaceThemes.isKnownId(themePresetId)) {
      throw ArgumentError.value(themePresetId, 'themePresetId');
    }
    final data = <String, Object?>{
      'themePresetId': themePresetId,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (clearIcon) {
      data['iconUrl'] = FieldValue.delete();
      data['iconPath'] = FieldValue.delete();
    } else {
      if (iconUrl != null) data['iconUrl'] = iconUrl;
      if (iconPath != null) data['iconPath'] = iconPath;
    }
    await _tenant.update(data);
  }

  /// Tenant admin: set the workspace currency, an ISO 4217 code, once.
  /// Only for older workspaces that have none; rules refuse it when one is
  /// already set, so there is no changing it. A label only.
  Future<void> setCurrencyOnce(String code) async {
    if (!isCurrencyCode(code)) throw ArgumentError.value(code, 'currency');
    await _tenant.update({
      'currency': code,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Resize [bytes] and upload to Storage (deferred: see [uploadWorkspaceIconDeferred]).
  Future<({String url, String path})> uploadWorkspaceIcon(
    Uint8List bytes,
  ) async {
    return uploadWorkspaceIconDeferred(tenantId, bytes);
  }

  Future<void> rememberLastTenant(String uid) async {
    await _db.collection('users').doc(uid).update({
      'lastTenantId': tenantId,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}

Stream<List<T>> _combineLatest<T>(List<Stream<T>> streams) {
  if (streams.length == 1) {
    return streams.first.map((value) => [value]);
  }
  return Stream.multi((listener) {
    final latest = List<T?>.filled(streams.length, null);
    final ready = List<bool>.filled(streams.length, false);
    final subs = <StreamSubscription<T>>[];
    void emit() {
      if (!ready.every((has) => has)) return;
      listener.add([for (final value in latest) value as T]);
    }

    for (var i = 0; i < streams.length; i++) {
      subs.add(
        streams[i].listen((value) {
          latest[i] = value;
          ready[i] = true;
          emit();
        }, onError: listener.addError),
      );
    }
    listener
      ..onPause = () {
        for (final sub in subs) {
          sub.pause();
        }
      }
      ..onResume = () {
        for (final sub in subs) {
          sub.resume();
        }
      }
      ..onCancel = () => Future.wait(subs.map((sub) => sub.cancel()));
  });
}
