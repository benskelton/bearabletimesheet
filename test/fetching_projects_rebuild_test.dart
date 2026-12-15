import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/timesheet_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  tzdata.initializeTimeZones();

  testWidgets(
    'fetching projects clears when the list arrives without changing day',
    (tester) async {
      ensureWideSurface(tester);
      installRecordingApi();
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final projects = StreamController<List<Project>>();
      addTearDown(projects.close);
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: appOverrides(
            db: db,
            auth: auth,
            extra: [
              assignedProjectsProvider.overrideWith((ref) => projects.stream),
            ],
          ),
          child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
        ),
      );
      await tester.pump();
      expect(find.text(Copy.fetchingProjects), findsOneWidget);

      projects.add([Project(id: 'p1', name: 'Core', active: true)]);
      await tester.pump();
      await tester.pump();

      expect(find.text(Copy.fetchingProjects), findsNothing);
      expect(find.text(Copy.project), findsWidgets);
    },
  );

  testWidgets(
    'a project fetch error keeps fetching and does not claim none assigned',
    (tester) async {
      ensureWideSurface(tester);
      installRecordingApi();
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: appOverrides(
            db: db,
            auth: auth,
            extra: [
              assignedProjectsProvider.overrideWith(
                (ref) => Stream<List<Project>>.error(Exception('offline')),
              ),
            ],
          ),
          child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
        ),
      );
      await tester.pump();
      expect(find.text(Copy.fetchingProjects), findsOneWidget);
      expect(find.text(Copy.noProjects), findsNothing);
      expect(find.text(Copy.error), findsNothing);
    },
  );

  testWidgets('an authoritative empty project list may say none assigned', (
    tester,
  ) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          extra: [
            assignedProjectsProvider.overrideWith(
              (ref) => Stream<List<Project>>.value(const []),
            ),
          ],
        ),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    expect(find.text(Copy.fetchingProjects), findsNothing);
    expect(find.text(Copy.noProjects), findsWidgets);
  });

  testWidgets(
    'category list does not claim empty while the batch is still loading',
    (tester) async {
      ensureWideSurface(tester);
      installRecordingApi();
      final db = await seedWorkspace();
      final auth = FakeAuth(user: FakeUser());
      final pending = Completer<Map<String, List<TaskCategory>>>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete({});
      });
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: appOverrides(
            db: db,
            auth: auth,
            extra: [
              assignedCategoriesByProjectProvider.overrideWith(
                (ref) => pending.future,
              ),
            ],
          ),
          child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('category')));
      await tester.pump();
      expect(find.text(Copy.noCategories), findsNothing);
    },
  );

  testWidgets('category list does not claim empty when the batch failed', (
    tester,
  ) async {
    ensureWideSurface(tester);
    installRecordingApi();
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          extra: [
            assignedCategoriesByProjectProvider.overrideWith(
              (ref) => Future<Map<String, List<TaskCategory>>>.error(
                Exception('offline'),
              ),
            ),
          ],
        ),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('category')));
    await tester.pump();
    expect(find.text(Copy.noCategories), findsNothing);
  });
}
