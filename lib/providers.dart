import 'dart:async';

import 'package:bearabletimesheet/data/api.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/reports.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/domain/workspace_select.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/firebase_boot.dart';
import 'package:bearabletimesheet/platform/load_trace.dart';
import 'package:bearabletimesheet/platform/theme_cache.dart';
import 'package:bearabletimesheet/platform/tz.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Riverpod 3 retries failing providers by default (up to 10 times).
/// Disabled so a failed callable (e.g. `start_session`) is not hammered.
Duration? neverRetry(int _, Object error) => null;

final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instance,
);

final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

final functionsApiProvider = Provider<FunctionsApi>(
  (ref) => FunctionsApi.instance,
);

final authUserProvider = StreamProvider<User?>((ref) async* {
  // Firebase starts after the first screen (main.dart). Until then the
  // router treats auth as loading: /login shows the sign-in screen and
  // /app the loading scene.
  if (!firebaseIsReady) await firebaseReady;
  if (!ref.mounted) return;
  final auth = ref.watch(firebaseAuthProvider);
  if (useFirebaseEmulators) {
    // Web release: authStateChanges can stay silent after the index.html
    // Auth rewrite; poll currentUser so sign-in still reaches the gate.
    yield null;
    User? last;
    var traced = false;
    while (ref.mounted) {
      final user = auth.currentUser;
      if (!traced) {
        traced = true;
        loadTrace('auth-state', user == null ? 'signed-out' : 'signed-in');
      }
      if (user?.uid != last?.uid) {
        last = user;
        yield user;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  } else {
    var traced = false;
    yield* auth.authStateChanges().map((user) {
      if (!traced) {
        traced = true;
        loadTrace('auth-state', user == null ? 'signed-out' : 'signed-in');
      }
      return user;
    });
  }
});

final sessionProvider = StreamProvider<UserProfile?>((ref) async* {
  final user = await ref.watch(authUserProvider.future);
  if (!ref.mounted) return;
  if (user == null) {
    loadTraceOnce('session-ready', 'signed-out');
    yield null;
    return;
  }
  // start_session runs in parallel with a cache read of the user doc so
  // member and project listeners can start once tenant and uid are known.
  // Firestore rules still require an authenticated, verified owner.
  final bootFuture = ref
      .read(functionsApiProvider)
      .startSession(workspaceSlug: ref.read(workspaceQuerySlugProvider));
  try {
    final cached = await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(user.uid)
        .get(const GetOptions(source: Source.cache))
        .timeout(const Duration(seconds: 2));
    if (!ref.mounted) return;
    final data = cached.data();
    if (data != null) {
      final early = userProfileFromMaps(
        user: user,
        data: data,
        platformAdmin: false,
      );
      if (early.memberships.isNotEmpty) {
        loadTraceOnce('session-ready', 'cached');
        yield early;
      }
    }
  } catch (_) {}
  if (!ref.mounted) return;
  final boot = await bootFuture;
  if (!ref.mounted) return;
  // Force-refresh so Storage rules see adminTenants / platformAdmin claims
  // minted by start_session (cross-service Firestore lookups 403 under App Check).
  await user.getIdToken(true);
  if (!ref.mounted) return;
  final platformAdmin = boot['platformAdmin'] == true;
  final inviteMismatch = boot['inviteMismatch'] == true;
  loadTraceOnce('session-ready', 'signed-in');
  yield userProfileFromMaps(
    user: user,
    data: boot,
    platformAdmin: platformAdmin,
    inviteMismatch: inviteMismatch,
  );
  yield* ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(user.uid)
      .snapshots()
      .map((snap) {
        final data = snap.data();
        if (data == null) {
          return userProfileFromMaps(
            user: user,
            data: boot,
            platformAdmin: platformAdmin,
            inviteMismatch: inviteMismatch,
          );
        }
        return userProfileFromMaps(
          user: user,
          data: data,
          platformAdmin: platformAdmin,
          inviteMismatch: inviteMismatch,
        );
      })
      // A Listen/offline error must not evict the boot profile and send
      // the gate to Copy.error. Keep the last yield.
      .handleError((_, _) {});
});

UserProfile userProfileFromMaps({
  required User user,
  required Map<String, dynamic> data,
  required bool platformAdmin,
  bool inviteMismatch = false,
}) {
  final memberships = [
    if (data['memberships'] case final List<Object?> rows)
      for (final row in rows)
        if (row is Map<Object?, Object?>)
          Membership.fromMap(stringKeyedMap(row)),
  ];
  return UserProfile(
    uid: readString(data['uid'], user.uid),
    email: readString(data['email'], user.email ?? ''),
    displayName: readString(data['displayName'], user.displayName ?? ''),
    lastTenantId: readStringOrNull(data['lastTenantId']),
    memberships: [
      for (final m in memberships)
        if (m.isActive) m,
    ],
    platformAdmin: platformAdmin,
    inviteMismatch: inviteMismatch,
  );
}

/// Invite deep-link slug from the page URL (`?workspace=`). Overridable in tests.
final workspaceQuerySlugProvider = Provider<String?>((ref) {
  return currentWorkspaceSlug(Uri.base);
});

final selectedTenantIdProvider = NotifierProvider<SelectedTenant, String?>(
  SelectedTenant.new,
);

class SelectedTenant extends Notifier<String?> {
  @override
  String? build() {
    ref.listen<AsyncValue<UserProfile?>>(sessionProvider, (prev, next) {
      next.whenData(_restore);
    });
    ref.listen<String?>(workspaceQuerySlugProvider, (prev, next) {
      if (prev == next) return;
      _restore(ref.read(sessionProvider).value);
    });
    final profile = ref.read(sessionProvider).value;
    if (profile == null) return null;
    return resolveSelectedTenantId(
      memberships: profile.memberships,
      querySlug: ref.read(workspaceQuerySlugProvider),
      lastTenantId: profile.lastTenantId,
    );
  }

  void _restore(UserProfile? profile) {
    if (profile == null) {
      state = null;
      return;
    }
    state = resolveSelectedTenantId(
      memberships: profile.memberships,
      querySlug: ref.read(workspaceQuerySlugProvider),
      current: state,
      lastTenantId: profile.lastTenantId,
    );
  }

  Future<void> select(String tenantId) async {
    state = tenantId;
    final uid = ref.read(sessionProvider).value?.uid;
    if (uid == null) return;
    final db = ref.read(firestoreProvider);
    final api = ref.read(functionsApiProvider);
    await TenantRepo(tenantId, db: db, api: api).rememberLastTenant(uid);
    await api.syncStorageClaims(tenantId: tenantId);
    await ref.read(firebaseAuthProvider).currentUser?.getIdToken(true);
  }
}

final tenantRepoProvider = Provider<TenantRepo?>((ref) {
  final id = ref.watch(selectedTenantIdProvider);
  if (id == null) return null;
  return TenantRepo(
    id,
    db: ref.watch(firestoreProvider),
    api: ref.watch(functionsApiProvider),
  );
});

final workspaceBrandingProvider = StreamProvider<WorkspaceBranding>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  if (repo == null) {
    // No document yet. A Classic value here is kept across the reload and
    // paints before the saved preset arrives.
    return const Stream<WorkspaceBranding>.empty();
  }
  return repo.branding();
});

