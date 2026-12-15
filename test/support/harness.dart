import 'dart:async';

import 'package:bearabletimesheet/data/api.dart';
import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/platform/first_signin_gate_store.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:material_ui/material_ui.dart';

export 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
export 'package:bearabletimesheet/data/api.dart';
export 'package:bearabletimesheet/domain/models.dart';
export 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
export 'package:bearabletimesheet/providers.dart' show neverRetry;

/// Keep [provider] active so Riverpod 3 does not pause it before `.future` resolves.
void listenAlive<T>(
  ProviderContainer container,
  ProviderListenable<T> provider,
) {
  container.listen(provider, (_, _) {});
}

/// Calendar day the app uses for UTC members — not the machine's local date.
DateTime harnessToday() {
  final n = DateTime.now().toUtc();
  return DateTime(n.year, n.month, n.day);
}

class FakeUser extends Fake implements User {
  FakeUser({
    this.uid = 'u1',
    this.email = 'ada@paper.test',
    this.displayName = 'Ada',
  });

  @override
  final String uid;
  @override
  final String? email;
  @override
  final String? displayName;

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => 'fake-token';
}

class FakeAuth extends Fake implements FirebaseAuth {
  FakeAuth({this._user, this.signOutThrows});

  User? _user;
  Object? signOutThrows;
  final _controller = StreamController<User?>.broadcast();

  @override
  User? get currentUser => _user;

  @override
  Stream<User?> authStateChanges() async* {
    yield _user;
    yield* _controller.stream;
  }

  void emit(User? user) {
    _user = user;
    _controller.add(user);
  }

  /// Addresses and settings passed to [sendSignInLinkToEmail].
  final sentLinks = <(String, ActionCodeSettings)>[];

  @override
  Future<void> sendSignInLinkToEmail({
    required String email,
    required ActionCodeSettings actionCodeSettings,
  }) async {
    sentLinks.add((email, actionCodeSettings));
  }

  @override
  Future<void> signOut() async {
    if (signOutThrows case final error?) {
      throw error;
    }
    emit(null);
  }

  @override
  Future<UserCredential> signInWithPopup(AuthProvider provider) {
    throw Exception('popup-failed');
  }

  @override
  Future<void> signInWithRedirect(AuthProvider provider) {
    throw Exception('redirect-failed');
  }

