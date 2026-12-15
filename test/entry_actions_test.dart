// Regression (19 Oct 2026): after Save in the edit modal the copy icon
// vanished until the write landed, because the tile only drew it when it
// had a callback and the page withheld that callback while saving.
import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';
import 'timesheet_screen_test.dart'
    show pumpTimesheet, tapSave, hoverEntryActions;

class _SlowUpdateRepo extends MemoryRepo {
  _SlowUpdateRepo({super.db});

  final hold = Completer<void>();

  @override
  Future<void> updateEntry(TimeEntry entry) async {
    await hold.future;
    await super.updateEntry(entry);
  }
}

void _expectActions(String id, String when) {
  expect(
    find.byKey(ValueKey('duplicate-$id')),
    findsOneWidget,
    reason: 'copy on $id $when',
  );
  expect(
    find.byKey(ValueKey('delete-$id')),
    findsOneWidget,
    reason: 'delete on $id $when',
  );
}

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(markFirstSignInDone);

  testWidgets('copy and delete stay on every card through an edit save', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final repo = _SlowUpdateRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      repo: repo,
      dayEntries: [
        testEntry(),
        testEntry(id: 'e2', description: 'Kettle governance'),
      ],
    );
    _expectActions('e1', 'before editing');
    _expectActions('e2', 'before editing');

    await tester.tap(find.text('Standup and tickets'));
    await tester.pump();
    await tester.pump(Motion.page);
    await tester.enterText(
      find.byKey(const ValueKey('description')),
      'Edited the minutes',
    );
    await tapSave(tester);
    // Write in flight: icons stay, and a copy tap waits its turn.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      _expectActions('e1', 'while saving, frame $i');
      _expectActions('e2', 'while saving, frame $i');
    }
    repo.hold.complete();
    // Just saved and celebrating: still there, frame by frame.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      _expectActions('e1', 'after save, frame $i');
      _expectActions('e2', 'after save, frame $i');
    }
    expect(repo.updated, contains('Edited the minutes'));
  });

  testWidgets('a double tap on copy makes one copy', (tester) async {
    final db = await seedWorkspace();
    final repo = MemoryRepo(db: db);
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      repo: repo,
      dayEntries: [testEntry()],
    );
    await hoverEntryActions(tester);
    final copy = find.byKey(const ValueKey('duplicate-e1'));
    await tester.tap(copy);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(copy);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.created, ['Standup and tickets']);
    expect(find.text(Copy.undo), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });
}
