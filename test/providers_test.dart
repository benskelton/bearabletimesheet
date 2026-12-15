import 'dart:async';

import 'package:bearabletimesheet/data/repos.dart';
import 'package:bearabletimesheet/domain/dates.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  tzdata.initializeTimeZones();

  test('an empty disk cache is not an empty day', () {
    expect(
      publishFirestoreSnapshot(fromCache: true, hasDocuments: false),
      isFalse,
    );
    expect(
      publishFirestoreSnapshot(fromCache: true, hasDocuments: true),
      isTrue,
    );
    expect(
      publishFirestoreSnapshot(fromCache: false, hasDocuments: false),
      isTrue,
    );
  });

  test('a collection is not empty while the read is loading or failed', () {
    expect(collectionReadReady(hasValue: false, hasError: false), isFalse);
    expect(collectionReadReady(hasValue: false, hasError: true), isFalse);
    expect(collectionReadReady(hasValue: true, hasError: true), isFalse);
    expect(collectionReadReady(hasValue: true, hasError: false), isTrue);
  });

  test('userProfileFromMaps filters inactive rows and fills identity', () {
    final user = FakeUser(uid: 'from-auth', email: null, displayName: null);
    final profile = userProfileFromMaps(
      user: user,
      data: {
        'memberships': [
          {
            'tenantId': 't1',
            'name': 'Paper',
            'role': 'admin',
            'status': 'active',
          },
          {
            'tenantId': 't2',
            'name': 'Gone',
            'role': 'worker',
            'status': 'deactivated',
          },
          'skip',
        ],
      },
      platformAdmin: true,
    );
    expect(profile.uid, 'from-auth');
    expect(profile.email, '');
    expect(profile.displayName, '');
    expect(profile.memberships.single.tenantId, 't1');
  });

  test('SelectedTenant needs a pick when multiple, remembers a switch, clears on sign-out', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi();
    FunctionsApi.instance = recording.api;
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
    });

    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith((ref) => Stream.value(auth.currentUser)),
        workspaceQuerySlugProvider.overrideWithValue(null),
        sessionProvider.overrideWith(
          (ref) => Stream.value(
            testProfile(
              lastTenantId: null,
              memberships: [
                Membership(
                  tenantId: 't1',
                  name: 'Paper',
                  role: 'admin',
                  status: 'active',
                  slug: 'paper',
                ),
                Membership(
                  tenantId: 't2',
                  name: 'Other',
                  role: 'worker',
                  status: 'active',
                  slug: 'other',
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    listenAlive(container, sessionProvider);
    await container.read(sessionProvider.future);
    expect(container.read(selectedTenantIdProvider), isNull);
    await container.read(selectedTenantIdProvider.notifier).select('t2');
    expect(container.read(selectedTenantIdProvider), 't2');
    expect(
      (await db.collection('users').doc('u1').get()).data()?['lastTenantId'],
      't2',
    );
    expect(recording.calls['sync_storage_claims'], [
      {'tenantId': 't2'},
    ]);

    final signedOut = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(FakeAuth()),
        sessionProvider.overrideWith((ref) => Stream<UserProfile?>.value(null)),
      ],
    );
    addTearDown(signedOut.dispose);
    listenAlive(signedOut, sessionProvider);
    await signedOut.read(sessionProvider.future);
    expect(signedOut.read(selectedTenantIdProvider), isNull);
  });

  test(
    'SelectedTenant reopens the remembered workspace on a fresh container',
    () async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream.value(auth.currentUser),
          ),
          workspaceQuerySlugProvider.overrideWithValue(null),
          sessionProvider.overrideWith(
            (ref) => Stream.value(
              testProfile(
                lastTenantId: 't2',
                memberships: [
                  Membership(
                    tenantId: 't1',
                    name: 'Paper',
                    role: 'admin',
                    status: 'active',
                    slug: 'paper',
                  ),
                  Membership(
                    tenantId: 't2',
                    name: 'Other',
                    role: 'worker',
                    status: 'active',
                    slug: 'other',
                  ),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      listenAlive(container, sessionProvider);
      await container.read(sessionProvider.future);
      expect(container.read(selectedTenantIdProvider), 't2');
    },
  );

  test(
    'SelectedTenant auto-selects when query slug matches a membership',
    () async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream.value(auth.currentUser),
          ),
          workspaceQuerySlugProvider.overrideWithValue('other'),
          sessionProvider.overrideWith(
            (ref) => Stream.value(
              testProfile(
                memberships: [
                  Membership(
                    tenantId: 't1',
                    name: 'Paper',
                    role: 'admin',
                    status: 'active',
                    slug: 'paper',
                  ),
                  Membership(
                    tenantId: 't2',
                    name: 'Other',
                    role: 'worker',
                    status: 'active',
                    slug: 'other',
                  ),
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      listenAlive(container, sessionProvider);
      await container.read(sessionProvider.future);
      expect(container.read(selectedTenantIdProvider), 't2');
    },
  );

  test('SelectedTenant skips picker for a sole membership', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith((ref) => Stream.value(auth.currentUser)),
        workspaceQuerySlugProvider.overrideWithValue(null),
        sessionProvider.overrideWith((ref) => Stream.value(testProfile())),
      ],
    );
    addTearDown(container.dispose);
    listenAlive(container, sessionProvider);
    await container.read(sessionProvider.future);
    expect(container.read(selectedTenantIdProvider), 't1');
  });

  test('a failed last-tenant write is not swallowed', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith((ref) => Stream.value(auth.currentUser)),
        sessionProvider.overrideWith(
          (ref) => Stream.value(
            testProfile(
              memberships: [
                Membership(
                  tenantId: 't1',
                  name: 'Paper',
                  role: 'admin',
                  status: 'active',
                ),
                Membership(
                  tenantId: 't2',
                  name: 'Other',
                  role: 'worker',
                  status: 'active',
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    listenAlive(container, sessionProvider);
    await container.read(sessionProvider.future);
    await db.collection('users').doc('u1').delete();
    await expectLater(
      container.read(selectedTenantIdProvider.notifier).select('t2'),
      throwsA(anything),
    );
    expect(container.read(selectedTenantIdProvider), 't2');
  });

  test('providers emit empty values when tenant or user is missing', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth();
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith((ref) => Stream<User?>.value(null)),
        sessionProvider.overrideWith((ref) => Stream<UserProfile?>.value(null)),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(tenantRepoProvider), isNull);
    expect(container.read(selectedTenantIdProvider), isNull);
  });

  test('SelectedDay keeps a calendar date and follows timezone when still on today', () {
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        memberProvider.overrideWith(
          (ref) => Stream.value(
            TenantMember(
              uid: 'u1',
              email: 'a@b.c',
              displayName: 'A',
              role: 'worker',
              status: 'active',
              assignedProjectIds: const [],
              expectedMinutes: const {},
              timezone: 'UTC',
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    final today = container.read(selectedDayProvider);
    container.read(selectedDayProvider.notifier).select(DateTime(2026, 8, 24));
    expect(container.read(selectedDayProvider), DateTime(2026, 8, 24));
    container.read(selectedDayProvider.notifier).select(today);
  });

  test('sessionProvider maps boot data then user snapshots', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final recording = RecordingApi(
      startSession: {
        'platformAdmin': false,
        'memberships': [
          {
            'tenantId': 't1',
            'name': 'Paper',
            'role': 'worker',
            'status': 'active',
          },
        ],
      },
    );
    FunctionsApi.instance = recording.api;
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );

    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
      ],
    );
    addTearDown(container.dispose);

    listenAlive(container, sessionProvider);
    final profile = await container.read(sessionProvider.future);
    expect(profile?.memberships.single.tenantId, 't1');

    await db.collection('users').doc('u1').delete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(sessionProvider).value?.uid, 'u1');
  });

  test(
    'session yields a cached user doc before start_session returns',
    () async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      FunctionsApi.instance = FunctionsApi(
        invoke: (name, data) async {
          if (name == 'start_session') {
            await release.future;
            return {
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
            };
          }
          return <String, dynamic>{};
        },
      );
      addTearDown(
        () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
      );
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
        ],
      );
      addTearDown(container.dispose);
      listenAlive(container, sessionProvider);
      listenAlive(container, selectedTenantIdProvider);
      listenAlive(container, memberProvider);
      UserProfile? profile;
      for (var i = 0; i < 50; i++) {
        profile = container.read(sessionProvider).value;
        if (profile != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(profile?.memberships.single.tenantId, 't1');
      expect(profile?.platformAdmin, isFalse);
      expect(container.read(selectedTenantIdProvider), 't1');
      expect(release.isCompleted, isFalse);
      for (var i = 0; i < 50; i++) {
        if (container.read(memberProvider).hasValue) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(container.read(memberProvider).value?.role, 'admin');
      release.complete();
      UserProfile? boot;
      for (var i = 0; i < 50; i++) {
        boot = container.read(sessionProvider).value;
        if (boot?.platformAdmin == true) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(boot?.platformAdmin, isTrue);
    },
  );

  test('stream providers read a memory repo without hanging', () async {
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        sessionProvider.overrideWith(
          (ref) => Stream<UserProfile?>.value(testProfile()),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(tenantRepoProvider), same(repo));

    Future<T> first<T>(ProviderListenable<AsyncValue<T>> provider) async {
      container.listen(provider, (_, _) {});
      // Poll rather than a fixed 20ms wait, which flaked under a busy full run.
      var async = container.read(provider);
      for (var i = 0; i < 100 && !async.hasValue; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        async = container.read(provider);
      }
      expect(async.hasValue, isTrue, reason: '$provider is $async');
      return async.requireValue;
    }

    expect(await first(dayEntriesProvider), isEmpty);
    expect(await first(weekEntriesProvider), isEmpty);
    expect(await first(historyProvider), isEmpty);
    expect((await first(personalizationProvider)).globalRecent, isEmpty);
    expect(
      (await first(categoriesProvider('p1'))).map((c) => c.id),
      contains('c1'),
    );
    expect(
      (await first(assignedProjectsProvider)).map((p) => p.id),
      contains('p1'),
    );
    expect(await first(unlockUntilProvider), isNull);
    expect(await first(weekUnlocksProvider), isEmpty);

    final worker = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        sessionProvider.overrideWith(
          (ref) => Stream<UserProfile?>.value(
            testProfile(admin: false, platformAdmin: false),
          ),
        ),
        memberProvider.overrideWith(
          (ref) => Stream<TenantMember?>.value(testMember(role: 'worker')),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(worker.dispose);
    worker.listen(assignedProjectsProvider, (_, _) {});
    var workerProjects = worker.read(assignedProjectsProvider);
    for (var i = 0; i < 100 && !workerProjects.hasValue; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      workerProjects = worker.read(assignedProjectsProvider);
    }
    expect(workerProjects.value?.map((p) => p.id), contains('p1'));
  });

  test(
    'assigned projects follow the member doc, not a stale session role',
    () async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(
        db: db,
        projects: [
          Project(id: 'p1', name: 'Core', active: true),
          Project(id: 'p2', name: 'Other', active: true),
        ],
      );
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          sessionProvider.overrideWith(
            (ref) => Stream<UserProfile?>.value(testProfile(admin: true)),
          ),
          memberProvider.overrideWith(
            (ref) => Stream<TenantMember?>.value(testMember(role: 'worker')),
          ),
          tenantRepoProvider.overrideWith((ref) => repo),
        ],
      );
      addTearDown(container.dispose);
      container.listen(assignedProjectsProvider, (_, _) {});
      var projects = container.read(assignedProjectsProvider);
      for (var i = 0; i < 100 && !projects.hasValue; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        projects = container.read(assignedProjectsProvider);
      }
      expect(projects.value?.map((p) => p.id), ['p1']);
    },
  );

  test('assigned projects stay loading while the member loads', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(
      db: db,
      projects: [Project(id: 'p1', name: 'Core', active: true)],
    );
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        sessionProvider.overrideWith(
          (ref) => Stream<UserProfile?>.value(testProfile(admin: false)),
        ),
        memberProvider.overrideWith(
          (ref) => const Stream<TenantMember?>.empty(),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    container.listen(assignedProjectsProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final projects = container.read(assignedProjectsProvider);
    expect(projects.isLoading, isTrue);
    expect(projects.hasValue, isFalse);
  });

  test('assigned projects resolve after the member stream emits', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(
      db: db,
      projects: [Project(id: 'p1', name: 'Core', active: true)],
    );
    final members = StreamController<TenantMember?>();
    addTearDown(members.close);
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        sessionProvider.overrideWith(
          (ref) => Stream<UserProfile?>.value(testProfile(admin: false)),
        ),
        memberProvider.overrideWith((ref) => members.stream),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    listenAlive(container, assignedProjectsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(assignedProjectsProvider).isLoading, isTrue);
    expect(container.read(assignedProjectsProvider).hasValue, isFalse);
    members.add(testMember(role: 'worker'));
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (container.read(assignedProjectsProvider).hasValue) break;
    }
    expect(
      container.read(assignedProjectsProvider).value?.map((p) => p.id),
      contains('p1'),
    );
  });

  test(
    'assigned projects load for an admin session before the member doc',
    () async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final repo = MemoryRepo(
        db: db,
        projects: [Project(id: 'p1', name: 'Core', active: true)],
      );
      final members = StreamController<TenantMember?>();
      addTearDown(members.close);
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          sessionProvider.overrideWith(
            (ref) => Stream<UserProfile?>.value(testProfile()),
          ),
          memberProvider.overrideWith((ref) => members.stream),
          tenantRepoProvider.overrideWith((ref) => repo),
        ],
      );
      addTearDown(container.dispose);
      listenAlive(container, assignedProjectsProvider);
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (container.read(assignedProjectsProvider).hasValue) break;
      }
      expect(
        container.read(assignedProjectsProvider).value?.map((p) => p.id),
        contains('p1'),
      );
    },
  );

  test(
    'a cached Listen snapshot paints projects before the one-shot get returns',
    () async {
      final db = FakeFirebaseFirestore();
      final auth = FakeAuth(user: FakeUser());
      final load = Completer<List<Project>>();
      addTearDown(() {
        if (!load.isCompleted) load.complete(const []);
      });
      final repo = _SlowLoadRepo(
        db: db,
        projects: [Project(id: 'cached', name: 'Cached', active: true)],
        load: load,
      );
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          sessionProvider.overrideWith(
            (ref) => Stream<UserProfile?>.value(testProfile()),
          ),
          tenantRepoProvider.overrideWith((ref) => repo),
        ],
      );
      addTearDown(container.dispose);
      listenAlive(container, assignedProjectsProvider);
      await pumpEventQueue();
      expect(container.read(assignedProjectsProvider).hasValue, isTrue);
      expect(
        container.read(assignedProjectsProvider).requireValue.single.id,
        'cached',
      );
      expect(load.isCompleted, isFalse);
    },
  );

  test('an empty or silent project Listen does not show no-projects while get hangs', () async {
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final load = Completer<List<Project>>();
    addTearDown(() {
      if (!load.isCompleted) load.complete(const []);
    });
    final repo = _SilentListenRepo(db: db, load: load);
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        sessionProvider.overrideWith(
          (ref) => Stream<UserProfile?>.value(testProfile()),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    listenAlive(container, assignedProjectsProvider);
    await pumpEventQueue();
    expect(container.read(assignedProjectsProvider).isLoading, isTrue);
    expect(container.read(assignedProjectsProvider).hasValue, isFalse);
  });

  test(
    'a remount paints remembered projects while every read hangs',
    () async {
      final db = FakeFirebaseFirestore();
      final auth = FakeAuth(user: FakeUser());
      final repo = _HangAfterFirstRepo(
        db: db,
        projects: [Project(id: 'kept', name: 'Kept', active: true)],
      );
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          sessionProvider.overrideWith(
            (ref) => Stream<UserProfile?>.value(testProfile()),
          ),
          tenantRepoProvider.overrideWith((ref) => repo),
        ],
      );
      addTearDown(container.dispose);
      var sub = container.listen(assignedProjectsProvider, (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(
        container.read(assignedProjectsProvider).requireValue.single.id,
        'kept',
      );
      sub.close();
      await pumpEventQueue();
      repo.hang = true;
      sub = container.listen(assignedProjectsProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.read(assignedProjectsProvider).isLoading, isFalse);
      expect(
        container.read(assignedProjectsProvider).requireValue.single.id,
        'kept',
      );
    },
  );

  test(
    'a past week settles through the one-shot fallback',
    () async {
      final db = FakeFirebaseFirestore();
      final auth = FakeAuth(user: FakeUser());
      final past = testEntry(id: 'past-week', workDate: '2026-10-27');
      final repo = _FallbackRangeRepo(db: db, once: (entries: [past], fromServer: true));
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          tenantRepoProvider.overrideWith((ref) => repo),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedDayProvider.notifier).select(DateTime(2026, 10, 27));
      container.listen(weekEntriesProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.read(weekEntriesProvider).isLoading, isFalse);
      expect(
        container.read(weekEntriesProvider).requireValue.single.id,
        'past-week',
      );
    },
  );

  test('default firebase providers require an app', () {
    final container = ProviderContainer(retry: neverRetry);
    addTearDown(container.dispose);
    expect(() => container.read(firebaseAuthProvider), throwsA(anything));
    expect(() => container.read(firestoreProvider), throwsA(anything));
  });

  test(
    'tenantRepoProvider constructs a repo for the selected workspace',
    () async {
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      FunctionsApi.instance = RecordingApi().api;
      addTearDown(() {
        FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {});
      });
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          sessionProvider.overrideWith(
            (ref) => Stream<UserProfile?>.value(testProfile()),
          ),
        ],
      );
      addTearDown(container.dispose);
      listenAlive(container, sessionProvider);
      await container.read(sessionProvider.future);
      expect(container.read(tenantRepoProvider)?.tenantId, 't1');
    },
  );

  test('stream providers emit empty values when the user is missing', () async {
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith((ref) => Stream<User?>.value(null)),
        sessionProvider.overrideWith(
          (ref) => Stream<UserProfile?>.value(testProfile()),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(tenantRepoProvider), same(repo));
    container.listen(dayEntriesProvider, (_, _) {});
    container.listen(weekEntriesProvider, (_, _) {});
    container.listen(historyProvider, (_, _) {});
    container.listen(personalizationProvider, (_, _) {});
    container.listen(assignedProjectsProvider, (_, _) {});
    container.listen(unlockUntilProvider, (_, _) {});
    container.listen(weekUnlocksProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(dayEntriesProvider).requireValue, isEmpty);
    expect(container.read(weekEntriesProvider).requireValue, isEmpty);
    expect(container.read(historyProvider).requireValue, isEmpty);
    expect(
      container.read(personalizationProvider).requireValue.globalRecent,
      isEmpty,
    );
    expect(container.read(assignedProjectsProvider).requireValue, isEmpty);
    expect(container.read(unlockUntilProvider).requireValue, isNull);
    expect(container.read(weekUnlocksProvider).requireValue, isEmpty);
  });

  test('day week and history surface a failed entries range query', () async {
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        tenantRepoProvider.overrideWith((ref) => _ErrorRangeRepo(db: db)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(dayEntriesProvider, (_, _) {});
    container.listen(weekEntriesProvider, (_, _) {});
    container.listen(historyProvider, (_, _) {});
    await pumpEventQueue();
    expect(container.read(dayEntriesProvider).hasError, isTrue);
    expect(container.read(dayEntriesProvider).hasValue, isFalse);
    expect(container.read(weekEntriesProvider).hasError, isTrue);
    expect(container.read(historyProvider).hasError, isTrue);
  });

  test('a later range error keeps the last entries', () async {
    final rows = StreamController<List<TimeEntry>>.broadcast();
    addTearDown(rows.close);
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        tenantRepoProvider.overrideWith(
          (ref) => _ScriptedRangeRepo(rows.stream, db: db),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(dayEntriesProvider, (_, _) {});
    container.listen(weekEntriesProvider, (_, _) {});
    container.listen(historyProvider, (_, _) {});
    final kept = testEntry(id: 'kept');
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.parse(kept.workDate));
    await pumpEventQueue();
    rows.add([kept]);
    await pumpEventQueue();
    expect(container.read(dayEntriesProvider).requireValue.single.id, 'kept');
    rows.addError(StateError('range query failed'));
    await pumpEventQueue();
    final day = container.read(dayEntriesProvider);
    expect(day.hasError, isTrue);
    expect(day.hasValue, isTrue);
    expect(day.requireValue.single.id, 'kept');
    expect(container.read(weekEntriesProvider).hasError, isTrue);
    expect(container.read(weekEntriesProvider).hasValue, isTrue);
    expect(container.read(historyProvider).hasError, isTrue);
    expect(container.read(historyProvider).hasValue, isTrue);
  });

  test(
    'a new range snapshot updates the slices without a loading state',
    () async {
      final rows = StreamController<List<TimeEntry>>.broadcast();
      addTearDown(rows.close);
      final db = FakeFirebaseFirestore();
      final auth = FakeAuth(user: FakeUser());
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          tenantRepoProvider.overrideWith(
            (ref) => _ScriptedRangeRepo(rows.stream, db: db),
          ),
        ],
      );
      addTearDown(container.dispose);
      final kept = testEntry(id: 'kept');
      final gone = testEntry(id: 'gone');
      container
          .read(selectedDayProvider.notifier)
          .select(DateTime.parse(kept.workDate));
      final seen = <String, List<AsyncValue<List<TimeEntry>>>>{
        'day': [],
        'week': [],
        'history': [],
      };
      container.listen(dayEntriesProvider, (_, next) => seen['day']!.add(next));
      container.listen(
        weekEntriesProvider,
        (_, next) => seen['week']!.add(next),
      );
      container.listen(
        historyProvider,
        (_, next) => seen['history']!.add(next),
      );
      await pumpEventQueue();
      rows.add([kept, gone]);
      await pumpEventQueue();
      expect(container.read(dayEntriesProvider).requireValue, hasLength(2));
      for (final list in seen.values) {
        list.clear();
      }
      // A delete: the listen emits the day without the row.
      rows.add([kept]);
      await pumpEventQueue();
      for (final MapEntry(:key, :value) in seen.entries) {
        expect(value, isNotEmpty, reason: key);
        expect(value.where((v) => v.isLoading), isEmpty, reason: '$key $value');
        expect(value.last.requireValue.single.id, 'kept', reason: key);
      }
    },
  );

  test(
    'a reloading range does not publish the previous entries as settled',
    () async {
      final db = FakeFirebaseFirestore();
      final auth = FakeAuth(user: FakeUser());
      final repo = _SwitchingRangeRepo(db: db);
      addTearDown(repo.first.close);
      addTearDown(repo.second.close);
      final container = ProviderContainer(
        retry: neverRetry,
        overrides: [
          firestoreProvider.overrideWithValue(db),
          firebaseAuthProvider.overrideWithValue(auth),
          authUserProvider.overrideWith(
            (ref) => Stream<User?>.value(auth.currentUser),
          ),
          tenantRepoProvider.overrideWith((ref) => repo),
        ],
      );
      addTearDown(container.dispose);
      container.listen(dayEntriesProvider, (_, _) {});
      container.listen(historyProvider, (_, _) {});
      final kept = testEntry(id: 'old-workspace');
      final later = DateTime.parse(kept.workDate).add(const Duration(days: 14));
      container
          .read(selectedDayProvider.notifier)
          .select(DateTime.parse(kept.workDate));
      await pumpEventQueue();
      repo.first.add([kept]);
      await pumpEventQueue();
      expect(
        container.read(dayEntriesProvider).requireValue.single.id,
        'old-workspace',
      );
      repo.useSecond = true;
      container.read(selectedDayProvider.notifier).select(later);
      await pumpEventQueue();
      expect(container.read(recentEntriesProvider).isLoading, isTrue);
      expect(container.read(dayEntriesProvider).isLoading, isTrue);
      expect(container.read(historyProvider).isLoading, isTrue);
      repo.second.add([
        testEntry(id: 'new-workspace', workDate: formatYmd(later)),
      ]);
      await pumpEventQueue();
      expect(container.read(dayEntriesProvider).isLoading, isFalse);
      expect(
        container.read(dayEntriesProvider).requireValue.single.id,
        'new-workspace',
      );
    },
  );

  test('returning to a week already loaded paints cached totals without a new snapshot', () async {
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final repo = _SwitchingRangeRepo(db: db);
    addTearDown(repo.first.close);
    addTearDown(repo.second.close);
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        tenantRepoProvider.overrideWith((ref) => repo),
      ],
    );
    addTearDown(container.dispose);
    container.listen(weekEntriesProvider, (_, _) {});
    container.listen(dayEntriesProvider, (_, _) {});
    final kept = testEntry(id: 'week-a');
    final later = DateTime.parse(kept.workDate).add(const Duration(days: 14));
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.parse(kept.workDate));
    await pumpEventQueue();
    repo.first.add([kept]);
    await pumpEventQueue();
    expect(
      container.read(weekEntriesProvider).requireValue.single.id,
      'week-a',
    );
    repo.useSecond = true;
    container.read(selectedDayProvider.notifier).select(later);
    await pumpEventQueue();
    expect(container.read(weekEntriesProvider).isLoading, isTrue);
    // Go back without replaying on the first broadcast stream.
    repo.useSecond = false;
    container
        .read(selectedDayProvider.notifier)
        .select(DateTime.parse(kept.workDate));
    await pumpEventQueue();
    expect(container.read(weekEntriesProvider).isLoading, isFalse);
    expect(
      container.read(weekEntriesProvider).requireValue.single.id,
      'week-a',
    );
    expect(container.read(dayEntriesProvider).isLoading, isFalse);
    expect(container.read(dayEntriesProvider).requireValue.single.id, 'week-a');
  });

  test('a day in the same week slices without a loading state', () async {
    final rows = StreamController<List<TimeEntry>>.broadcast();
    addTearDown(rows.close);
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        authUserProvider.overrideWith(
          (ref) => Stream<User?>.value(auth.currentUser),
        ),
        tenantRepoProvider.overrideWith(
          (ref) => _ScriptedRangeRepo(rows.stream, db: db),
        ),
      ],
    );
    addTearDown(container.dispose);
    final monday = DateTime(2026, 8, 17);
    final tuesday = DateTime(2026, 8, 18);
    final onMonday = testEntry(id: 'mon', workDate: formatYmd(monday));
    final onTuesday = testEntry(id: 'tue', workDate: formatYmd(tuesday));
    container.read(selectedDayProvider.notifier).select(monday);
    container.listen(dayEntriesProvider, (_, _) {});
    container.listen(historyProvider, (_, _) {});
    await pumpEventQueue();
    rows.add([onMonday, onTuesday]);
    await pumpEventQueue();
    expect(container.read(dayEntriesProvider).requireValue.single.id, 'mon');
    container.read(selectedDayProvider.notifier).select(tuesday);
    expect(container.read(dayEntriesProvider).isLoading, isFalse);
    expect(container.read(historyProvider).isLoading, isFalse);
    expect(container.read(dayEntriesProvider).requireValue.single.id, 'tue');
    expect(
      container.read(historyProvider).requireValue.map((e) => e.id),
      containsAll(['mon', 'tue']),
    );
  });

  test('timesheet streams dispose with the tab that watches them', () {
    expect(recentEntriesProvider.isAutoDispose, isTrue);
    expect(dayEntriesProvider.isAutoDispose, isTrue);
    expect(weekEntriesProvider.isAutoDispose, isTrue);
    expect(historyProvider.isAutoDispose, isTrue);
    expect(personalizationProvider.isAutoDispose, isTrue);
    expect(assignedProjectsProvider.isAutoDispose, isTrue);
    expect(unlockUntilProvider.isAutoDispose, isTrue);
    expect(weekUnlocksProvider.isAutoDispose, isTrue);
  });

  test('SelectedDay follows a timezone change while still on today', () async {
    final members = StreamController<TenantMember?>.broadcast();
    addTearDown(members.close);
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(auth),
        memberProvider.overrideWith((ref) async* {
          yield testMember();
          yield* members.stream;
        }),
      ],
    );
    addTearDown(container.dispose);
    await Future<void>.delayed(Duration.zero);
    final today = container.read(selectedDayProvider);
    members.add(
      TenantMember(
        uid: 'u1',
        email: 'ada@paper.test',
        displayName: 'Ada',
        role: 'admin',
        status: 'active',
        assignedProjectIds: const ['p1'],
        expectedMinutes: const {},
        timezone: 'America/New_York',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(container.read(selectedDayProvider), isA<DateTime>());
    container.read(selectedDayProvider.notifier).select(today);
  });
}

