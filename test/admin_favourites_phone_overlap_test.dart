import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

const _phones = [Size(375, 812), Size(412, 915)];

Map<String, dynamic> _deel() => {
  'id': 'deel',
  'name': 'Deel',
  'count': 1,
  'affiliate': true,
  'affiliateUrl': 'https://deel.example/r',
  'blurb': 'Payroll and other paperwork, handled elsewhere',
  'linkStatus': 'live',
};

Future<void> _pumpAdmin(WidgetTester tester, Size logical) async {
  tester.view.physicalSize = logical;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  FunctionsApi.instance = FunctionsApi(
    invoke: (name, data) async => name == 'list_affiliate_favourites'
        ? {
            'tools': [_deel()],
            'stripLimit': 5,
          }
        : <String, dynamic>{},
  );
  addTearDown(
    () => FunctionsApi.instance = FunctionsApi(invoke: (n, d) async => {}),
  );
  final db = await seedWorkspace();
  final auth = FakeAuth(user: FakeUser());
  await tester.pumpWidget(
    ProviderScope(
      retry: neverRetry,
      overrides: appOverrides(
        db: db,
        auth: auth,
        repo: MemoryRepo(db: db, members: [testMember()]),
      ),
      child: const MaterialApp(home: Scaffold(body: AdminScreen())),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 24 && target.evaluate().isEmpty; i++) {
    final lists = find.byType(ListView);
    if (lists.evaluate().isEmpty) break;
    await tester.drag(
      lists.first,
      const Offset(0, -280),
      warnIfMissed: false,
    );
    await tester.pump();
  }
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.pump();
}

void _expectNotObscured(WidgetTester tester, Finder content) {
  expect(content, findsOneWidget);
  final contentRect = tester.getRect(content);
  final view =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  expect(
    contentRect.overlaps(view),
    isTrue,
    reason: '$content should be on screen, was $contentRect in $view',
  );
  final strip = find.byKey(const ValueKey('admin-favourites-strip'));
  for (final element in strip.evaluate()) {
    final banner = tester.getRect(find.byWidget(element.widget));
    expect(
      contentRect.overlaps(banner),
      isFalse,
      reason: 'banner $banner covered $content at $contentRect',
    );
  }
}

void main() {
  for (final size in _phones) {
    testWidgets(
      'phone ${size.width.toInt()}x${size.height.toInt()}: Find by email '
      'and report results are not covered by favourites',
      (tester) async {
        await _pumpAdmin(tester, size);

        final email = find.byKey(const ValueKey('people-email-filter'));
        await _reveal(tester, email);
        _expectNotObscured(tester, email);

        await tester.tap(find.text(Copy.reportsTab));
        await tester.pump();
        await tester.pump(Motion.page);
        await tester.pump();

        final results = find.byKey(const ValueKey('report-results'));
        await _reveal(tester, results);
        _expectNotObscured(tester, results);
      },
    );
  }
}