/// Tenant whose branding this page last settled. The browser cache holds one
/// theme and one mark, so after a switch it belongs to the old workspace.
String? _brandedTenant;

/// The browser cache, unless this page has since moved to another workspace.
bool _cacheIsOurs(String? tenantId) =>
    _brandedTenant == null || _brandedTenant == tenantId;

/// Branding each workspace settled on this page. Switching back paints it at
/// once rather than Classic and the bear until the read lands.
final _seenPalette = <String, PaperPalette>{};
final _seenIcon = <String, String?>{};

final workspacePaletteProvider = Provider<PaperPalette>((ref) {
  final tenantId = ref.watch(tenantRepoProvider)?.tenantId;
  final tenantReady = tenantId != null;
  final branding = ref.watch(workspaceBrandingProvider);
  // isLoading stays true while the previous event is still the value.
  final settled = !branding.isLoading && branding.hasValue;
  final seen = _seenPalette[tenantId];
  if (!settled && seen != null) return seen;
  final palette = paletteBeforeBranding(
    tenantReady: tenantReady,
    loaded: branding.value?.palette,
    cachedPresetId: _cacheIsOurs(tenantId) ? readCachedThemePresetId() : null,
    brandingSettled: settled,
  );
  if (tenantReady && settled) {
    _brandedTenant = tenantId;
    final chosen = branding.value?.palette;
    if (chosen != null) rememberWorkspaceTheme(chosen);
    _seenPalette[tenantId] = palette;
  }
  return palette;
});

