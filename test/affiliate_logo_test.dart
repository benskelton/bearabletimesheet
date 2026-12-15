import 'package:bearabletimesheet/domain/affiliate_models.dart';
import 'package:bearabletimesheet/widgets/admin_favourites.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

void main() {
  test('logoUrl is read from the map and defaults to blank', () {
    expect(
      AffiliateTool.fromMap({
        'id': 'deel',
        'name': 'Deel',
        'logoUrl': '/img/affiliates/deel.png',
      }).logoUrl,
      '/img/affiliates/deel.png',
    );
    expect(AffiliateTool.fromMap({'id': 'g', 'name': 'Gusto'}).logoUrl, '');
  });

  testWidgets('blank logo shows the initial', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: AffiliateLogo(name: 'gusto')),
    );
    expect(find.byKey(const ValueKey('affiliate-logo-initial')), findsOne);
    expect(find.text('G'), findsOne);
  });

  testWidgets('a logo URL shows an image of the fixed size', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: AffiliateLogo(
            name: 'Deel',
            logoUrl: '/img/affiliates/deel.png',
          ),
        ),
      ),
    );
    final box = find.byKey(const ValueKey('affiliate-logo-image'));
    expect(box, findsOne);
    expect(tester.getSize(box), const Size(26, 26));
    expect(find.byType(Image), findsOne);
  });

  testWidgets('every footer card shows its blurb, linked or not', (
    tester,
  ) async {
    ensureWideSurface(tester);
    Map<String, dynamic> tool(String id, String name, bool live) => {
      'id': id,
      'name': name,
      'count': 1,
      'affiliate': live,
      'affiliateUrl': live ? 'https://$id.example/r' : '',
      'blurb': '$name blurb',
      'linkStatus': live ? 'live' : 'unknown',
    };
    FunctionsApi.instance = FunctionsApi(
      invoke: (name, data) async => name == 'list_affiliate_favourites'
          ? {
              'tools': [
                tool('deel', 'Deel', true),
                tool('gusto', 'Gusto', false),
              ],
              'stripLimit': 5,
            }
          : <String, dynamic>{},
    );
    addTearDown(
      () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
    );
    final db = FakeFirebaseFirestore();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          repo: MemoryRepo(db: db),
        ),
        child: const MaterialApp(home: Scaffold(body: AdminFavouritesStrip())),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Deel blurb'), findsOne);
    expect(find.text('Gusto blurb'), findsOne);
    FontWeight? weight(String t) =>
        tester.widget<Text>(find.text(t)).style?.fontWeight;
    expect(weight('Gusto'), FontWeight.w400);
    expect(weight('Deel'), isNot(FontWeight.w400));
    expect(
      tester
          .getSize(find.byKey(const ValueKey('favourite-strip-gusto')))
          .height,
      tester.getSize(find.byKey(const ValueKey('favourite-strip-deel'))).height,
    );
  });
}