  @override
  Future<UserCredential> getRedirectResult() async {
    throw Exception('redirect-result-failed');
  }

  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) {
    throw Exception('credential-failed');
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

class RecordingApi {
  RecordingApi({
    this.throwsOn = const {},
    this.startSession = const {
      'uid': 'u1',
      'email': 'ada@paper.test',
      'displayName': 'Ada',
      'lastTenantId': 't1',
      'platformAdmin': true,
      'memberships': [
        {
          'tenantId': 't1',
          'name': 'Paper',
          'role': 'admin',
          'status': 'active',
        },
      ],
    },
  });

  final Map<String, Object> throwsOn;
  final Map<String, dynamic> startSession;
  final calls = <String, List<Map<String, dynamic>?>>{};

  late final FunctionsApi api = FunctionsApi(
    invoke: (name, data) async {
      calls.putIfAbsent(name, () => []).add(data);
      final thrown = throwsOn[name];
      if (thrown != null) {
        throw thrown is Exception ? thrown : ApiException('$thrown');
      }
      switch (name) {
        case 'start_session':
          return Map<String, dynamic>.from(startSession);
        case 'create_workspace':
        case 'create_tenant':
          return {'tenantId': 't-new'};
        case 'export_entries_csv':
          return {'csv': 'worker,date\nada,2026-08-30'};
        case 'save_entry':
          return {'entryId': data?['entryId'] ?? 'saved-1'};
        case 'delete_entry':
          return {'ok': true};
        case 'list_tenants':
          return {
            'tenants': [
              {
                'id': 't1',
                'name': 'Paper',
                'status': 'active',
                'adminEmails': ['ada@paper.test'],
                'activePeople': 4,
              },
              {
                'id': 't2',
                'name': 'Other',
                'status': 'suspended',
                'adminEmails': ['erin@paper.test'],
                'activePeople': 1,
              },
            ],
          };
        case 'list_affiliate_favourites':
          return {
            'tools': [
              {
                'id': 'deel',
                'name': 'Deel',
                'count': 42,
                'recommendedByMe': false,
                'affiliate': true,
                'affiliateUrl': 'https://www.deel.com/',
                'blurb': 'Pay contractors and teams across borders.',
                'linkStatus': 'live',
              },
              {
                'id': 'rippling',
                'name': 'Rippling',
                'count': 35,
                'recommendedByMe': false,
                'affiliate': true,
                'affiliateUrl': 'https://www.rippling.com/',
                'blurb': 'Payroll, HR and IT in one place.',
                'linkStatus': 'live',
              },
              {
                'id': 'gusto',
                'name': 'Gusto',
                'count': 18,
                'recommendedByMe': false,
                'affiliate': false,
                'affiliateUrl': '',
                'blurb': '',
                'linkStatus': 'unknown',
              },
              {
                'id': 'remote',
                'name': 'Remote',
                'count': 14,
                'recommendedByMe': false,
                'affiliate': false,
                'affiliateUrl': '',
                'blurb': '',
                'linkStatus': 'unknown',
              },
              {
                'id': 'hibob',
                'name': 'HiBob',
                'count': 11,
                'recommendedByMe': false,
                'affiliate': false,
                'affiliateUrl': '',
                'blurb': '',
                'linkStatus': 'unknown',
              },
            ],
            'stripLimit': 5,
          };
        case 'recommend_favourite':
          return {'recommended': true};
        case 'suggest_favourite':
          return {'ok': true, 'id': 'sug1'};
        case 'record_affiliate_click':
          return {'ok': true};
        case 'affiliate_click_counts':
          return {
            'start': data?['start'],
            'end': data?['end'],
            'counts': {'deel': 7},
          };
        case 'list_affiliate_admin':
          return {
            'tools': [
              {
                'id': 'deel',
                'name': 'Deel',
                'count': 42,
                'affiliateUrl': 'https://www.deel.com/',
                'blurb': 'Pay contractors and teams across borders.',
                'linkStatus': 'live',
                'archived': false,
                'slug': 'deel',
              },
            ],
            'queue': <Object>[],
          };
        case 'save_affiliate_tool':
        case 'moderate_affiliate_suggestion':
          return {'ok': true};
        case 'test_affiliate_links':
          return {'checked': 1, 'results': <Object>[]};
        default:
          return {};
      }
    },
  );
}

FunctionsApi firestoreBackedFunctions(FakeFirebaseFirestore db) {
  return FunctionsApi(
    invoke: (name, data) async {
      if (name == 'delete_entry') {
        final payload = data ?? {};
        final tenantId = payload['tenantId'] as String;
        final entryId = payload['entryId'] as String;
        await db
            .collection('tenants')
            .doc(tenantId)
            .collection('entries')
            .doc(entryId)
            .update({
              'deletedAt': Timestamp.now(),
              'updatedAt': Timestamp.now(),
            });
        return {'ok': true};
      }
      if (name != 'save_entry') return {};
      final payload = data ?? {};
      final tenantId = payload['tenantId'] as String;
      final col = db.collection('tenants').doc(tenantId).collection('entries');
      final existingId = payload['entryId'] as String?;
      final ref = (existingId != null && existingId.isNotEmpty)
          ? col.doc(existingId)
          : col.doc();
      final prev = await ref.get();
      final until =
          prev.data()?['editableUntil'] ??
          Timestamp.fromDate(
            editableUntilUtc(
              workDate: parseYmd(payload['workDate'] as String),
              ianaTimeZone: 'UTC',
            ),
          );
      await ref.set({
        'tenantId': tenantId,
        'uid': 'u1',
        'workDate': payload['workDate'],
        'projectId': payload['projectId'],
        'categoryId': payload['categoryId'],
        'projectName': payload['projectName'],
        'categoryName': payload['categoryName'],
        'description': (payload['description'] as String).trim(),
        'durationMinutes': payload['durationMinutes'],
        'editableUntil': until,
        'createdAt': prev.data()?['createdAt'] ?? Timestamp.now(),
        'updatedAt': Timestamp.now(),
      });
      return {'entryId': ref.id};
    },
  );
}

Future<FakeFirebaseFirestore> seedWorkspace({
  String tenantId = 't1',
  String uid = 'u1',
  String role = 'admin',
  List<String> assignedProjectIds = const ['p1'],
  bool includeHistory = true,
  bool includeTodayEntry = false,
}) async {
  final db = FakeFirebaseFirestore();
  final today = harnessToday();
  await db.collection('users').doc(uid).set({
    'uid': uid,
    'email': 'ada@paper.test',
    'displayName': 'Ada',
    'lastTenantId': tenantId,
    'memberships': [
      {'tenantId': tenantId, 'name': 'Paper', 'role': role, 'status': 'active'},
    ],
  });
  await db.collection('tenants').doc(tenantId).set({
    'name': 'Paper',
    'status': 'active',
    'primaryAdminUids': [uid],
  });
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('members')
      .doc(uid)
      .set({
        'email': 'ada@paper.test',
        'displayName': 'Ada',
        'role': role,
        'status': 'active',
        'assignedProjectIds': assignedProjectIds,
        'expectedMinutes': {
          'mon': 480,
          'tue': 480,
          'wed': 480,
          'thu': 480,
          'fri': 480,
          'sat': 0,
          'sun': 0,
        },
        'timezone': 'UTC',
      });
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('members')
      .doc('u2')
      .set({
        'email': 'bev@paper.test',
        'displayName': 'Bev',
        'role': 'worker',
        'status': 'active',
        'assignedProjectIds': ['p1'],
        'expectedMinutes': {
          'mon': 480,
          'tue': 480,
          'wed': 480,
          'thu': 480,
          'fri': 480,
          'sat': 0,
          'sun': 0,
        },
        'timezone': 'UTC',
      });
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('projects')
      .doc('p1')
      .set({'name': 'Core', 'active': true});
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('projects')
      .doc('p-off')
      .set({'name': 'Idle', 'active': false});
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('projects')
      .doc('p1')
      .collection('categories')
      .doc('c1')
      .set({
        'name': 'Build',
        'active': true,
        'tenantId': tenantId,
        'projectId': 'p1',
      });
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('projects')
      .doc('p1')
      .collection('categories')
      .doc('c-off')
      .set({
        'name': 'Archived',
        'active': false,
        'tenantId': tenantId,
        'projectId': 'p1',
      });
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('personalization')
      .doc(uid)
      .set({
        'projectCounts': {'p1': 4},
        'categoryCounts': {'p1:c1': 4},
        'lastProjectId': 'p1',
        'lastCategoryId': 'c1',
        'lastDurationMinutes': 60,
        'lastUsedAt': {'p1': Timestamp.fromDate(DateTime.utc(2026, 8, 30))},
        'recentByPair': {
          'p1:c1': [
            {'text': 'Standup'},
          ],
        },
        'globalRecent': [
          {'text': 'Standup'},
          {'text': 'Tickets'},
        ],
      });

  Future<void> writeEntry({
    required String id,
    required String workDate,
    required String entryUid,
    int minutes = 60,
    DateTime? editableUntil,
  }) {
    return db
        .collection('tenants')
        .doc(tenantId)
        .collection('entries')
        .doc(id)
        .set({
          'tenantId': tenantId,
          'uid': entryUid,
          'workDate': workDate,
          'projectId': 'p1',
          'categoryId': 'c1',
          'projectName': 'Core',
          'categoryName': 'Build',
          'description': 'Standup and tickets',
          'durationMinutes': minutes,
          'editableUntil': Timestamp.fromDate(
            editableUntil ?? DateTime.utc(2099, 1, 1, 12),
          ),
          'createdAt': Timestamp.fromDate(DateTime.utc(2026, 8, 1)),
          'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 8, 1)),
        });
  }

  if (includeHistory) {
    await writeEntry(
      id: 'e-week1',
      workDate: formatYmd(today.subtract(const Duration(days: 7))),
      entryUid: uid,
      minutes: 480,
    );
    await writeEntry(
      id: 'e-week2',
      workDate: formatYmd(today.subtract(const Duration(days: 14))),
      entryUid: uid,
      minutes: 480,
    );
    await writeEntry(
      id: 'e-yesterday',
      workDate: formatYmd(today.subtract(const Duration(days: 1))),
      entryUid: uid,
      minutes: 90,
    );
  }
  if (includeTodayEntry) {
    await writeEntry(
      id: 'e-today',
      workDate: formatYmd(today),
      entryUid: uid,
      minutes: 60,
    );
  }
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('dayUnlocks')
      .doc('${uid}_${formatYmd(today.subtract(const Duration(days: 8)))}')
      .set({
        'uid': uid,
        'workDate': formatYmd(today.subtract(const Duration(days: 8))),
        'unlockedUntil': Timestamp.fromDate(
          DateTime.now().toUtc().add(const Duration(hours: 2)),
        ),
      });
  await db
      .collection('tenants')
      .doc(tenantId)
      .collection('unlockAudit')
      .doc('a1')
      .set({
        'workDate': formatYmd(today.subtract(const Duration(days: 8))),
        'workerUid': uid,
        'unlockedBy': 'u2',
        'createdAt': Timestamp.fromDate(DateTime.utc(2026, 8, 20)),
      });
  return db;
}

UserProfile testProfile({
  bool admin = true,
  bool platformAdmin = true,
  List<Membership>? memberships,
  String? lastTenantId = 't1',
}) {
  return UserProfile(
    uid: 'u1',
    email: 'ada@paper.test',
    displayName: 'Ada',
    lastTenantId: lastTenantId,
    platformAdmin: platformAdmin,
    memberships:
        memberships ??
        [
          Membership(
            tenantId: 't1',
            name: 'Paper',
            role: admin ? 'admin' : 'worker',
            status: 'active',
          ),
        ],
  );
}

TenantMember testMember({
  String uid = 'u1',
  String email = 'ada@paper.test',
  String role = 'admin',
  String status = 'active',
  List<String> assignedProjectIds = const ['p1'],
  Map<String, int>? expectedMinutes,
  String timezone = 'UTC',
}) {
  return TenantMember(
    uid: uid,
    email: email,
    displayName: 'Ada',
    role: role,
    status: status,
    assignedProjectIds: assignedProjectIds,
    expectedMinutes: expectedMinutes ?? kDefaultExpectedMinutes,
    timezone: timezone,
  );
}

TimeEntry testEntry({
  String id = 'e1',
  String uid = 'u1',
  String? workDate,
  int minutes = 60,
  String description = 'Standup and tickets',
  DateTime? editableUntil,
  String projectId = 'p1',
  String projectName = 'Core',
  String categoryId = 'c1',
  String categoryName = 'Build',
}) {
  return TimeEntry(
    id: id,
    tenantId: 't1',
    uid: uid,
    workDate: workDate ?? formatYmd(harnessToday()),
    projectId: projectId,
    categoryId: categoryId,
    projectName: projectName,
    categoryName: categoryName,
    description: description,
    durationMinutes: minutes,
    editableUntil: editableUntil ?? DateTime.utc(2099, 1, 1, 12),
    createdAt: DateTime.utc(2026, 8, 1),
    updatedAt: DateTime.utc(2026, 8, 1),
  );
}

class MemoryRepo extends TenantRepo {
  MemoryRepo({
    String tenantId = 't1',
    FirebaseFirestore? db,
    List<TaskCategory>? categories,
    List<TenantMember>? members,
    List<TenantInvite>? invites,
    List<Project>? projects,
  }) : cats =
           categories ??
           [
             TaskCategory(
               id: 'c1',
               projectId: 'p1',
               name: 'Build',
               active: true,
             ),
           ],
       memberList = members ?? [testMember(), _bev],
       inviteList = invites ?? const [],
       projectList =
           projects ??
           [
             Project(id: 'p1', name: 'Core', active: true),
             Project(id: 'p-off', name: 'Idle', active: false),
           ],
       super(tenantId, db: db);

  static final _bev = TenantMember(
    uid: 'u2',
    email: 'bev@paper.test',
    displayName: 'Bev',
    role: 'worker',
    status: 'active',
    assignedProjectIds: const ['p1'],
    expectedMinutes: const {},
    timezone: 'UTC',
  );

  final List<TaskCategory> cats;
  final List<TenantMember> memberList;
  final List<TenantInvite> inviteList;
  final List<Project> projectList;

  final created = <String>[];
  final createdProjectIds = <String>[];
  final updated = <String>[];
  final deleted = <String>[];
  final tenantRange = <TimeEntry>[];
  Object? createThrows;
  Object? categoriesByProjectThrows;
  Object? deleteThrows;
  int createFailRemaining = 0;
  int? succeedCreates;
  Completer<void>? createBlock;
  Completer<void>? updateBlock;
  int updateFailRemaining = 0;
  Completer<void>? deleteBlock;
  var timezoneWrites = 0;

  @override
  Stream<TenantMember> member(String uid) => Stream.value(
    memberList.where((m) => m.uid == uid).firstOrNull ?? testMember(),
  );

  @override
  Stream<List<TenantMember>> members() => Stream.value(memberList);

  @override
  Stream<List<TenantInvite>> invites() => Stream.value(inviteList);

  @override
  Stream<List<Project>> allProjects() => Stream.value(projectList);

  @override
  Future<List<Project>> loadAllProjects() async => projectList;

  @override
  Future<List<Project>> loadAssignedProjects(List<String> ids) async =>
      projectList.where((p) => ids.contains(p.id)).toList();

  @override
  Stream<List<Project>> assignedProjects(List<String> ids) =>
      Stream.value(projectList.where((p) => ids.contains(p.id)).toList());

  @override
  Stream<List<TaskCategory>> categories(String projectId) => Stream.value([
    for (final c in cats)
      if (c.projectId == projectId) c,
  ]);

  @override
  Stream<bool> hasAnyCategory() => Stream.value(cats.isNotEmpty);

  @override
  Future<Map<String, List<TaskCategory>>> categoriesByProject(
    Iterable<String> projectIds,
  ) async {
    if (categoriesByProjectThrows case final error?) throw error;
    final unique = {
      for (final id in projectIds)
        if (id.isNotEmpty) id,
    };
    return {
      for (final id in unique)
        id: [
          for (final c in cats)
            if (c.projectId == id) c,
        ],
    };
  }

  @override
  Stream<List<TimeEntry>> entriesForDay(String uid, String workDate) =>
      Stream.value(const []);

  @override
  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) => Stream.value(const []);

  @override
  Stream<({List<TimeEntry> entries, bool fromServer})> entriesInRangeLive({
    required String uid,
    required String start,
    required String end,
  }) => entriesInRange(
    uid: uid,
    start: start,
    end: end,
  ).map((entries) => (entries: entries, fromServer: true));

  @override
  Future<({List<TimeEntry> entries, bool fromServer})?> readEntriesInRangeOnce({
    required String uid,
    required String start,
    required String end,
  }) async => null;

  @override
  Future<({List<TimeEntry> entries, bool fromServer})?>
  readEntriesInRangeFromCache({
    required String uid,
    required String start,
    required String end,
  }) => readEntriesInRangeOnce(uid: uid, start: start, end: end);

  @override
  Future<({List<TimeEntry> entries, bool fromServer})?>
  readEntriesInRangeFromServer({
    required String uid,
    required String start,
    required String end,
  }) => readEntriesInRangeOnce(uid: uid, start: start, end: end);

  @override
  Stream<List<TimeEntry>> tenantEntriesInRange({
    required String start,
    required String end,
  }) => Stream.value(List<TimeEntry>.from(tenantRange));

  @override
  Stream<Personalization> personalization(String uid) =>
      Stream.value(Personalization.empty());

  @override
  Stream<DateTime?> unlockUntil(String uid, String workDate) =>
      Stream.value(null);

  @override
  Stream<Map<String, DateTime>> unlocksForUser(
    String uid, {
    String? start,
    String? end,
  }) => Stream.value(const {});

  @override
  Stream<List<UnlockAuditEntry>> unlockAudit() => Stream.value([
    UnlockAuditEntry(
      id: 'a1',
      workDate: '2026-08-20',
      workerUid: 'u1',
      workerEmail: '',
      unlockedBy: 'u2',
      unlockedByEmail: '',
    ),
  ]);

  @override
  Future<void> addProject(String name, {required String createdBy}) async {
    created.add(name);
  }

  @override
  Future<void> addCategory(String projectId, String name) async {
    created.add(name);
  }

  @override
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
    if (createBlock case final block?) await block.future;
    if (createFailRemaining > 0) {
      createFailRemaining--;
      throw Exception('write-failed');
    }
    if (succeedCreates != null && created.length >= succeedCreates!) {
      throw Exception('write-failed');
    }
    if (createThrows case final error?) throw error;
    created.add(description);
    createdProjectIds.add(projectId);
    return 'new-${created.length}';
  }

  @override
  Future<void> updateEntry(TimeEntry entry) async {
    if (updateBlock case final block?) {
      updateBlock = null;
      await block.future;
    }
    if (updateFailRemaining > 0) {
      updateFailRemaining--;
      throw Exception('write-failed');
    }
    updated.add(entry.description);
  }

  final restored = <String>[];

  @override
  Future<void> restoreEntry(TimeEntry entry) async {
    restored.add(entry.id);
    created.add(entry.description);
  }

  @override
  Future<void> setProjectBillable(String id, bool billable) async {
    created.add('billable:$id:$billable');
  }

  @override
  Future<void> setProjectActive(String id, bool active) async {
    created.add('project:$id:$active');
  }

  @override
  Future<void> setCategoryActive(
    String projectId,
    String categoryId,
    bool active,
  ) async {
    created.add('category:$categoryId:$active');
  }

  @override
  Future<void> setCategoryEmoji(
    String projectId,
    String categoryId,
    String? emoji,
  ) async {
    created.add('emoji:$categoryId:${emoji ?? ''}');
  }

  @override
  Future<void> deleteEntry(String id) async {
    if (deleteBlock case final block?) await block.future;
    deleted.add(id);
    if (deleteThrows case final error?) throw error;
  }

  @override
  Future<void> setMemberTimezone(String uid, String timezone) async {
    timezoneWrites++;
    await super.setMemberTimezone(uid, timezone);
  }
}