final workspaceHeaderMarkProvider = Provider<HeaderMark>((ref) {
  final tenantId = ref.watch(tenantRepoProvider)?.tenantId;
  final tenantReady = tenantId != null;
  final branding = ref.watch(workspaceBrandingProvider);
  final settled = !branding.isLoading && branding.hasValue;
  final loaded = branding.value?.iconUrl;
  if (tenantReady && settled) {
    _brandedTenant = tenantId;
    rememberWorkspaceIcon(loaded);
    _seenIcon[tenantId] = loaded;
  } else if (_seenIcon.containsKey(tenantId)) {
    return headerMark(
      brandingSettled: true,
      loaded: _seenIcon[tenantId],
      cached: null,
    );
  }
  return headerMark(
    brandingSettled: tenantReady && settled,
    loaded: loaded,
    cached: _cacheIsOurs(tenantId) ? readCachedWorkspaceIconUrl() : null,
  );
});

final memberProvider = StreamProvider<TenantMember?>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  final uid = ref.watch(authUserProvider).value?.uid;
  if (repo == null || uid == null) return Stream.value(null);
  return repo.member(uid).map((member) {
    loadTraceOnce('member-ready', member.role);
    return member;
  });
});

/// Profile: one row per active membership, with that seat's timezone.
class ProfileWorkspaceSeat {
  const ProfileWorkspaceSeat({
    required this.tenantId,
    required this.name,
    required this.role,
    this.timezone,
  });

  final String tenantId;
  final String name;
  final String role;
  final String? timezone;
}

final profileWorkspaceSeatsProvider =
    FutureProvider.autoDispose<List<ProfileWorkspaceSeat>>((ref) async {
      final profile = ref.watch(sessionProvider).value;
      if (profile == null || profile.memberships.isEmpty) {
        return const [];
      }
      final db = ref.watch(firestoreProvider);
      return Future.wait([
        for (final membership in profile.memberships)
          _profileSeat(db, profile.uid, membership),
      ]);
    });

Future<ProfileWorkspaceSeat> _profileSeat(
  FirebaseFirestore db,
  String uid,
  Membership membership,
) async {
  try {
    final snap = await db
        .collection('tenants')
        .doc(membership.tenantId)
        .collection('members')
        .doc(uid)
        .get();
    if (!snap.exists) {
      return ProfileWorkspaceSeat(
        tenantId: membership.tenantId,
        name: membership.name,
        role: membership.role,
      );
    }
    return ProfileWorkspaceSeat(
      tenantId: membership.tenantId,
      name: membership.name,
      role: membership.role,
      timezone: TenantMember.fromDoc(snap).timezone,
    );
  } catch (_) {
    // Session already has the seat name and role. A failed member get
    // is not a reason to paint Copy.error on the profile.
    return ProfileWorkspaceSeat(
      tenantId: membership.tenantId,
      name: membership.name,
      role: membership.role,
    );
  }
}

final selectedDayProvider = NotifierProvider<SelectedDay, DateTime>(
  SelectedDay.new,
);

class SelectedDay extends Notifier<DateTime> {
  @override
  DateTime build() {
    ref.listen<AsyncValue<TenantMember?>>(memberProvider, (prev, next) {
      final prevTz = prev?.value?.timezone;
      final nextTz = next.value?.timezone;
      if (nextTz == null || nextTz == prevTz) return;
      if (!_sameYmd(state, calendarToday(prevTz ?? browserTimeZone()))) return;
      final nextDay = calendarToday(nextTz);
      if (_sameYmd(state, nextDay)) return;
      state = nextDay;
    });
    return calendarToday(
      ref.read(memberProvider).value?.timezone ?? browserTimeZone(),
    );
  }

  void select(DateTime day) {
    state = DateTime(day.year, day.month, day.day);
  }
}

