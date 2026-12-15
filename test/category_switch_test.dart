// Regression (19 Oct 2026): changing the project in the compose form must
// show only the new project's categories, with no frame of the old list.
import 'package:bearabletimesheet/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';
import 'timesheet_screen_test.dart' show pumpTimesheet;

String _category(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const ValueKey('category')))
    .controller!
    .text;

/// Per-project category queries arrive late, as they do over the network;
/// the batched page-load fetch is the only one the form should rely on.
class _SlowCategoriesRepo extends MemoryRepo {
  _SlowCategoriesRepo({super.db, super.projects, super.categories});

  @override
  Stream<List<TaskCategory>> categories(String projectId) => Stream.fromFuture(
    Future.delayed(
      const Duration(seconds: 2),
      () => [
        for (final c in cats)
          if (c.projectId == projectId) c,
      ],
    ),
  );
}

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(markFirstSignInDone);

  testWidgets('project change swaps categories with no stale frame', (
    tester,
  ) async {
    final db = await seedWorkspace();
    final projects = [
      Project(id: 'p1', name: 'Core', active: true),
      Project(id: 'p2', name: 'Internal', active: true),
    ];
    final repo = _SlowCategoriesRepo(
      db: db,
      projects: projects,
      categories: [
        TaskCategory(id: 'c1', projectId: 'p1', name: 'Build', active: true),
        TaskCategory(
          id: 'c2',
          projectId: 'p2',
          name: 'Kettle governance',
          active: true,
        ),
      ],
    );
    await pumpTimesheet(
      tester,
      db: db,
      auth: FakeAuth(user: FakeUser()),
      repo: repo,
      projects: projects,
      member: testMember(role: 'worker', assignedProjectIds: ['p1', 'p2']),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // Categories are already in memory: one batched read for the page.
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('category'))),
    );
    expect(
      container.read(assignedCategoriesByProjectProvider).value?.keys,
      containsAll(['p1', 'p2']),
    );

    await tester.enterText(find.byKey(const ValueKey('project')), 'Core');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    await tester.pump();
    expect(_category(tester), 'Build');

    await tester.enterText(find.byKey(const ValueKey('project')), 'Internal');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    // Every frame from the switch on: never the old project's category.
    for (var i = 0; i < 6; i++) {
      await tester.pump();
      expect(_category(tester), isNot('Build'), reason: 'frame $i');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('category-combobox-p1')),
          matching: find.byType(TextField),
        ),
        findsNothing,
        reason: 'frame $i: p1 combobox still mounted',
      );
    }
    expect(_category(tester), 'Kettle governance');
    await tester.pump(const Duration(seconds: 3));
  });
}