/// Seeds [selectedTenantIdProvider] for widget tests that mount [AppShell]
/// directly. Production shows the picker when multiple memberships have no
/// selection; the gate never mounts the shell in that state.
final class HarnessSelectedTenant extends SelectedTenant {
  HarnessSelectedTenant(this.seed);
  final String? seed;

  @override
  String? build() {
    final resolved = super.build();
    if (resolved != null) return resolved;
    final profile = ref.read(sessionProvider).value;
    final id = seed;
    if (profile == null || id == null || id.isEmpty) return null;
    if (profile.memberships.any((m) => m.tenantId == id)) return id;
    return profile.memberships.firstOrNull?.tenantId;
  }
}

/// Last override for a given provider wins. Riverpod 3 refuses duplicates.
List<Override> uniqueOverrides(Iterable<Override> overrides) {
  final byOrigin = <Object, Override>{};
  for (final override in overrides) {
    byOrigin[override.origin] = override;
  }
  return byOrigin.values.toList();
}

List<Override> appOverrides({
  required FakeFirebaseFirestore db,
  required FakeAuth auth,
  UserProfile? profile,
  TenantRepo? repo,
  TenantMember? member,
  Stream<TenantMember?>? memberStream,
  List<TimeEntry> dayEntries = const [],
  List<TimeEntry> history = const [],
  List<Project>? projects,
  Personalization? personal,
  bool seedTenant = true,
  List<Override> extra = const [],
}) {
  final resolved = profile ?? testProfile();
  final resolvedMember =
      member ??
      testMember(role: resolved.memberships.firstOrNull?.role ?? 'worker');
  final resolvedRepo = repo ?? MemoryRepo(db: db);
  final seedId =
      resolved.lastTenantId ??
      (resolved.memberships.isEmpty
          ? null
          : resolved.memberships.first.tenantId);
  return uniqueOverrides([
    firestoreProvider.overrideWithValue(db),
    firebaseAuthProvider.overrideWithValue(auth),
    authUserProvider.overrideWith(
      (ref) => Stream<User?>.value(auth.currentUser),
    ),
    sessionProvider.overrideWith((ref) => Stream<UserProfile?>.value(resolved)),
    if (seedTenant)
      selectedTenantIdProvider.overrideWith(
        () => HarnessSelectedTenant(seedId),
      ),
    tenantRepoProvider.overrideWith((ref) => resolvedRepo),
    memberProvider.overrideWith((ref) {
      if (memberStream != null) return memberStream;
      if (member != null) {
        return Stream<TenantMember?>.value(member);
      }
      final tenantId = ref.watch(selectedTenantIdProvider);
      final role =
          resolved.memberships
              .where((m) => m.tenantId == tenantId)
              .firstOrNull
              ?.role ??
          resolvedMember.role;
      return Stream<TenantMember?>.value(testMember(role: role));
    }),
    dayEntriesProvider.overrideWith((ref) => AsyncData(dayEntries)),
    weekEntriesProvider.overrideWith((ref) => AsyncData(dayEntries)),
    historyProvider.overrideWith((ref) => AsyncData(history)),
    assignedProjectsProvider.overrideWith(
      (ref) => Stream<List<Project>>.value(
        projects ?? [Project(id: 'p1', name: 'Core', active: true)],
      ),
    ),
    personalizationProvider.overrideWith(
      (ref) => Stream.value(
        personal ??
            Personalization(
              projectCounts: const {'p1': 4},
              categoryCounts: const {'p1:c1': 4},
              lastProjectId: 'p1',
              lastCategoryId: 'c1',
              lastDurationMinutes: 60,
              lastUsedAt: const {},
              recentByPair: const {
                'p1:c1': ['Standup'],
              },
              globalRecent: const ['Standup', 'Tickets'],
            ),
      ),
    ),
    unlockUntilProvider.overrideWith((ref) => Stream.value(null)),
    weekUnlocksProvider.overrideWith((ref) => Stream.value({})),
    ...extra,
  ]);
}