bool _sameYmd(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// One listen covering the open week plus 28 days before that Monday.
/// Day taps inside the week keep this query; [dayEntriesProvider],
/// [weekEntriesProvider] and [historyProvider] slice it.
///
/// The last settled snapshot per range is kept on the container so going
/// back to a week already viewed paints totals at once. A new Listen does
/// not replay, and a dropped WebChannel can leave `.snapshots()` silent.
final _recentRangeMemoryProvider =
    Provider<Map<String, ({List<TimeEntry> entries, bool fromServer})>>(
      (ref) => {},
    );

Stream<({List<TimeEntry> entries, bool fromServer})> _recentEntriesWithMemory({
  required Stream<({List<TimeEntry> entries, bool fromServer})> raw,
  required ({List<TimeEntry> entries, bool fromServer})? remembered,
  required void Function(({List<TimeEntry> entries, bool fromServer}) snap)
  remember,
  required Future<({List<TimeEntry> entries, bool fromServer})?> Function()
  readCache,
  required Future<({List<TimeEntry> entries, bool fromServer})?> Function()
  readServer,
  void Function()? onSettled,
}) {
  late final StreamController<({List<TimeEntry> entries, bool fromServer})>
  controller;
  StreamSubscription<({List<TimeEntry> entries, bool fromServer})>? sub;
  var listenEmitted = false;

  void yieldSnap(({List<TimeEntry> entries, bool fromServer}) snap) {
    remember(snap);
    if (!controller.isClosed) controller.add(snap);
    onSettled?.call();
  }

  Future<void> runCache() async {
    try {
      final once = await readCache();
      if (listenEmitted || once == null) return;
      yieldSnap(once);
    } catch (_) {}
  }

  Future<void> runServer() async {
    var delay = const Duration(milliseconds: 800);
    const maxDelay = Duration(seconds: 8);
    while (!controller.isClosed) {
      try {
        final once = await readServer();
        if (once != null) {
          yieldSnap(once);
          return;
        }
        // No result (a test double, or a miss that is not a timeout).
        return;
      } catch (_) {
        if (listenEmitted) return;
      }
      await Future<void>.delayed(delay);
      if (delay < maxDelay) {
        final next = delay * 2;
        delay = next > maxDelay ? maxDelay : next;
      }
    }
  }

  controller = StreamController(
    onListen: () {
      if (remembered != null) yieldSnap(remembered);
      sub = raw.listen(
        (snap) {
          listenEmitted = true;
          yieldSnap(snap);
        },
        onError: (Object error, StackTrace stack) {
          if (!controller.isClosed) controller.addError(error, stack);
        },
      );
      unawaited(runCache());
      unawaited(runServer());
    },
    onCancel: () async {
      await sub?.cancel();
      if (!controller.isClosed) await controller.close();
    },
  );
  return controller.stream;
}

void _prefetchNeighborWeekEntries({
  required TenantRepo repo,
  required String uid,
  required String weekStartYmd,
  required Map<String, ({List<TimeEntry> entries, bool fromServer})> memory,
}) {
  final monday = DateTime.parse(weekStartYmd);
  for (final delta in const [-7, 7]) {
    final days = weekDates(addDays(monday, delta));
    final start = formatYmd(addDays(days.first, -28));
    final end = formatYmd(days.last);
    final key = '${repo.tenantId}|$uid|$start|$end';
    if (memory.containsKey(key)) continue;
    unawaited(() async {
      final snap = await repo.readEntriesInRangeOnce(
        uid: uid,
        start: start,
        end: end,
      );
      if (snap != null) memory[key] = snap;
    }());
  }
}

final recentEntriesProvider =
    StreamProvider.autoDispose<({List<TimeEntry> entries, bool fromServer})>((
      ref,
    ) {
      final repo = ref.watch(tenantRepoProvider);
      final uid = ref.watch(authUserProvider).value?.uid;
      final range = ref.watch(
        selectedDayProvider.select((day) {
          final days = weekDates(day);
          return (
            formatYmd(addDays(days.first, -28)),
            formatYmd(days.last),
            formatYmd(days.first),
          );
        }),
      );
      if (repo == null || uid == null) {
        return Stream.value((entries: const <TimeEntry>[], fromServer: true));
      }
      final key = '${repo.tenantId}|$uid|${range.$1}|${range.$2}';
      final memory = ref.read(_recentRangeMemoryProvider);
      var prefetched = false;
      return _recentEntriesWithMemory(
        raw: repo.entriesInRangeLive(uid: uid, start: range.$1, end: range.$2),
        remembered: memory[key],
        remember: (snap) => memory[key] = snap,
        readCache: () => repo.readEntriesInRangeFromCache(
          uid: uid,
          start: range.$1,
          end: range.$2,
        ),
        readServer: () => repo.readEntriesInRangeFromServer(
          uid: uid,
          start: range.$1,
          end: range.$2,
        ),
        onSettled: () {
          if (prefetched) return;
          prefetched = true;
          _prefetchNeighborWeekEntries(
            repo: repo,
            uid: uid,
            weekStartYmd: range.$3,
            memory: memory,
          );
        },
      );
    });

/// Slices [recentEntriesProvider] in the same frame as the day.
/// A new stream per day went back to loading and blanked a week that was
/// already in memory. A week change still loads: [recentEntriesProvider]
/// itself is loading, and a stale previous week is not published.
final dayEntriesProvider = Provider.autoDispose<AsyncValue<List<TimeEntry>>>((
  ref,
) {
  final uid = ref.watch(authUserProvider).value?.uid;
  final day = ref.watch(selectedDayProvider);
  if (ref.watch(tenantRepoProvider) == null || uid == null) {
    return const AsyncData(<TimeEntry>[]);
  }
  return _sliceSettled(
    _entriesOf(ref.watch(recentEntriesProvider)),
    (all) => _entriesOnDay(all, formatYmd(day)),
  );
});

final weekEntriesProvider = Provider.autoDispose<AsyncValue<List<TimeEntry>>>((
  ref,
) {
  final uid = ref.watch(authUserProvider).value?.uid;
  // Monday and Sunday compare by value, so a day tap keeps this slice.
  final week = ref.watch(
    selectedDayProvider.select((day) {
      final days = weekDates(day);
      return (formatYmd(days.first), formatYmd(days.last));
    }),
  );
  if (ref.watch(tenantRepoProvider) == null || uid == null) {
    return const AsyncData(<TimeEntry>[]);
  }
  final sliced = _sliceSettled(
    _entriesOf(ref.watch(recentEntriesProvider)),
    (all) => [
      for (final e in all)
        if (e.workDate.compareTo(week.$1) >= 0 &&
            e.workDate.compareTo(week.$2) <= 0)
          e,
    ],
  );
  if (sliced.hasValue && !sliced.isLoading) {
    loadTrace(
      'week-entries-ready',
      'start=${week.$1} count=${sliced.requireValue.length}',
    );
    loadTrace(
      'totals-visible',
      'start=${week.$1} count=${sliced.requireValue.length}',
    );
  }
  return sliced;
});

final historyProvider = Provider.autoDispose<AsyncValue<List<TimeEntry>>>((
  ref,
) {
  final uid = ref.watch(authUserProvider).value?.uid;
  final day = ref.watch(selectedDayProvider);
  if (ref.watch(tenantRepoProvider) == null || uid == null) {
    return const AsyncData(<TimeEntry>[]);
  }
  final start = formatYmd(addDays(day, -28));
  final end = formatYmd(day);
  return _sliceSettled(
    _entriesOf(ref.watch(recentEntriesProvider)),
    (all) => [
      for (final e in all)
        if (e.workDate.compareTo(start) >= 0 && e.workDate.compareTo(end) <= 0)
          e,
    ],
  );
});

/// Drops the cache flag. A reload (isLoading, even with a previous value)
/// stays a bare loading state so the previous week is not painted as this one.
AsyncValue<List<TimeEntry>> _entriesOf(
  AsyncValue<({List<TimeEntry> entries, bool fromServer})> recent,
) {
  if (!recent.hasValue) {
    if (recent.hasError) {
      return AsyncError(recent.error!, recent.stackTrace ?? StackTrace.empty);
    }
    return const AsyncLoading();
  }
  if (recent.isLoading) return const AsyncLoading();
  final data = AsyncData(recent.requireValue.entries);
  if (!recent.hasError) return data;
  final failed = AsyncError<List<TimeEntry>>(
    recent.error!,
    recent.stackTrace ?? StackTrace.empty,
  );
  // ignore: invalid_use_of_internal_member
  return failed.copyWithPrevious(data);
}

AsyncValue<List<TimeEntry>> _sliceSettled(
  AsyncValue<List<TimeEntry>> recent,
  List<TimeEntry> Function(List<TimeEntry> all) slice,
) {
  // A reload keeps the previous week on the value. Publishing it would
  // paint that week as the one just opened.
  if (recent.isLoading || !recent.hasValue) {
    if (recent.hasError && !recent.hasValue) {
      return AsyncError(recent.error!, recent.stackTrace ?? StackTrace.empty);
    }
    return const AsyncLoading();
  }
  final sliced = slice(recent.requireValue);
  if (recent.hasError) {
    // The public error constructor drops a value that is still good.
    final failed = AsyncError<List<TimeEntry>>(
      recent.error!,
      recent.stackTrace ?? StackTrace.empty,
    );
    // ignore: invalid_use_of_internal_member
    return failed.copyWithPrevious(AsyncData(sliced));
  }
  return AsyncData(sliced);
}

List<TimeEntry> _entriesOnDay(List<TimeEntry> all, String ymd) {
  final list = [
    for (final e in all)
      if (e.workDate == ymd) e,
  ];
  list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return list;
}

final personalizationProvider = StreamProvider.autoDispose<Personalization>((
  ref,
) {
  final repo = ref.watch(tenantRepoProvider);
  final uid = ref.watch(authUserProvider).value?.uid;
  if (repo == null || uid == null) {
    return Stream.value(Personalization.empty());
  }
  return repo.personalization(uid);
});

final categoriesProvider = StreamProvider.autoDispose
    .family<List<TaskCategory>, String>((ref, projectId) {
      final repo = ref.watch(tenantRepoProvider);
      if (repo == null) return Stream.value(const <TaskCategory>[]);
      return repo.categories(projectId);
    });

/// One collection-group listen for the owner checklist.
final hasCategoryProvider = StreamProvider.autoDispose<bool>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  if (repo == null) return Stream.value(false);
  return repo.hasAnyCategory();
});