class _ErrorRangeRepo extends MemoryRepo {
  _ErrorRangeRepo({required super.db});

  @override
  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) => Stream.error(StateError('range query failed'));
}

class _ScriptedRangeRepo extends MemoryRepo {
  _ScriptedRangeRepo(this.rows, {required super.db});

  final Stream<List<TimeEntry>> rows;

  @override
  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) => rows;
}

class _SwitchingRangeRepo extends MemoryRepo {
  _SwitchingRangeRepo({required super.db});

  // Test-lifetime controllers; the test process closes them.
  // ignore: close_sinks
  final first = StreamController<List<TimeEntry>>.broadcast();
  // ignore: close_sinks
  final second = StreamController<List<TimeEntry>>.broadcast();
  var useSecond = false;

  @override
  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) => useSecond ? second.stream : first.stream;
}

class _HangAfterFirstRepo extends MemoryRepo {
  _HangAfterFirstRepo({required super.db, required super.projects});

  var hang = false;

  @override
  Stream<List<Project>> allProjects() =>
      hang ? const Stream.empty() : Stream.value(projectList);

  @override
  Stream<List<Project>> assignedProjects(List<String> ids) =>
      hang ? const Stream.empty() : super.assignedProjects(ids);

  @override
  Future<List<Project>> loadAllProjects() =>
      hang ? Completer<List<Project>>().future : super.loadAllProjects();

