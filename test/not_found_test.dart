import 'dart:io';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/router.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('unknown SPA path shows the not-found page with a way home', (
    tester,
  ) async {
    final container = ProviderContainer(
      retry: neverRetry,
      overrides: [
        authUserProvider.overrideWith((ref) => Stream<User?>.value(null)),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(goRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    router.go('/nowhere-in-particular');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('not-found')), findsOneWidget);
    expect(find.text(Copy.notFoundTitle), findsOneWidget);
    expect(find.text(Copy.notFoundBody), findsOneWidget);
    expect(find.byKey(const ValueKey('not-found-home')), findsOneWidget);
  });

  test('static error pages use hyphens, not em-dashes', () async {
    for (final f in ['web/404.html', 'web/500.html']) {
      expect(File(f).readAsStringSync(), isNot(contains('\u2014')));
    }
  });
}