/// Batched categories for assigned projects (whereIn via [TenantRepo.categoriesByProject]).
///
/// A worker's project ids are already on the member, so this read runs
/// alongside the project list. An admin still waits for every project.
final assignedCategoriesByProjectProvider =
    FutureProvider.autoDispose<Map<String, List<TaskCategory>>>((ref) async {
      final repo = ref.watch(tenantRepoProvider);
      if (repo == null) return {};
      final member = ref.watch(memberProvider).value;
      final role = member?.role ?? _sessionRole(ref);
      // An empty map is "no categories". Do not return one while the
      // member snapshot or the project list is still missing.
      if (role == 'admin') {
        final projects = await ref.watch(assignedProjectsProvider.future);
        if (!ref.mounted) return {};
        if (projects.isEmpty) return {};
        return repo.categoriesByProject([for (final p in projects) p.id]);
      }
      final resolved = member ?? await ref.watch(memberProvider.future);
      if (!ref.mounted) return {};
      if (resolved == null || resolved.assignedProjectIds.isEmpty) {
        return {};
      }
      return repo.categoriesByProject(resolved.assignedProjectIds);
    });

/// Batched categories for every workspace project (admin Projects pane).
final adminCategoriesByProjectProvider =
    FutureProvider.autoDispose<Map<String, List<TaskCategory>>>((ref) async {
      final repo = ref.watch(tenantRepoProvider);
      final projects = await ref.watch(allProjectsProvider.future);
      if (!ref.mounted) return {};
      if (repo == null || projects.isEmpty) return {};
      return repo.categoriesByProject([for (final p in projects) p.id]);
    });

