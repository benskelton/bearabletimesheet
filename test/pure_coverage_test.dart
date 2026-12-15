import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/api.dart';
import 'package:bearabletimesheet/domain/lock.dart';
import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/firebase_options.dart';
import 'package:bearabletimesheet/main.dart' as app_main;
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/download.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;

void main() {
  tzdata.initializeTimeZones();

  test('alreadyHasRows is count-agnostic', () {
    expect(Copy.alreadyHasRows(1), contains('This day is not empty'));
    expect(Copy.alreadyHasRows(2), Copy.alreadyHasRows(1));
  });

  test('unlockAuditLine keeps the ledger order', () {
    expect(
      Copy.unlockAuditLine(
        workDate: '2026-08-20',
        worker: 'ada@paper.test',
        actor: 'bev@paper.test',
      ),
      '2026-08-20  ·  worker ada@paper.test  ·  by bev@paper.test',
    );
  });

  test('emulatorHost uses IPv4 loopback and the page host', () {
    expect(emulatorHost('localhost'), '127.0.0.1');
    expect(emulatorHost('127.0.0.1'), '127.0.0.1');
    expect(emulatorHost(''), '127.0.0.1');
    expect(emulatorHost('192.168.1.5'), '192.168.1.5');
    expect(emulatorHost('example.test'), 'example.test');
  });

  test('emulatorQuery is inert when emulators are off', () {
    expect(useFirebaseEmulators, isFalse);
    expect(emulatorQuery('d'), isNull);
  });

  test('invalid, empty, and GMT zones fall back to Etc/UTC', () {
    expect(locationFor('Not/AZone').name, 'Etc/UTC');
    expect(locationFor('').name, 'Etc/UTC');
    expect(locationFor('GMT').name, 'Etc/UTC');
    expect(locationFor('   ').name, 'Etc/UTC');
  });

  test('decodeCallableData and ApiException', () {
    expect(decodeCallableData({'a': 1})['a'], 1);
    expect(decodeCallableData(null), isEmpty);
    expect(decodeCallableData('x'), isEmpty);
    expect(ApiException('nope').toString(), 'nope');
  });

  test('FunctionsApi maps every callable through invoke', () async {
    String? lastName;
    Map<String, dynamic>? lastData;
    final api = FunctionsApi(
      invoke: (name, data) async {
        lastName = name;
        lastData = data;
        if (name == 'create_workspace') return {'tenantId': 't9'};
        if (name == 'export_entries_csv') return {};
        if (name == 'list_tenants') {
          return {
            'tenants': [
              {'id': 't1', 'name': 'Paper'},
              'skip',
            ],
          };
        }
        return {'ok': true};
      },
    );
    expect(await api.startSession(), {'ok': true});
    expect(lastName, 'start_session');
    expect(lastData, isNull);

    await api.syncStorageClaims(tenantId: 't2');
    expect(lastName, 'sync_storage_claims');
    expect(lastData, {'tenantId': 't2'});

    expect(await api.createWorkspace(name: 'Paper', currency: 'GBP'), 't9');
    expect(lastData?['currency'], 'GBP');
    final missingId = FunctionsApi(
      invoke: (name, data) async => {'tenantId': 1},
    );
    expect(
      missingId.createWorkspace(name: 'Paper', currency: 'GBP'),
      throwsA(isA<ApiException>()),
    );
    await api.inviteMember(
      tenantId: 't',
      email: 'a@b.c',
      role: 'worker',
      assignedProjectIds: const ['p1'],
    );
    await api.setMemberRole(tenantId: 't', uid: 'u', role: 'admin');
    await api.setMemberStatus(tenantId: 't', uid: 'u', status: 'active');
    await api.setAssignments(
      tenantId: 't',
      uid: 'u',
      assignedProjectIds: const ['p1'],
    );
    await api.setExpectedHours(
      tenantId: 't',
      uid: 'u',
      expectedMinutes: const {'mon': 480},
    );
    await api.unlockDay(tenantId: 't', workerUid: 'u', workDate: '2026-08-30');
    expect(
      await api.exportCsv(tenantId: 't', startDate: 'a', endDate: 'b'),
      '',
    );
    await api.setTenantStatus(tenantId: 't', status: 'suspended');
    await api.promoteTenantAdmin(tenantId: 't', uid: 'u', admin: true);
    final tenants = await api.listTenants();
    expect(tenants, hasLength(1));
    expect(tenants.single.id, 't1');
    expect(tenants.single.name, 'Paper');
    await api.createTenant(name: 'N', adminEmail: 'a@b.c');
    expect(lastName, 'create_tenant');
    await api.recordSupportAccess(tenantId: 't');
    await api.leaveWorkspace(tenantId: 't');
    await api.deleteAccount();
    expect(lastName, 'delete_account');
    expect(
      await api.saveEntry(
        tenantId: 't',
        workDate: '2026-09-01',
        projectId: 'p1',
        categoryId: 'c1',
        projectName: 'Core',
        categoryName: 'Build',
        description: 'Hours',
        durationMinutes: 60,
      ),
      '',
    );
    expect(lastName, 'save_entry');
    await api.refreshPersonalization(tenantId: 't');
    expect(lastName, 'refresh_personalization');
    await api.deleteEntry(tenantId: 't', entryId: 'e1');
    expect(lastName, 'delete_entry');
  });

  test('FunctionsApi invoke errors stay ApiExceptions', () async {
    final api = FunctionsApi(
      invoke: (name, data) async => throw ApiException('denied'),
    );
    expect(api.startSession(), throwsA(isA<ApiException>()));
  });

  test('membership defaults and timestamp fallbacks', () {
    final empty = Membership.fromMap({});
    expect(empty.tenantId, '');
    expect(empty.role, 'worker');
    expect(empty.isActive, isTrue);
    final loaded = Personalization.fromMap({
      'projectCounts': {'p1': null, 'p2': 2},
      'lastUsedAt': {'p1': 'not-a-stamp', 'p2': DateTime.utc(2026, 8, 1)},
      'recentByPair': {
        'p1:c1': 'nope',
        'p1:c2': [
          'skip',
          {'text': 1},
          {'text': 'ok'},
        ],
      },
      'frequentByPair': {
        'p1:c1': [
          {'text': 'often'},
        ],
      },
      'globalRecent': [
        'skip',
        {'text': 1},
        {'text': 'kept'},
      ],
    });
    expect(loaded.projectCounts['p1'], 0);
    expect(loaded.projectCounts['p2'], 2);
    expect(loaded.lastUsedAt.containsKey('p1'), isFalse);
    expect(loaded.lastUsedAt['p2'], DateTime.utc(2026, 8, 1));
    expect(loaded.recentByPair['p1:c1'], isNull);
    expect(loaded.recentByPair['p1:c2'], ['ok']);
    expect(loaded.frequentByPair['p1:c1'], ['often']);
    expect(loaded.globalRecent, ['kept']);
    expect(
      Personalization.fromMap({
        'lastUsedAt': {'p1': Timestamp.fromDate(DateTime.utc(2026, 1, 2))},
      }).lastUsedAt['p1'],
      DateTime.utc(2026, 1, 2),
    );
  });

  test('rank prefers an item that has lastUsed when the other does not', () {
    final ranked = rankPickerItems([
      RankedItem(id: 'b', name: 'Beta', usageCount: 1),
      RankedItem(
        id: 'a',
        name: 'Alpha',
        usageCount: 1,
        lastUsed: DateTime.utc(2026, 8, 1),
      ),
    ]);
    expect(ranked.first.id, 'a');
  });

  test('firebase web options are present and VM platform is rejected', () {
    expect(DefaultFirebaseOptions.web.projectId, 'bearabletimesheet');
    expect(
      DefaultFirebaseOptions.web.appId,
      '1:780974403105:web:b0ac1dd2b51d71c28a3d60',
    );
    expect(DefaultFirebaseOptions.web.measurementId, 'G-BWT0KY2GQJ');
    expect(
      () => DefaultFirebaseOptions.currentPlatform,
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('downloadCsv stub is callable on the VM', () {
    downloadCsv('a,b', 'x.csv');
  });

  test('app semantics flag is resolved at compile time', () {
    expect(app_main.enableAppSemantics, isA<bool>());
  });

  test('paper and motion tokens include the remaining palette', () {
    expect(Motion.micro.inMilliseconds, 180);
    expect(Motion.page.inMilliseconds, 250);
    expect(Motion.bar.inMilliseconds, 450);
    expect(Paper.ink.toARGB32(), 0xFF2A241C);
    expect(Paper.mute.toARGB32(), 0xFF7A7166);
    expect(Paper.rule.toARGB32(), 0xFFD8D0C4);
    expect(Paper.clay.toARGB32(), 0xFF8C4A32);
    expect(Paper.ochre.toARGB32(), 0xFFC4A06A);
    expect(Paper.mist.toARGB32(), 0xFFE8E1D4);
    expect(Paper.paletteWell.toARGB32(), 0xFFEDE5D5);
    expect(Paper.ledgerWell.toARGB32(), 0xFFE5EAE4);
    expect(Paper.entryFace.toARGB32(), 0xFFF6F1E9);
    expect(Paper.chipFace.toARGB32(), 0xFFEFE6D8);
  });
}
