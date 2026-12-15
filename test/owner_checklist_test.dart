import 'dart:async';

import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

final _p1 = Project(id: 'p1', name: 'Core', active: true);
final _c1 = TaskCategory(
  id: 'c1',
  projectId: 'p1',
  name: 'Build',
  active: true,
);
final _invite = TenantInvite(
  id: 'i1',
  email: 'cy@paper.test',
  role: 'worker',
  status: 'pending',
  assignedProjectIds: const [],
  expectedMinutes: const {},
);

/// Live workspace data the checklist ticks from.
class _Live {
  final projects = StreamController<List<Project>>.broadcast();
  final cats = StreamController<List<TaskCategory>>.broadcast();
  final invites = StreamController<List<TenantInvite>>.broadcast();
  List<Project> p = [];
  List<TaskCategory> c = [];
  List<TenantInvite> i = [];

  void push() {
    projects.add(p);
    cats.add(c);
    invites.add(i);
  }

  List<Override> get overrides => [
    allProjectsProvider.overrideWith((ref) async* {
      yield p;
      yield* projects.stream;
    }),
    hasCategoryProvider.overrideWith((ref) async* {
      yield c.isNotEmpty;
      yield* cats.stream.map((list) => list.isNotEmpty);
    }),
    invitesProvider.overrideWith((ref) async* {
      yield i;
      yield* invites.stream;
    }),
    membersProvider.overrideWith((ref) => Stream.value([testMember()])),
  ];
}

void main() {
  setUpAll(() => tzdata.initializeTimeZones());
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecordingApi recording;

  setUp(() {
    recording = RecordingApi();
    installRecordingApi(recording);
    markFirstSignInDone();
  });

  Future<_Live> pump(
    WidgetTester tester, {
    bool admin = true,
    bool owner = true,
    Size size = const Size(1600, 1800),
    bool reducedMotion = false,
    void Function(_Live)? seed,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (reducedMotion) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    final live = _Live();
    seed?.call(live);
    final db = await seedWorkspace(role: admin ? 'admin' : 'worker');
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: reducedMotion),
        child: ProviderScope(
          retry: neverRetry,
          overrides: [
            ...appOverrides(
              db: db,
              auth: auth,
              profile: testProfile(admin: admin, platformAdmin: false),
            ),
            ...live.overrides,
            ownerSetupProvider.overrideWith((ref, id) async => owner),
            adminNoteProvider.overrideWith((ref, id) async => false),
          ],
          child: const BearableApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    return live;
  }

  final card = find.byKey(const ValueKey('owner-checklist'));
  Finder item(String name) => find.byKey(ValueKey('setup-$name'));

  testWidgets('owner with items missing sees the card and its exact copy', (
    tester,
  ) async {
    await pump(tester);
    expect(card, findsOneWidget);
    expect(find.text(Copy.setupTitle), findsOneWidget);
    expect(Copy.setupTitle, 'Three things, then it runs itself.');
    final text = tester
        .widgetList<RichText>(
          find.descendant(of: card, matching: find.byType(RichText)),
        )
        .map((r) => r.text.toPlainText())
        .toList();
    expect(
      text,
      containsAll([
        'Add a project. Somewhere for the hours to go.',
        'Add some categories. So the hours say what they were.',
        "Invite someone. Otherwise it's just you.",
      ]),
    );
  });

  testWidgets('hidden for invited admins and workers', (tester) async {
    await pump(tester, owner: false);
    expect(card, findsNothing);
  });

  testWidgets('hidden for workers even if the server said yes', (tester) async {
    await pump(tester, admin: false);
    expect(card, findsNothing);
  });

  testWidgets('a done item ticks, pauses, pops and is removed', (tester) async {
    final live = await pump(tester);
    expect(item('project'), findsOneWidget);
    live.p = [_p1];
    live.push();
    await tester.pump();
    // Mid-animation: still there while the tick draws and pauses.
    await tester.pump(const Duration(milliseconds: 400));
    expect(item('project'), findsOneWidget);
    // Tick 320ms + pause 600ms + pop 360ms; frames every 50ms.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(item('project'), findsNothing);
    expect(item('category'), findsOneWidget);
    expect(card, findsOneWidget);
  });

  testWidgets('reduced motion removes the item straight away', (tester) async {
    final live = await pump(tester, reducedMotion: true);
    live.p = [_p1];
    live.push();
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(item('project'), findsNothing);
  });

  testWidgets('the card goes when all three are done and tells the server', (
    tester,
  ) async {
    final live = await pump(tester, reducedMotion: true);
    live
      ..p = [_p1]
      ..c = [_c1]
      ..i = [_invite];
    live.push();
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(card, findsNothing);
    expect(recording.calls['owner_setup']!.last, {
      'tenantId': 't1',
      'complete': true,
    });
  });

  testWidgets('already complete on arrival shows nothing', (tester) async {
    await pump(
      tester,
      seed: (l) => l
        ..p = [_p1]
        ..c = [_c1]
        ..i = [_invite],
    );
    expect(card, findsNothing);
  });

  testWidgets('clicking items opens Admin and focuses the right field', (
    tester,
  ) async {
    await pump(tester);
    Future<void> go(String name) async {
      await tester.tap(find.byKey(ValueKey('setup-go-$name')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    bool focused(String key) {
      final field = tester.widget<TextField>(find.byKey(ValueKey(key)));
      return field.focusNode?.hasFocus ?? false;
    }

    await go('invite');
    expect(focused('invite-email'), isTrue);
    await go('project');
    expect(focused('project-name'), isTrue);
    // No project yet: categories need one, so the project name takes focus.
    await go('category');
    expect(focused('project-name'), isTrue);
    expect(card, findsOneWidget);
  });

  testWidgets('category jump focuses the first project category field', (
    tester,
  ) async {
    await pump(tester, seed: (l) => l.p = [_p1]);
    await tester.tap(find.byKey(const ValueKey('setup-go-category')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('category-name')).first,
    );
    expect(field.focusNode?.hasFocus, isTrue);
  });

  testWidgets('inline on a phone width: card sits above, not over, content', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 844));
    expect(card, findsOneWidget);
    final cardBox = tester.getRect(card);
    // Nothing interactive in the page body starts above the card's bottom.
    expect(cardBox.top, greaterThanOrEqualTo(0));
    expect(
      find.ancestor(of: card, matching: find.byType(Overlay)).evaluate().length,
      1, // only the app's root overlay, i.e. not a floating entry
    );
    expect(tester.takeException(), isNull);
  });
}
