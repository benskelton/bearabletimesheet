import 'dart:async';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/widgets/admin_favourites.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

Map<String, dynamic> _tool(String id, String name, int count) => {
  'id': id,
  'name': name,
  'count': count,
  'recommendedByMe': false,
  'affiliate': false,
  'affiliateUrl': '',
  'blurb': '',
  'linkStatus': 'unknown',
};

void main() {
  Future<({List<Completer<Map<String, dynamic>>> votes})> pump(
    WidgetTester tester,
  ) async {
    ensureWideSurface(tester);
    final votes = <Completer<Map<String, dynamic>>>[];
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) {
        if (name == 'recommend_favourite') {
          final c = Completer<Map<String, dynamic>>();
          votes.add(c);
          return c.future;
        }
        if (name == 'list_affiliate_favourites') {
          return Future.value({
            'tools': [_tool('deel', 'Deel', 3), _tool('gusto', 'Gusto', 2)],
            'stripLimit': 5,
          });
        }
        return Future.value(<String, dynamic>{});
      },
    );
    addTearDown(() {
      FunctionsApi.instance = FunctionsApi(invoke: (name, data) async => {});
    });
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: auth,
          repo: MemoryRepo(db: db),
        ),
        child: const MaterialApp(home: Scaffold(body: AdminFavouritesStrip())),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('admin-favourites-recommend')));
    await tester.pumpAndSettle();
    return (votes: votes);
  }

  Finder tick(String id) => find.descendant(
    of: find.byKey(ValueKey('favourite-row-$id')),
    matching: find.byIcon(Icons.check_circle),
  );

  testWidgets('a vote shows at once, re-ranks, and holds off a second tap', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('favourite-row-gusto')));
    await tester.pump();
    expect(tick('gusto'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('favourite-row-gusto')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    // Gusto 3 now ties Deel 3; names break the tie, Deel first.
    await tester.tap(find.byKey(const ValueKey('favourite-row-deel')));
    await tester.pump();
    expect(h.votes, hasLength(1), reason: 'no second call while one is out');
    h.votes.single.complete({'recommended': true});
    await tester.pump();
    expect(tick('gusto'), findsOneWidget);
  });

  testWidgets('a failed vote rolls back with a toast', (tester) async {
    final h = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('favourite-row-gusto')));
    await tester.pump();
    expect(tick('gusto'), findsOneWidget);
    h.votes.single.completeError(Exception('nope'));
    await tester.pump();
    await tester.pump();
    expect(tick('gusto'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('favourite-row-gusto')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(find.text(Copy.adminFavouritesVoteFailed), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });
}
