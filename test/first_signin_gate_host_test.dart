import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/analytics.dart';
import 'package:flutter/gestures.dart';
import 'package:bearabletimesheet/platform/first_signin_gate_store.dart';
import 'package:bearabletimesheet/widgets/first_signin_gate_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

class _FakeAnalytics implements AnalyticsCollection {
  final calls = <bool>[];
  @override
  Future<void> setEnabled(bool enabled) async => calls.add(enabled);

  @override
  Future<void> logAffiliateClick(String toolId) async {}
}

/// The loading scene animates forever, so pump a fixed time instead.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets(
    'done gate enables analytics through the provider and shows child',
    (tester) async {
      firstSignInGateStore = MemoryFirstSignInGateStore()..writeDone('u1');
      final analytics = _FakeAnalytics();
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: [analyticsCollectionProvider.overrideWithValue(analytics)],
          child: const MaterialApp(
            home: FirstSignInGateHost(uid: 'u1', child: Text('inside')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('inside'), findsOneWidget);
      expect(analytics.calls, [true]);
    },
  );

  testWidgets('accepting the gate records done and enables analytics', (
    tester,
  ) async {
    firstSignInGateStore = MemoryFirstSignInGateStore();
    final analytics = _FakeAnalytics();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [analyticsCollectionProvider.overrideWithValue(analytics)],
        child: const MaterialApp(
          home: FirstSignInGateHost(uid: 'u2', child: Text('inside')),
        ),
      ),
    );
    await _settle(tester);
    expect(analytics.calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('first-signin-gate-accept')));
    await _settle(tester);
    expect(find.text('inside'), findsOneWidget);
    expect(analytics.calls, [true]);
    expect(firstSignInGateStore.read('u2'), isNotNull);
  });

  testWidgets(
    'everyone sees the same consent text, with links and bold labels',
    (tester) async {
      firstSignInGateStore = MemoryFirstSignInGateStore();
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: [
            analyticsCollectionProvider.overrideWithValue(_FakeAnalytics()),
          ],
          child: const MaterialApp(
            home: FirstSignInGateHost(uid: 'u3', child: Text('inside')),
          ),
        ),
      );
      await _settle(tester);
      final rich = tester.widget<RichText>(
        find.descendant(
          of: find.byKey(const ValueKey('consent-body')),
          matching: find.byType(RichText),
        ),
      );
      expect(
        rich.text.toPlainText(),
        "Bearable Timesheet is for adults at work. By continuing you confirm "
        "you're 18 or over, accept our Terms and Privacy Policy, and agree to "
        'Google Analytics, which we use for everyone.\n\n'
        "Admins: you'll get the odd email from us about your account and new "
        'features, and now and then an offer you can switch off.\n\n'
        'Workers: we only email you to deliver your invitation, or if something '
        'important like a security issue means we must.',
      );
      final linked = <String>[];
      final bold = <String>[];
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
          linked.add(span.text ?? '');
        }
        if (span is TextSpan && span.style?.fontWeight == FontWeight.bold) {
          bold.add(span.text ?? '');
        }
        return true;
      });
      expect(linked, ['Terms', 'Privacy Policy']);
      expect(bold, ['Admins:', 'Workers:']);
      expect(Copy.termsPath, '/terms');
      expect(Copy.privacyPath, '/privacy');
    },
  );
}
