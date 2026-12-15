import 'package:bearabletimesheet/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('membership and profile lookups', () {
    final admin = Membership.fromMap({
      'tenantId': 't1',
      'name': 'Paper Bakery',
      'role': 'admin',
      'status': 'active',
    });
    final worker = Membership.fromMap({
      'tenantId': 't2',
      'name': 'Second Oven',
    });
    expect(admin.isAdmin, isTrue);
    expect(admin.isActive, isTrue);
    expect(worker.isAdmin, isFalse);
    expect(worker.role, 'worker');
    final profile = UserProfile(
      uid: 'u',
      email: 'a@b.c',
      displayName: 'A',
      lastTenantId: 't1',
      memberships: [admin, worker],
      platformAdmin: false,
    );
    expect(profile.membershipFor('t1')?.name, 'Paper Bakery');
    expect(profile.membershipFor('missing'), isNull);
  });

  test('member expected hours and personalization maps', () {
    final member = TenantMember(
      uid: 'u',
      email: 'a@b.c',
      displayName: 'A',
      role: 'worker',
      status: 'active',
      assignedProjectIds: const ['p1'],
      expectedMinutes: const {
        'mon': 480,
        'tue': 480,
        'wed': 480,
        'thu': 480,
        'fri': 480,
        'sat': 0,
        'sun': 0,
      },
      timezone: 'UTC',
    );
    expect(member.expectedForWeekday(DateTime.monday), 480);
    expect(member.expectedForWeekday(DateTime.saturday), 0);

    final empty = Personalization.empty();
    expect(empty.projectCounts, isEmpty);
    final loaded = Personalization.fromMap({
      'projectCounts': {'p1': 3},
      'categoryCounts': {'c1': 2},
      'lastProjectId': 'p1',
      'lastCategoryId': 'c1',
      'lastDurationMinutes': 90,
      'lastDurationByPair': {'p1:c1': 15},
      'lastUsedAt': {'p1': DateTime.utc(2026, 8, 30)},
      'recentByPair': {
        'p1:c1': [
          {'text': 'Standup'},
        ],
      },
      'frequentByPair': {
        'p1:c1': [
          {'text': 'Tickets'},
        ],
      },
      'globalRecent': [
        {'text': 'Standup'},
      ],
    });
    expect(loaded.projectCounts['p1'], 3);
    expect(loaded.lastDurationMinutes, 90);
    expect(loaded.lastDurationByPair['p1:c1'], 15);
    expect(loaded.recentByPair['p1:c1'], ['Standup']);
    expect(loaded.frequentByPair['p1:c1'], ['Tickets']);
    expect(loaded.globalRecent, ['Standup']);
    expect(Personalization.fromMap(null).globalRecent, isEmpty);
    final skipped = Personalization.fromMap({
      'lastUsedAt': {'p1': 'not-a-time', 'p2': DateTime.utc(2026, 9, 1)},
    });
    expect(skipped.lastUsedAt.containsKey('p1'), isFalse);
    expect(skipped.lastUsedAt['p2'], DateTime.utc(2026, 9, 1));
  });

  test('fromMap and fromDoc keep going when Firestore types are wrong', () {
    final member = Membership.fromMap({
      'tenantId': 1,
      'name': true,
      'role': null,
      'status': ['active'],
    });
    expect(member.tenantId, '');
    expect(member.name, '');
    expect(member.role, 'worker');
    expect(member.status, 'active');

    final loaded = Personalization.fromMap({
      'projectCounts': {'p1': '3', 'p2': 2.9},
      'lastProjectId': 12,
      'lastDurationMinutes': 45.0,
      'recentByPair': {
        'p1:c1': [
          {'text': 1},
          {'text': 'Standup'},
          'skip',
        ],
      },
      'globalRecent': [
        {'text': 'Hello'},
        3,
      ],
    });
    expect(loaded.projectCounts['p1'], 0);
    expect(loaded.projectCounts['p2'], 2);
    expect(loaded.lastProjectId, isNull);
    expect(loaded.lastDurationMinutes, 45);
    expect(loaded.recentByPair['p1:c1'], ['Standup']);
    expect(loaded.globalRecent, ['Hello']);
    expect(stringKeyedMap('nope'), isEmpty);
    expect(readString(null, 'fallback'), 'fallback');
    expect(readStringOrNull(4), isNull);
  });

  test('history from an entry', () {
    final entry = TimeEntry(
      id: 'e1',
      tenantId: 't1',
      uid: 'u',
      workDate: '2026-08-30',
      projectId: 'p',
      categoryId: 'c',
      projectName: 'Core',
      categoryName: 'Build',
      description: 'Shipped the bakery ledger',
      durationMinutes: 90,
      editableUntil: DateTime.utc(2026, 8, 31, 19),
      createdAt: DateTime.utc(2026, 8, 30),
      updatedAt: DateTime.utc(2026, 8, 30),
    );
    expect(entry.asHistory.durationMinutes, 90);
    expect(entry.asHistory.workDate, '2026-08-30');
  });

  test('only one active admin counts as last', () {
    TenantMember person({
      required String uid,
      String role = 'admin',
      String status = 'active',
    }) => TenantMember(
      uid: uid,
      email: '$uid@paper.test',
      displayName: uid,
      role: role,
      status: status,
      assignedProjectIds: const [],
      expectedMinutes: const {},
      timezone: 'UTC',
    );
    final ada = person(uid: 'ada');
    final bev = person(uid: 'bev', role: 'worker');
    final cai = person(uid: 'cai', status: 'deactivated');
    expect(ada.isLastActiveAdminAmong([ada, bev, cai]), isTrue);
    expect(bev.isLastActiveAdminAmong([ada, bev, cai]), isFalse);
    expect(cai.isLastActiveAdminAmong([ada, bev, cai]), isFalse);
    final dai = person(uid: 'dai');
    expect(ada.isLastActiveAdminAmong([ada, dai]), isFalse);
  });

  test('PlatformTenant reads list_tenants rows', () {
    final tenant = PlatformTenant.fromMap({
      'id': 't1',
      'name': 'Paper',
      'status': 'active',
      'adminEmails': ['ada@paper.test', 1],
      'activePeople': 4,
    });
    expect(tenant.id, 't1');
    expect(tenant.adminEmails, ['ada@paper.test']);
    expect(tenant.activePeople, 4);
    expect(tenant.summaryLine, 'active  ·  ada@paper.test');
    expect(
      PlatformTenant.fromMap({'id': 't2', 'name': 'Other'}).summaryLine,
      '',
    );
    expect(
      PlatformTenant.fromMap({'id': 't2', 'name': 'Other'}).activePeople,
      0,
    );
  });

  test('UnlockAuditEntry prefers stored email then the member list', () {
    final members = {
      'u1': TenantMember(
        uid: 'u1',
        email: 'ada@paper.test',
        displayName: 'Ada',
        role: 'worker',
        status: 'active',
        assignedProjectIds: const [],
        expectedMinutes: const {},
        timezone: 'UTC',
      ),
    };
    final stored = UnlockAuditEntry(
      id: 'a1',
      workDate: '2026-08-20',
      workerUid: 'u1',
      workerEmail: 'ada@paper.test',
      unlockedBy: 'u2',
      unlockedByEmail: 'bev@paper.test',
    );
    expect(stored.workerLabel(members), 'ada@paper.test');
    expect(stored.actorLabel(members), 'bev@paper.test');
    final fromUid = UnlockAuditEntry(
      id: 'a2',
      workDate: '2026-08-20',
      workerUid: 'u1',
      workerEmail: '',
      unlockedBy: 'gone',
      unlockedByEmail: '',
    );
    expect(fromUid.workerLabel(members), 'ada@paper.test');
    expect(fromUid.actorLabel(members), 'gone');
  });
}