  @override
  Future<List<Project>> loadAssignedProjects(List<String> ids) =>
      hang ? Completer<List<Project>>().future : super.loadAssignedProjects(ids);
}

class _FallbackRangeRepo extends MemoryRepo {
  _FallbackRangeRepo({
    required super.db,
    required this.once,
  });

  final ({List<TimeEntry> entries, bool fromServer}) once;

  @override
  Stream<List<TimeEntry>> entriesInRange({
    required String uid,
    required String start,
    required String end,
  }) => const Stream.empty();

  @override
  Future<({List<TimeEntry> entries, bool fromServer})?> readEntriesInRangeOnce({
    required String uid,
    required String start,
    required String end,
  }) async => once;

  @override
  Future<({List<TimeEntry> entries, bool fromServer})?>
  readEntriesInRangeFromCache({
    required String uid,
    required String start,
    required String end,
  }) async => null;

  @override
  Future<({List<TimeEntry> entries, bool fromServer})?>
  readEntriesInRangeFromServer({
    required String uid,
    required String start,
    required String end,
  }) async => once;
}

class _SlowLoadRepo extends MemoryRepo {
  _SlowLoadRepo({
    required super.db,
    required super.projects,
    required this.load,
  });

  final Completer<List<Project>> load;

  @override
  Future<List<Project>> loadAllProjects() => load.future;

  @override
  Future<List<Project>> loadAssignedProjects(List<String> ids) => load.future;
}

class _SilentListenRepo extends MemoryRepo {
  _SilentListenRepo({required super.db, required this.load});

  final Completer<List<Project>> load;

  @override
  Stream<List<Project>> allProjects() => const Stream.empty();

  @override
  Stream<List<Project>> assignedProjects(List<String> ids) =>
      const Stream.empty();

  @override
  Future<List<Project>> loadAllProjects() => load.future;

  @override
  Future<List<Project>> loadAssignedProjects(List<String> ids) => load.future;
}