void installRecordingApi([RecordingApi? recording]) {
  FunctionsApi.instance = (recording ?? RecordingApi()).api;
  addTearDown(() {
    FunctionsApi.instance = FunctionsApi(invoke: (name, data) async => {});
  });
}

void ensureWideSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
}

/// iPhone 6 logical viewport — smallest phone we layout for.
const kPhoneSurface = Size(375, 667);

void ensurePhoneSurface(WidgetTester tester) {
  tester.view.physicalSize = kPhoneSurface;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
}

Widget wrapApp({
  required FakeFirebaseFirestore db,
  required FakeAuth auth,
  required Widget child,
  UserProfile? profile,
  TenantRepo? repo,
  TenantMember? member,
  List<TimeEntry> dayEntries = const [],
  List<TimeEntry> history = const [],
  List<Project>? projects,
  Personalization? personal,
  List<Override> extra = const [],
}) {
  return ProviderScope(
    retry: neverRetry,
    overrides: appOverrides(
      db: db,
      auth: auth,
      profile: profile,
      repo: repo,
      member: member,
      dayEntries: dayEntries,
      history: history,
      projects: projects,
      personal: personal,
      extra: extra,
    ),
    child: MaterialApp(
      theme: paperTheme(),
      builder: (context, child) => Material(
        type: MaterialType.transparency,
        child: child ?? const SizedBox.shrink(),
      ),
      home: Consumer(
        builder: (context, ref, _) {
          ref.watch(authUserProvider);
          return child;
        },
      ),
    ),
  );
}

/// Marks the mandatory first-sign-in step as done for [uid], so widget tests
/// land on the app rather than the "Before we begin." dialog.
void markFirstSignInDone([String uid = 'u1']) {
  firstSignInGateStore = MemoryFirstSignInGateStore()..writeDone(uid);
}

/// Fresh store with nothing recorded, so the first-sign-in step shows.
void resetFirstSignInGate() {
  firstSignInGateStore = MemoryFirstSignInGateStore();
}