/// Role for the open workspace from [sessionProvider], when the member
/// doc has not arrived yet.
String? _sessionRole(Ref ref) {
  final tenantId = ref.watch(selectedTenantIdProvider);
  final profile = ref.watch(sessionProvider).value;
  if (tenantId == null || profile == null) return null;
  for (final seat in profile.memberships) {
    if (seat.tenantId == tenantId) return seat.role;
  }
  return null;
}

/// Last non-empty project list per tenant|uid|query. Survives tab dispose
/// so Platform → Timesheet can paint immediately while Listen restarts.
final _assignedProjectsMemoryProvider = Provider<Map<String, List<Project>>>(
  (ref) => {},
);

final assignedProjectsProvider = StreamProvider.autoDispose<List<Project>>((
  ref,
) async* {
  final repo = ref.watch(tenantRepoProvider);
  final memberAsync = ref.watch(memberProvider);
  if (repo == null) {
    yield const <Project>[];
    return;
  }
  // A member still loading (first paint or a switch) is no answer yet. Stay
  // pending so the composer does not claim there are no projects.
  // Stream.empty() completed with no event and could leave this provider
  // loading until a later rebuild (such as tapping a day chip).
  // An admin seat is already on the session, so we can load every project
  // without waiting for the member snapshot.
  final member = memberAsync.value;
  final uid = ref.watch(authUserProvider).value?.uid;
  final role = member?.role ?? (uid == null ? null : _sessionRole(ref));
  if (member == null && role != 'admin') {
    if (memberAsync.isLoading || memberAsync.hasError) {
      final cancelled = Completer<void>();
      ref.onDispose(() {
        if (!cancelled.isCompleted) cancelled.complete();
      });
      await cancelled.future;
    } else {
      yield const <Project>[];
    }
    return;
  }
  // A non-empty Listen snapshot (including fromCache) paints immediately.
  // The one-shot get still runs as a fallback when Listen is silent.
  // An empty cache snapshot or a failed read is not "no projects".
  final queryKey = role == 'admin'
      ? 'all'
      : [
          for (final id in member!.assignedProjectIds)
            if (id.isNotEmpty) id,
        ].join(',');
  final key = '${repo.tenantId}|${uid ?? ''}|$queryKey';
  final memory = ref.read(_assignedProjectsMemoryProvider);
  final remembered = memory[key];
  if (remembered != null && remembered.isNotEmpty) {
    loadTrace('projects-remount', 'count=${remembered.length}');
    yield remembered;
  }
  final listen = role == 'admin'
      ? repo.allProjects()
      : repo.assignedProjects(member!.assignedProjectIds);
  final once = role == 'admin'
      ? repo.loadAllProjects
      : () => repo.loadAssignedProjects(member!.assignedProjectIds);
  await for (final visible in mergeProjectListenAndGet(
    listen: listen,
    once: once,
  )) {
    if (!ref.mounted) return;
    if (visible.isNotEmpty) {
      memory[key] = visible;
    }
    loadTraceOnce('projects-visible', 'count=${visible.length}');
    loadTraceSummary();
    if (visible.isNotEmpty || remembered == null) {
      yield visible;
    }
  }
});

