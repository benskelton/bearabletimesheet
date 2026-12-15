import 'dart:async';

import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  tzdata.initializeTimeZones();

  test(
    'fromDoc factories hydrate members, projects, categories, entries',
    () async {
      final db = await seedWorkspace();
      final memberSnap = await db
          .collection('tenants')
          .doc('t1')
          .collection('members')
          .doc('u1')
          .get();
      final member = TenantMember.fromDoc(memberSnap);
      expect(member.email, 'ada@paper.test');
      expect(member.expectedForWeekday(DateTime.monday), 480);
      expect(member.expectedForWeekday(DateTime.sunday), 0);

      final emptyMember = TenantMember.fromDoc(
        await db
            .collection('tenants')
            .doc('t1')
            .collection('members')
            .doc('missing')
            .get(),
      );
      expect(emptyMember.email, '');
      expect(emptyMember.timezone, 'UTC');

      final project = Project.fromDoc(
        await db
            .collection('tenants')
            .doc('t1')
            .collection('projects')
            .doc('p1')
            .get(),
      );
      expect(project.name, 'Core');
      expect(project.active, isTrue);
      expect(
        Project.fromDoc(
          await db
              .collection('tenants')
              .doc('t1')
              .collection('projects')
              .doc('gone')
              .get(),
        ).name,
        '',
      );

      final cat = TaskCategory.fromDoc(
        'p1',
        await db
            .collection('tenants')
            .doc('t1')
            .collection('projects')
            .doc('p1')
            .collection('categories')
            .doc('c1')
            .get(),
      );
      expect(cat.name, 'Build');
      expect(
        TaskCategory.fromDoc(
          'p1',
          await db
              .collection('tenants')
              .doc('t1')
              .collection('projects')
              .doc('p1')
              .collection('categories')
              .doc('gone')
              .get(),
        ).active,
        isFalse,
      );

      final entry = TimeEntry.fromDoc(
        await db
            .collection('tenants')
            .doc('t1')
            .collection('entries')
            .doc('e-yesterday')
            .get(),
      );
      expect(entry.projectName, 'Core');
      expect(entry.asHistory.description, 'Standup and tickets');
      final gone = await db
          .collection('tenants')
          .doc('t1')
          .collection('entries')
          .doc('gone')
          .get();
      expect(TimeEntry.tryFromDoc(gone), isNull);
      expect(() => TimeEntry.fromDoc(gone), throwsA(isA<FormatException>()));

      await db
          .collection('tenants')
          .doc('t1')
          .collection('entries')
          .doc('soft-gone')
          .set({
            'tenantId': 't1',
            'uid': 'u1',
            'workDate': '2026-08-30',
            'projectId': 'p1',
            'categoryId': 'c1',
            'projectName': 'Core',
            'categoryName': 'Build',
            'description': 'QA_p7_amended',
            'durationMinutes': 480,
            'editableUntil': Timestamp.fromDate(DateTime.utc(2026, 9, 1)),
            'createdAt': Timestamp.fromDate(DateTime.utc(2026, 8, 30)),
            'updatedAt': Timestamp.fromDate(DateTime.utc(2026, 8, 30)),
            'deletedAt': Timestamp.fromDate(DateTime.utc(2026, 8, 31)),
          });
      final soft = await db
          .collection('tenants')
          .doc('t1')
          .collection('entries')
          .doc('soft-gone')
          .get();
      expect(TimeEntry.tryFromDoc(soft), isNull);
    },
  );

  test('TenantRepo streams and writes against fake Firestore', () async {
    final db = await seedWorkspace();
    FunctionsApi.instance = firestoreBackedFunctions(db);
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final repo = TenantRepo('t1', db: db);

    expect((await repo.member('u1').first).uid, 'u1');
    expect(
      (await repo.members().first).map((m) => m.uid),
      containsAll(['u1', 'u2']),
    );
    await db
        .collection('tenants')
        .doc('t1')
        .collection('invites')
        .doc('inv1')
        .set({
          'email': 'new@paper.test',
          'role': 'worker',
          'status': 'pending',
          'assignedProjectIds': ['p1'],
          'expectedMinutes': <String, int>{},
        });
    await db
        .collection('tenants')
        .doc('t1')
        .collection('invites')
        .doc('inv2')
        .set({
          'email': 'old@paper.test',
          'role': 'worker',
          'status': 'accepted',
          'assignedProjectIds': <String>[],
          'expectedMinutes': <String, int>{},
        });
    expect((await repo.invites().first).map((i) => i.email), [
      'new@paper.test',
    ]);
    expect((await repo.allProjects().first).map((p) => p.id), contains('p1'));
    expect(
      (await repo.assignedProjects(['p1', 'missing']).first).single.id,
      'p1',
    );
    expect(await repo.categoriesByProject(const []), isEmpty);
    expect(
      (await repo.categoriesByProject(['p1', 'p1']))['p1']?.map((c) => c.id),
      contains('c1'),
    );
    expect(await repo.hasAnyCategory().first, isTrue);
    await db
        .collection('tenants')
        .doc('t1')
        .collection('projects')
        .doc('p2')
        .collection('categories')
        .doc('c2')
        .set({
          'name': 'Meet',
          'active': true,
          'tenantId': 't1',
          'projectId': 'p2',
        });
    final byProject = await repo.categoriesByProject(['p1', 'p2']);
    expect(byProject['p1']!.map((c) => c.id), contains('c1'));
    expect(byProject['p2']!.single.id, 'c2');
    await db
        .collection('tenants')
        .doc('t1')
        .collection('projects')
        .doc('p-old')
        .collection('categories')
        .doc('c-old')
        .set({'name': 'Legacy', 'active': true});
    // Unstamped docs miss the collection-group query; no per-project fallback.
    expect((await repo.categoriesByProject(['p-old']))['p-old'], isEmpty);
    await db
        .collection('tenants')
        .doc('t1')
        .collection('projects')
        .doc('p-old')
        .collection('categories')
        .doc('c-old')
        .set({
          'name': 'Legacy',
          'active': true,
          'tenantId': 't1',
          'projectId': 'p-old',
        });
    expect(
      (await repo.categoriesByProject(['p-old']))['p-old']!.single.id,
      'c-old',
    );
    final renamed = <String>[];
    final sub = repo.assignedProjects(['p1']).listen((rows) {
      if (rows.isNotEmpty) renamed.add(rows.single.name);
    });
    addTearDown(sub.cancel);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(renamed, contains('Core'));
    await db
        .collection('tenants')
        .doc('t1')
        .collection('projects')
        .doc('p1')
        .update({'name': 'Renamed'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(renamed, contains('Renamed'));
    expect(
      (await repo.categories('p1').first).map((c) => c.id),
      contains('c1'),
    );

    final today = formatYmd(harnessToday());
    expect(await repo.entriesForDay('u1', today).first, isEmpty);
    final ranged = await repo
        .entriesInRange(
          uid: 'u1',
          start: formatYmd(harnessToday().subtract(const Duration(days: 20))),
          end: today,
        )
        .first;
    expect(ranged, isNotEmpty);
    expect(
      (await repo
              .tenantEntriesInRange(
                start: formatYmd(
                  harnessToday().subtract(const Duration(days: 20)),
                ),
                end: today,
              )
              .first)
          .length,
      ranged.length,
    );

    final personal = await repo.personalization('u1').first;
    expect(personal.lastProjectId, 'p1');
    expect((await repo.personalization('missing').first).globalRecent, isEmpty);

    final until = await repo
        .unlockUntil(
          'u1',
          formatYmd(harnessToday().subtract(const Duration(days: 8))),
        )
        .first;
    expect(until, isNotNull);
    expect(await repo.unlockUntil('u1', today).first, isNull);

    expect(await repo.unlocksForUser('u1').first, isNotEmpty);
    final audit = await repo.unlockAudit().first;
    expect(audit.single.workerUid, 'u1');
    expect(audit.single.workerEmail, isEmpty);
    await db
        .collection('tenants')
        .doc('t1')
        .collection('unlockAudit')
        .doc('bad')
        .set({'workerUid': 'u1'});
    final skipped = await db
        .collection('tenants')
        .doc('t1')
        .collection('unlockAudit')
        .doc('bad')
        .get();
    expect(UnlockAuditEntry.tryFromDoc(skipped), isNull);
    expect(
      () => UnlockAuditEntry.fromDoc(skipped),
      throwsA(isA<FormatException>()),
    );
    expect(
      (await repo.unlockAudit().first).map((r) => r.id),
      isNot(contains('bad')),
    );

    await repo.setMemberTimezone('u1', 'America/Los_Angeles');
    expect((await repo.member('u1').first).timezone, 'America/Los_Angeles');

    await repo.addProject('Ledger', createdBy: 'u1');
    final added = (await repo.allProjects().first).where(
      (p) => p.name == 'Ledger',
    );
    expect(added, isNotEmpty);
    expect(
      (await db
              .collection('tenants')
              .doc('t1')
              .collection('projects')
              .doc(added.first.id)
              .get())
          .data()?['createdBy'],
      'u1',
    );
    await repo.setProjectActive(added.first.id, false);

    await repo.addCategory('p1', 'Meet');
    final cats = await repo.categories('p1').first;
    final meet = cats.where((c) => c.name == 'Meet').single;
    await repo.setCategoryActive('p1', meet.id, false);

    final id = await repo.createEntry(
      uid: 'u1',
      workDate: today,
      projectId: 'p1',
      categoryId: 'c1',
      projectName: 'Core',
      categoryName: 'Build',
      description: '  Wrote tests  ',
      durationMinutes: 90,
    );
    final created = (await repo.entriesForDay('u1', today).first).single;
    expect(created.description, 'Wrote tests');
    await repo.updateEntry(
      TimeEntry(
        id: id,
        tenantId: 't1',
        uid: 'u1',
        workDate: today,
        projectId: 'p1',
        categoryId: 'c1',
        projectName: 'Core',
        categoryName: 'Build',
        description: '  Edited  ',
        durationMinutes: 105,
        editableUntil: created.editableUntil,
        createdAt: created.createdAt,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    expect(
      (await repo.entriesForDay('u1', today).first).single.description,
      'Edited',
    );
    await repo.deleteEntry(id);
    expect(await repo.entriesForDay('u1', today).first, isEmpty);

    await db.collection('users').doc('u1').set({'lastTenantId': 'old'});
    await repo.rememberLastTenant('u1');
    expect(
      (await db.collection('users').doc('u1').get()).data()?['lastTenantId'],
      't1',
    );

    await db
        .collection('tenants')
        .doc('t1')
        .collection('dayUnlocks')
        .doc('bad')
        .set({'uid': 'u1', 'workDate': 1, 'unlockedUntil': 'nope'});
    expect(await repo.unlocksForUser('u1').first, isNotEmpty);
  });

  test('unlocksForUser can bound by workDate', () async {
    final db = await seedWorkspace();
    final repo = TenantRepo('t1', db: db);
    final all = await repo.unlocksForUser('u1').first;
    expect(all, hasLength(1));
    final day = all.keys.single;
    expect(
      await repo.unlocksForUser('u1', start: day, end: day).first,
      hasLength(1),
    );
    expect(
      await repo
          .unlocksForUser('u1', start: '2099-01-01', end: '2099-12-31')
          .first,
      isEmpty,
    );
  });

  test('TenantRepo refreshes personalization after an entry write', () async {
    final db = await seedWorkspace();
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final repo = TenantRepo('t1', db: db);
    await repo.createEntry(
      uid: 'u1',
      workDate: formatYmd(harnessToday()),
      projectId: 'p1',
      categoryId: 'c1',
      projectName: 'Core',
      categoryName: 'Build',
      description: 'Wrote tests',
      durationMinutes: 90,
    );
    await Future<void>.delayed(Duration.zero);
    expect(recording.calls['save_entry'], hasLength(1));
    expect(recording.calls['save_entry']!.single, isNot(contains('timezone')));
    expect(recording.calls['refresh_personalization'], hasLength(1));
  });

  test('TenantRepo coalesces concurrent personalization refreshes', () async {
    final db = await seedWorkspace();
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final repo = TenantRepo('t1', db: db);
    final today = formatYmd(harnessToday());
    await Future.wait([
      for (var i = 0; i < 5; i++)
        repo.createEntry(
          uid: 'u1',
          workDate: today,
          projectId: 'p1',
          categoryId: 'c1',
          projectName: 'Core',
          categoryName: 'Build',
          description: 'Batch $i',
          durationMinutes: 30,
        ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(recording.calls['save_entry'], hasLength(5));
    expect(recording.calls['refresh_personalization'], hasLength(1));
  });

  test('a write during the scan gets one follow-up', () async {
    final db = await seedWorkspace();
    final gate = Completer<void>();
    var refreshes = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'save_entry') return {'entryId': 'e1'};
        if (name == 'refresh_personalization') {
          refreshes++;
          if (refreshes == 1) await gate.future;
          return {};
        }
        return {};
      },
    );
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final repo = TenantRepo('t1', db: db);
    final today = formatYmd(harnessToday());
    Future<void> write(String description) => repo.createEntry(
      uid: 'u1',
      workDate: today,
      projectId: 'p1',
      categoryId: 'c1',
      projectName: 'Core',
      categoryName: 'Build',
      description: description,
      durationMinutes: 30,
    );

    await write('First');
    await Future<void>.delayed(Duration.zero);
    expect(refreshes, 1);
    await write('Second');
    await write('Third');
    expect(refreshes, 1);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(refreshes, 2);
  });

  test('a write during the follow-up is not dropped', () async {
    final db = await seedWorkspace();
    final gates = [Completer<void>(), Completer<void>()];
    var refreshes = 0;
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'save_entry') return {'entryId': 'e1'};
        if (name == 'refresh_personalization') {
          final n = refreshes;
          refreshes++;
          if (n < gates.length) await gates[n].future;
          return {};
        }
        return {};
      },
    );
    addTearDown(() {
      for (final gate in gates) {
        if (!gate.isCompleted) gate.complete();
      }
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final repo = TenantRepo('t1', db: db);
    final today = formatYmd(harnessToday());
    Future<void> write(String description) => repo.createEntry(
      uid: 'u1',
      workDate: today,
      projectId: 'p1',
      categoryId: 'c1',
      projectName: 'Core',
      categoryName: 'Build',
      description: description,
      durationMinutes: 30,
    );

    await write('First');
    await Future<void>.delayed(Duration.zero);
    expect(refreshes, 1);
    await write('During first');
    gates[0].complete();
    await Future<void>.delayed(Duration.zero);
    expect(refreshes, 2);
    await write('During follow-up');
    expect(refreshes, 2);
    gates[1].complete();
    await Future<void>.delayed(Duration.zero);
    expect(refreshes, 3);
  });

  test('a ranking refresh failure must not fail the entry write', () async {
    final db = await seedWorkspace();
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async {
        if (name == 'save_entry') return {'entryId': 'e1'};
        if (name == 'refresh_personalization') {
          throw StateError('ranking-down');
        }
        return {};
      },
    );
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final repo = TenantRepo('t1', db: db);
    final id = await repo.createEntry(
      uid: 'u1',
      workDate: formatYmd(harnessToday()),
      projectId: 'p1',
      categoryId: 'c1',
      projectName: 'Core',
      categoryName: 'Build',
      description: 'Wrote tests',
      durationMinutes: 90,
    );
    expect(id, 'e1');
    await Future<void>.delayed(Duration.zero);
  });

  test('TenantRepo deletes through delete_entry', () async {
    final db = await seedWorkspace();
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });
    final repo = TenantRepo('t1', db: db);
    await repo.deleteEntry('e1');
    await Future<void>.delayed(Duration.zero);
    expect(recording.calls['delete_entry'], [
      {'tenantId': 't1', 'entryId': 'e1'},
    ]);
    expect(recording.calls['refresh_personalization'], hasLength(1));
  });

  test('unlockUntil ignores non-timestamp values', () async {
    final db = FakeFirebaseFirestore();
    await db
        .collection('tenants')
        .doc('t1')
        .collection('dayUnlocks')
        .doc('u1_2026-08-01')
        .set({'unlockedUntil': 'later'});
    final repo = TenantRepo('t1', db: db);
    expect(await repo.unlockUntil('u1', '2026-08-01').first, isNull);
  });

  test('unlockUntil requires matching worker and date', () async {
    final db = FakeFirebaseFirestore();
    final until = DateTime.utc(2026, 9, 8, 12);
    await db
        .collection('tenants')
        .doc('t1')
        .collection('dayUnlocks')
        .doc('u1_2026-08-01')
        .set({
          'uid': 'other',
          'workDate': '2026-08-01',
          'unlockedUntil': Timestamp.fromDate(until),
        });
    final repo = TenantRepo('t1', db: db);
    expect(await repo.unlockUntil('u1', '2026-08-01').first, isNull);

    await db
        .collection('tenants')
        .doc('t1')
        .collection('dayUnlocks')
        .doc('u1_2026-08-01')
        .set({
          'uid': 'u1',
          'workDate': '2026-07-31',
          'unlockedUntil': Timestamp.fromDate(until),
        });
    expect(await repo.unlockUntil('u1', '2026-08-01').first, isNull);

    await db
        .collection('tenants')
        .doc('t1')
        .collection('dayUnlocks')
        .doc('u1_2026-08-01')
        .set({
          'uid': 'u1',
          'workDate': '2026-08-01',
          'unlockedUntil': Timestamp.fromDate(until),
        });
    expect(await repo.unlockUntil('u1', '2026-08-01').first, until);
  });

  test('whereInChunks stays within the Firestore limit', () {
    expect(whereInChunks(const []), isEmpty);
    expect(whereInChunks(['a']), [
      ['a'],
    ]);
    final ids = [for (var i = 0; i < kFirestoreWhereInLimit + 1; i++) 'p$i'];
    final chunks = whereInChunks(ids);
    expect(chunks, hasLength(2));
    expect(chunks.first, hasLength(kFirestoreWhereInLimit));
    expect(chunks.last, ['p$kFirestoreWhereInLimit']);
  });

  test(
    'assigned projects keep assignment order across whereIn chunks',
    () async {
      final db = FakeFirebaseFirestore();
      final repo = TenantRepo('t1', db: db);
      final ids = [for (var i = 0; i < kFirestoreWhereInLimit + 1; i++) 'p$i'];
      for (final id in ids.reversed) {
        await db
            .collection('tenants')
            .doc('t1')
            .collection('projects')
            .doc(id)
            .set({
              'name': id,
              'active': true,
              'createdAt': Timestamp.now(),
              'createdBy': 'u1',
            });
      }
      expect(
        (await repo.assignedProjects([
          ...ids,
          'missing',
        ]).first).map((p) => p.id),
        ids,
      );
    },
  );

  test('loadAllProjects returns cached projects without a long wait', () async {
    final db = await seedWorkspace();
    final repo = TenantRepo('t1', db: db);
    final projects = await repo.loadAllProjects().timeout(
      const Duration(seconds: 1),
    );
    expect(projects.map((p) => p.id), contains('p1'));
    expect(projects.singleWhere((p) => p.id == 'p1').name, 'Core');
  });

  test(
    'loadAllProjects can paint from a server get when the cache is cold',
    () async {
      final db = await seedWorkspace();
      final repo = TenantRepo('t1', db: db);
      // FakeFirestore serves Source.server from memory; this is the path a
      // cold visit takes after an empty cache miss.
      final projects = await repo.loadAllProjects();
      expect(projects, isNotEmpty);
      expect(projects.map((p) => p.name), contains('Core'));
    },
  );

  test('concurrent loadAllProjects share one cache-then-server read', () async {
    debugResetProjectReadSharing();
    addTearDown(debugResetProjectReadSharing);
    final db = await seedWorkspace();
    final repo = TenantRepo('t1', db: db);
    final results = await Future.wait([
      repo.loadAllProjects(),
      repo.loadAllProjects(),
      repo.loadAllProjects(),
    ]);
    expect(debugProjectReadAttempts, 1);
    expect(results[0].map((p) => p.id), contains('p1'));
    expect(results[1].map((p) => p.id), contains('p1'));
    expect(results[2].map((p) => p.id), contains('p1'));
  });

  test('a shared project read is not reused after it errors', () async {
    debugResetProjectReadSharing();
    addTearDown(debugResetProjectReadSharing);
    final hang = Completer<List<Project>>();
    var calls = 0;
    Future<List<Project>> read() {
      calls++;
      if (calls == 1) return hang.future;
      return Future.value([
        Project(id: 'p1', name: 'Core', active: true),
      ]);
    }

    final first = debugSharedProjectRead('t1|all', read);
    final second = debugSharedProjectRead('t1|all', read);
    expect(calls, 1);
    hang.completeError(StateError('failed'));
    await expectLater(first, throwsStateError);
    await expectLater(second, throwsStateError);
    final third = await debugSharedProjectRead('t1|all', read);
    expect(calls, 2);
    expect(third.single.id, 'p1');
  });

  test('a project read that throws at once is not kept', () async {
    debugResetProjectReadSharing();
    addTearDown(debugResetProjectReadSharing);
    var calls = 0;
    Future<List<Project>> read() {
      calls++;
      if (calls == 1) throw StateError('failed');
      return Future.value([Project(id: 'p1', name: 'Core', active: true)]);
    }

    await expectLater(debugSharedProjectRead('t1|all', read), throwsStateError);
    final again = await debugSharedProjectRead('t1|all', read);
    expect(calls, 2);
    expect(again.single.id, 'p1');
  });
}
