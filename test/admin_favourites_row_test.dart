import 'dart:io';
import 'dart:ui' as ui;

import 'package:bearabletimesheet/widgets/admin_favourites.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_card_screenshot_test.dart' show loadTestFonts;
import 'support/harness.dart';

const _ids = ['deel', 'gusto', 'rippling', 'remote', 'oyster', 'papaya'];

Map<String, dynamic> _tool(String id) => {
  'id': id,
  'name': '${id[0].toUpperCase()}${id.substring(1)}',
  'count': 1,
  'affiliate': true,
  'affiliateUrl': 'https://$id.example/r',
  'blurb': 'Payroll and other paperwork, handled elsewhere',
  'linkStatus': 'live',
};

Future<void> _pumpStrip(WidgetTester tester, double width) async {
  tester.view.devicePixelRatio = 1;
  // Tall enough that only the width decides the layout.
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  FunctionsApi.instance = FunctionsApi(
    invoke: (name, data) async => name == 'list_affiliate_favourites'
        ? {
            'tools': [for (final id in _ids) _tool(id)],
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
      child: const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: RepaintBoundary(child: AdminFavouritesStrip()),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

List<Rect> _cards(WidgetTester tester) => [
  for (final id in _ids)
    if (find.byKey(ValueKey('favourite-strip-$id')).evaluate().isNotEmpty)
      tester.getRect(find.byKey(ValueKey('favourite-strip-$id'))),
];

Future<void> _maybeShot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SCREENSHOT_DIR'];
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    return image.toByteData(format: ui.ImageByteFormat.png);
  });
  File('$dir/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

void main() {
  for (final (width, name) in [
    (1280.0, 'admin_affiliates_1280'),
    (720.0, 'admin_affiliates_720'),
    (390.0, 'admin_affiliates_390'),
  ]) {
    testWidgets('${width.toInt()}px: Vote ends the one row of cards', (
      tester,
    ) async {
      await tester.runAsync(loadTestFonts);
      await _pumpStrip(tester, width);
      final cards = _cards(tester);
      final vote = tester.getRect(
        find.byKey(const ValueKey('admin-favourites-recommend')),
      );
      expect(cards, isNotEmpty);
      // One row: every card and Vote share a top and a height.
      for (final c in cards) {
        expect(c.top, closeTo(vote.top, 0.5));
        expect(c.height, kAffiliateItemHeight);
        expect(c.right, lessThanOrEqualTo(vote.left));
      }
      expect(vote.height, kAffiliateItemHeight);
      expect(vote.right, lessThanOrEqualTo(width));
      // Vote is as wide as its label, not stretched.
      expect(vote.width, lessThan(kAffiliateItemWidth));
      expect(tester.takeException(), isNull);
      await _maybeShot(tester, name);
    });
  }

  testWidgets('fewer cards as the page narrows; never a second row', (
    tester,
  ) async {
    final counts = <int>[];
    for (final width in [1280.0, 900.0, 720.0, 520.0, 390.0]) {
      await _pumpStrip(tester, width);
      final cards = _cards(tester);
      counts.add(cards.length);
      final tops = cards.map((c) => c.top).toSet();
      expect(tops.length, 1, reason: 'one row at $width');
      expect(tester.takeException(), isNull);
    }
    expect(counts.first, 5);
    expect(counts.last, 1);
    for (var i = 1; i < counts.length; i++) {
      expect(counts[i], lessThanOrEqualTo(counts[i - 1]));
    }
    expect(counts[2], lessThan(counts.first));
  });

  testWidgets('tiny phone: Vote drops under the one card', (tester) async {
    await _pumpStrip(tester, 220);
    final cards = _cards(tester);
    expect(cards.length, 1);
    final vote = tester.getRect(
      find.byKey(const ValueKey('admin-favourites-recommend')),
    );
    expect(vote.top, greaterThan(cards.single.bottom));
    expect(tester.takeException(), isNull);
  });
}