/// First non-empty or server-authoritative project list from Listen or get.
/// Empty-cache Listen emissions must already have been filtered by the repo.
Stream<List<Project>> mergeProjectListenAndGet({
  required Stream<List<Project>> listen,
  required Future<List<Project>> Function() once,
}) {
  late final StreamController<List<Project>> controller;
  StreamSubscription<List<Project>>? sub;
  var published = false;

  List<Project> activeOf(List<Project> projects) => [
    for (final p in projects)
      if (p.active) p,
  ];

  void publish(List<Project> projects) {
    published = true;
    if (!controller.isClosed) controller.add(activeOf(projects));
  }

  controller = StreamController(
    onListen: () {
      sub = listen.listen(publish, onError: (_, _) {});
      unawaited(() async {
        var delay = const Duration(milliseconds: 800);
        const maxDelay = Duration(seconds: 8);
        while (!controller.isClosed) {
          try {
            publish(await once());
            return;
          } catch (_) {
            if (published) return;
            await Future<void>.delayed(delay);
            if (delay < maxDelay) {
              final next = delay * 2;
              delay = next > maxDelay ? maxDelay : next;
            }
          }
        }
      }());
    },
    onCancel: () async {
      await sub?.cancel();
      if (!controller.isClosed) await controller.close();
    },
  );
  return controller.stream;
}

final membersProvider = StreamProvider.autoDispose<List<TenantMember>>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  if (repo == null) return Stream.value(const []);
  return repo.members();
});

final invitesProvider = StreamProvider.autoDispose<List<TenantInvite>>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  if (repo == null) return Stream.value(const []);
  return repo.invites();
});

