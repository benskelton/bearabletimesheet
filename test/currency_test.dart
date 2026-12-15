import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/currency.dart';
import 'package:bearabletimesheet/domain/reports.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/onboarding_screen.dart';
import 'package:bearabletimesheet/widgets/currency_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

Future<void> pickCurrency(WidgetTester tester, Key key, String code) async {
  await tester.tap(find.byKey(key));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  final label = currencyLabel(currencyFor(code)!);
  await tester.tap(find.text(label).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  tzdata.initializeTimeZones();

  group('currency formatting', () {
    test('code to symbol', () {
      expect(currencySymbol('USD'), r'$');
      expect(currencySymbol('GBP'), '£');
      expect(currencySymbol('EUR'), '€');
      expect(currencySymbol('PHP'), '₱');
      expect(currencySymbol('AUD'), r'A$');
      expect(currencySymbol('CAD'), r'C$');
      expect(currencySymbol('SGD'), r'S$');
      expect(currencySymbol('JPY'), '¥');
      expect(currencySymbol('INR'), '₹');
      // Well-formed but unlisted: the code stands in.
      expect(currencySymbol('XAF'), 'XAF');
      expect(currencySymbol(null), isNull);
      expect(currencySymbol('usd'), isNull);
      expect(currencySymbol('USDX'), isNull);
    });

    test('codes in the list are unique and well formed', () {
      final codes = kCurrencies.map((c) => c.code).toList();
      expect(codes.toSet().length, codes.length);
      expect(codes.every(isCurrencyCode), isTrue);
      expect(codes.take(9), [
        'USD',
        'GBP',
        'EUR',
        'PHP',
        'AUD',
        'CAD',
        'SGD',
        'JPY',
        'INR',
      ]);
    });

    test('money and rates carry the symbol', () {
      expect(formatMoneyIn(123450, r'$'), r'$1,234.50');
      expect(formatMoneyIn(-500, '£'), '-£5.00');
      expect(formatMoneyIn(1200, 'CHF'), 'CHF 12.00');
      expect(formatMoneyIn(123450, null), '1,234.50');
      expect(formatMoneyIn(-5, null), '-0.05');
      expect(formatRateIn(9500, r'$'), r'$95');
      expect(formatRateIn(9550, '₱'), '₱95.50');
      expect(formatRateIn(9500, null), '95');
    });

    test('rate labels', () {
      expect(Copy.payRateIn(r'$'), r'Pay rate $/h');
      expect(Copy.billingRateIn(r'$'), r'Billing rate $/h');
      expect(Copy.payRateIn('£'), 'Pay rate £/h');
      expect(Copy.payRateIn(null), 'Pay rate / h');
      expect(Copy.billingRateIn(null), 'Billing rate / h');
      expect(currencyLabel(currencyFor('USD')!), r'USD $ · US dollar');
      expect(currencyLabel(currencyFor('CHF')!), 'CHF · Swiss franc');
    });

    test('CSV headers carry the code, numbers stay plain', () {
      expect(moneyHeaders(), ['billing_amount', 'pay_amount']);
      expect(moneyHeaders('USD'), ['billing_amount_usd', 'pay_amount_usd']);
      final csv = totalsCsv('worker', [
        (
          label: 'ada@paper.test',
          minutes: 60,
          amounts: (bill: 8000, pay: 3000),
          billable: null,
        ),
      ], currency: 'GBP');
      expect(
        csv,
        'worker,hours,billing_amount_gbp,pay_amount_gbp\n'
        'ada@paper.test,1.00,80.00,30.00\n',
      );
    });

    test('branding reads only a well-formed currency', () {
      expect(WorkspaceBranding.fromMap({'currency': 'PHP'}).currency, 'PHP');
      expect(WorkspaceBranding.fromMap({'currency': 'php'}).currency, isNull);
      expect(WorkspaceBranding.fromMap({'currency': 840}).currency, isNull);
      expect(WorkspaceBranding.fromMap({}).currency, isNull);
    });
  });

  group('workspace creation', () {
    setUp(() {
      installRecordingApi();
      markFirstSignInDone();
    });

    testWidgets('cannot create a workspace without a currency', (tester) async {
      ensureWideSurface(tester);
      final db = await seedWorkspace();
      final recording = RecordingApi();
      installRecordingApi(recording);
      await tester.pumpWidget(
        wrapApp(
          db: db,
          auth: FakeAuth(user: FakeUser()),
          profile: testProfile(platformAdmin: false, memberships: const []),
          child: const OnboardingScreen(),
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('workspace-name')),
        'Paper',
      );
      await tester.tap(find.byKey(const ValueKey('create-workspace')));
      await tester.pump();
      expect(find.text(Copy.currencyMissing), findsOneWidget);
      expect(recording.calls['create_workspace'], isNull);

      await pickCurrency(tester, const ValueKey('workspace-currency'), 'PHP');
      await tester.tap(find.byKey(const ValueKey('create-workspace')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(recording.calls['create_workspace'], hasLength(1));
      expect(recording.calls['create_workspace']!.single!['currency'], 'PHP');
      expect(recording.calls['create_workspace']!.single!['name'], 'Paper');
    });
  });

  group('admin', () {
    Future<void> pumpAdmin(
      WidgetTester tester,
      FakeFirebaseFirestore db,
    ) async {
      ensureWideSurface(tester);
      await tester.pumpWidget(
        ProviderScope(
          retry: neverRetry,
          overrides: appOverrides(
            db: db,
            auth: FakeAuth(user: FakeUser()),
            repo: MemoryRepo(db: db, members: [testMember()]),
          ),
          child: const MaterialApp(home: Scaffold(body: AdminScreen())),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();
    }

    testWidgets('older workspace: one-time card, confirm, then gone', (
      tester,
    ) async {
      installRecordingApi();
      final db = await seedWorkspace();
      await pumpAdmin(tester, db);
      expect(find.byKey(const ValueKey('currency-needed')), findsOneWidget);
      expect(find.text(Copy.currencyNeededTitle), findsOneWidget);
      expect(find.text(Copy.currencyNeededBody), findsOneWidget);
      expect(find.text('Pay rate / h'), findsWidgets);

      // Save without a pick says what is missing and writes nothing.
      await tester.tap(find.byKey(const ValueKey('workspace-currency-save')));
      await tester.pump();
      expect(find.text(Copy.currencyMissing), findsOneWidget);
      expect((await db.doc('tenants/t1').get()).data()!['currency'], isNull);

      await pickCurrency(
        tester,
        const ValueKey('workspace-currency-picker'),
        'USD',
      );

      // Cancelling the confirm writes nothing and keeps the card.
      await tester.tap(find.byKey(const ValueKey('workspace-currency-save')));
      await tester.pumpAndSettle();
      final confirmText = Copy.currencyConfirm(
        currencyLabel(currencyFor('USD')!),
      );
      expect(find.text(confirmText), findsOneWidget);
      await tester.tap(find.text(Copy.cancel));
      await tester.pumpAndSettle();
      expect((await db.doc('tenants/t1').get()).data()!['currency'], isNull);
      expect(find.byKey(const ValueKey('currency-needed')), findsOneWidget);

      // Confirming sets it, and the card goes for good.
      await tester.tap(find.byKey(const ValueKey('workspace-currency-save')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('workspace-currency-confirm')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();
      expect((await db.doc('tenants/t1').get()).data()!['currency'], 'USD');
      expect(find.byKey(const ValueKey('currency-needed')), findsNothing);
      expect(
        find.byKey(const ValueKey('workspace-currency-save')),
        findsNothing,
      );
      expect(find.byType(CurrencyPicker), findsNothing);
      expect(find.text(r'Pay rate $/h'), findsWidgets);
      expect(find.text(r'Billing rate $/h'), findsWidgets);
      expect(find.text('Pay rate / h'), findsNothing);
    });

    testWidgets('workspace with a currency: no way to change it', (
      tester,
    ) async {
      installRecordingApi();
      final db = await seedWorkspace();
      await db.doc('tenants/t1').update({'currency': 'GBP'});
      await pumpAdmin(tester, db);
      expect(find.byKey(const ValueKey('currency-needed')), findsNothing);
      expect(
        find.byKey(const ValueKey('workspace-currency-save')),
        findsNothing,
      );
      expect(find.byType(CurrencyPicker), findsNothing);
      expect(find.text(Copy.currency), findsNothing);
      expect(find.text('Pay rate £/h'), findsWidgets);
      expect(find.text('Billing rate £/h'), findsWidgets);
    });
  });
}
