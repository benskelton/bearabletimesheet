import 'package:bearabletimesheet/domain/models.dart';
import 'package:bearabletimesheet/domain/optimistic_ledger.dart';
import 'package:flutter_test/flutter_test.dart';

TimeEntry entry({
  required String id,
  String workDate = '2026-09-19',
  int minutes = 60,
  String description = 'Build',
}) {
  final t = DateTime.utc(2026, 9, 19);
  return TimeEntry(
    id: id,
    tenantId: 't1',
    uid: 'u1',
    workDate: workDate,
    projectId: 'p1',
    categoryId: 'c1',
    projectName: 'Core',
    categoryName: 'Build',
    description: description,
    durationMinutes: minutes,
    editableUntil: DateTime.utc(2099, 1, 1),
    createdAt: t,
    updatedAt: t,
  );
}

void main() {
  test('merge shows pending create before live has it', () {
    final ledger = OptimisticLedger();
    final pending = entry(id: ledger.nextPendingId());
    ledger.putCreate(pending);
    final listed = ledger.merge(
      live: const [],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.map((e) => e.id), [pending.id]);
    expect(
      ledger.loggedMinutes(live: const [], ymd: '2026-09-19', deletedIds: {}),
      60,
    );
  });

  test('a duplicate stays beside the row it copied', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId), alreadyOnDay: {'srv-1'});
    final live = [entry(id: 'srv-1')];
    final listed = ledger.merge(live: live, ymd: '2026-09-19', deletedIds: {});
    expect(listed.map((e) => e.id).toSet(), {pendingId, 'srv-1'});
    expect(
      ledger.loggedMinutes(live: live, ymd: '2026-09-19', deletedIds: {}),
      120,
    );
  });

  test('a duplicate hides once its own saved row is in live', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId), alreadyOnDay: {'srv-1'});
    final listed = ledger.merge(
      live: [
        entry(id: 'srv-1'),
        entry(id: 'srv-2'),
      ],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.map((e) => e.id).toSet(), {'srv-1', 'srv-2'});
    expect(ledger.pendingCreates[pendingId], isNotNull);
  });

  test('a second copy stays when an earlier copy has already saved', () {
    final ledger = OptimisticLedger();
    final first = ledger.nextPendingId();
    ledger.putCreate(entry(id: first), alreadyOnDay: {'srv-1'});
    expect(ledger.promoteCreate(pendingId: first, serverId: 'srv-2'), isTrue);
    final second = ledger.nextPendingId();
    ledger.putCreate(entry(id: second), alreadyOnDay: {'srv-1'});
    final listed = ledger.merge(
      live: [
        entry(id: 'srv-1'),
        entry(id: 'srv-2'),
      ],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.map((e) => e.id), contains(second));
    final saved = ledger.merge(
      live: [
        entry(id: 'srv-1'),
        entry(id: 'srv-2'),
        entry(id: 'srv-3'),
      ],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(saved.map((e) => e.id), isNot(contains(second)));
  });

  test('merge hides a pending row once live has the same fields', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId));
    final listed = ledger.merge(
      live: [entry(id: 'srv-1')],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.map((e) => e.id), ['srv-1']);
    expect(
      ledger.loggedMinutes(
        live: [entry(id: 'srv-1')],
        ymd: '2026-09-19',
        deletedIds: {},
      ),
      60,
    );
    expect(ledger.pendingCreates[pendingId], isNotNull);
  });

  test('merge keeps a bumped pending beside a shorter live row', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId, minutes: 90));
    final listed = ledger.merge(
      live: [entry(id: 'srv-1', minutes: 60)],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.map((e) => e.id).toSet(), {pendingId, 'srv-1'});
  });

  test('a deleted live twin does not hide the pending row', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId));
    final listed = ledger.merge(
      live: [entry(id: 'srv-1')],
      ymd: '2026-09-19',
      deletedIds: {'srv-1'},
    );
    expect(listed.single.id, pendingId);
  });

  test('merge does not drop in-flight pending ids that appear in live', () {
    final ledger = OptimisticLedger();
    final pending = entry(id: ledger.nextPendingId());
    ledger.putCreate(pending);
    final overlay = ledger.merge(
      live: const [],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    final again = ledger.merge(
      live: overlay,
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(again.single.id, pending.id);
    expect(ledger.pendingCreates[pending.id], isNotNull);
  });

  test('promote keeps row under server id until live arrives', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId));
    expect(
      ledger.promoteCreate(pendingId: pendingId, serverId: 'srv-1'),
      isTrue,
    );
    final listed = ledger.merge(
      live: const [],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.single.id, 'srv-1');
    final live = [entry(id: 'srv-1')];
    final after = ledger.merge(live: live, ymd: '2026-09-19', deletedIds: {});
    expect(after.single.id, 'srv-1');
    expect(ledger.pendingCreates, isEmpty);
  });

  test('merge keeps a promoted overlay until live matches the fields', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId, minutes: 60));
    ledger.pendingCreates[pendingId] = entry(id: pendingId, minutes: 90);
    expect(
      ledger.promoteCreate(pendingId: pendingId, serverId: 'srv-1'),
      isTrue,
    );
    final listed = ledger.merge(
      live: [entry(id: 'srv-1', minutes: 60)],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(listed.single.durationMinutes, 90);
    expect(ledger.pendingCreates['srv-1'], isNotNull);
    ledger.merge(
      live: [entry(id: 'srv-1', minutes: 90)],
      ymd: '2026-09-19',
      deletedIds: {},
    );
    expect(ledger.pendingCreates, isEmpty);
  });

  test('cancel before promote asks caller to delete server row', () {
    final ledger = OptimisticLedger();
    final pendingId = ledger.nextPendingId();
    ledger.putCreate(entry(id: pendingId));
    ledger.cancelCreate(pendingId);
    expect(
      ledger.merge(live: const [], ymd: '2026-09-19', deletedIds: {}),
      isEmpty,
    );
    expect(
      ledger.promoteCreate(pendingId: pendingId, serverId: 'srv-1'),
      isFalse,
    );
  });

  test('override amends live row until stream matches', () {
    final ledger = OptimisticLedger();
    final live = [entry(id: 'e1', minutes: 60)];
    ledger.putOverride(entry(id: 'e1', minutes: 90, description: 'Edited'));
    final listed = ledger.merge(live: live, ymd: '2026-09-19', deletedIds: {});
    expect(listed.single.durationMinutes, 90);
    expect(listed.single.description, 'Edited');
    final matched = [entry(id: 'e1', minutes: 90, description: 'Edited')];
    ledger.merge(live: matched, ymd: '2026-09-19', deletedIds: {});
    expect(ledger.overrides, isEmpty);
  });

  test('deleted ids hide live and pending', () {
    final ledger = OptimisticLedger();
    ledger.putCreate(entry(id: 'pending-1'));
    final listed = ledger.merge(
      live: [entry(id: 'e1')],
      ymd: '2026-09-19',
      deletedIds: {'e1', 'pending-1'},
    );
    expect(listed, isEmpty);
  });

  test('a restore hold survives live listing then dropping the row', () {
    final ledger = OptimisticLedger();
    final row = entry(id: 'e1');
    ledger.holdRestore(row);
    List<String> ids(List<TimeEntry> live) => ledger
        .merge(live: live, ymd: '2026-09-19', deletedIds: {})
        .map((e) => e.id)
        .toList();
    // Delete not yet echoed: live still has it. The hold must not drop.
    expect(ids([row]), ['e1']);
    // Delete echoed, restore not yet: only the hold shows it.
    expect(ids(const []), ['e1']);
    ledger.restoreSaved('e1');
    expect(ids(const []), ['e1']);
    // Restore echoed: live takes over and the hold goes.
    expect(ids([row]), ['e1']);
    expect(ledger.restoring, isEmpty);
    expect(ids(const []), isEmpty);
  });

  test('a restore hold survives restoreSaved while live is still stale', () {
    final ledger = OptimisticLedger();
    final row = entry(id: 'e1');
    ledger.holdRestore(row);
    ledger.restoreSaved('e1');
    List<String> ids(List<TimeEntry> live) => ledger
        .merge(live: live, ymd: '2026-09-19', deletedIds: {})
        .map((e) => e.id)
        .toList();
    // Save landed before the delete echo: live still has the old row.
    expect(ids([row]), ['e1']);
    expect(ledger.restoring, isNotEmpty);
    // Delete echo: the hold must keep the last row of the day visible.
    expect(ids(const []), ['e1']);
    expect(ledger.restoring, isNotEmpty);
    // Restore echo: live takes over.
    expect(ids([row]), ['e1']);
    expect(ledger.restoring, isEmpty);
  });

  test('a session delete hides a restore hold', () {
    final ledger = OptimisticLedger()..holdRestore(entry(id: 'e1'));
    expect(
      ledger.merge(live: const [], ymd: '2026-09-19', deletedIds: {'e1'}),
      isEmpty,
    );
  });
}