/// Rate history per uid. Admin screens only. A refused or failed read
/// surfaces as an error, so the person card can say so and hold Save.
final memberRatesProvider =
    StreamProvider.autoDispose<Map<String, MemberRates>>((ref) {
      final repo = ref.watch(tenantRepoProvider);
      if (repo == null) return Stream.value(const {});
      return repo.memberRates();
    });

/// Rates plus billable projects, for reports.
final rateBookProvider = Provider.autoDispose<RateBook>((ref) {
  final rates = ref.watch(memberRatesProvider).value ?? const {};
  final projects = ref.watch(allProjectsProvider).value ?? const [];
  return RateBook(
    rates: rates,
    billable: {
      for (final p in projects)
        if (p.billable) p.id,
    },
  );
});

final allProjectsProvider = StreamProvider.autoDispose<List<Project>>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  if (repo == null) return Stream.value(const []);
  return repo.allProjects();
});

final unlockAuditProvider = StreamProvider.autoDispose<List<UnlockAuditEntry>>((
  ref,
) {
  final repo = ref.watch(tenantRepoProvider);
  if (repo == null) return Stream.value(const []);
  return repo.unlockAudit();
});

final tenantEntriesRangeProvider = StreamProvider.autoDispose
    .family<List<TimeEntry>, ({String start, String end})>((ref, range) {
      final repo = ref.watch(tenantRepoProvider);
      if (repo == null) return Stream.value(const []);
      return repo.tenantEntriesInRange(start: range.start, end: range.end);
    });

final supportMembersProvider = StreamProvider.autoDispose
    .family<List<TenantMember>, String>((ref, tenantId) {
      return TenantRepo(
        tenantId,
        db: ref.watch(firestoreProvider),
        api: ref.watch(functionsApiProvider),
      ).members();
    });

final supportEntriesProvider = StreamProvider.autoDispose
    .family<List<TimeEntry>, ({String tenantId, String start, String end})>((
      ref,
      key,
    ) {
      return TenantRepo(
        key.tenantId,
        db: ref.watch(firestoreProvider),
        api: ref.watch(functionsApiProvider),
      ).tenantEntriesInRange(start: key.start, end: key.end);
    });

final unlockUntilProvider = StreamProvider.autoDispose<DateTime?>((ref) {
  final repo = ref.watch(tenantRepoProvider);
  final uid = ref.watch(authUserProvider).value?.uid;
  final day = ref.watch(selectedDayProvider);
  if (repo == null || uid == null) return Stream.value(null);
  return repo.unlockUntil(uid, formatYmd(day));
});

final weekUnlocksProvider = StreamProvider.autoDispose<Map<String, DateTime>>((
  ref,
) {
  final repo = ref.watch(tenantRepoProvider);
  final uid = ref.watch(authUserProvider).value?.uid;
  final range = ref.watch(
    selectedDayProvider.select((day) {
      final days = weekDates(day);
      return (formatYmd(days.first), formatYmd(days.last));
    }),
  );
  if (repo == null || uid == null) {
    return Stream.value(<String, DateTime>{});
  }
  return repo.unlocksForUser(uid, start: range.$1, end: range.$2);
});

/// One-time invited-admin note for [tenantId]; asking marks it seen. Errors hide it.
final adminNoteProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  tenantId,
) async {
  try {
    return await ref
        .read(functionsApiProvider)
        .takeAdminNote(tenantId: tenantId);
  } catch (_) {
    return false;
  }
});

/// Owner checklist visibility for [tenantId] (server-decided). Errors hide it.
final ownerSetupProvider = FutureProvider.autoDispose.family<bool, String>((
  ref,
  tenantId,
) async {
  try {
    return await ref.read(functionsApiProvider).ownerSetup(tenantId: tenantId);
  } catch (_) {
    return false;
  }
});

/// Admin control a checklist item asked to open and focus.
enum AdminJumpTarget { project, category, invite }

final adminJumpProvider = NotifierProvider<AdminJump, AdminJumpTarget?>(
  AdminJump.new,
);

class AdminJump extends Notifier<AdminJumpTarget?> {
  @override
  AdminJumpTarget? build() => null;

  void go(AdminJumpTarget target) => state = target;

  void clear() => state = null;
}
