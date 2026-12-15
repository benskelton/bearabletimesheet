import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/partner_affiliates.dart';
import 'package:bearabletimesheet/screens/admin_screen.dart';
import 'package:bearabletimesheet/screens/timesheet_screen.dart';
import 'package:bearabletimesheet/widgets/admin_favourites.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  tzdata.initializeTimeZones();

  group('partnerstackReferralUri', () {
    test('adds PartnerStack sid query', () {
      final uri = partnerstackReferralUri(
        'https://rippling.grsm.io/partnerKey',
        sid: 'admin-footer',
      );
      expect(uri.scheme, 'https');
      expect(uri.host, 'rippling.grsm.io');
      expect(uri.queryParameters['sid'], 'admin-footer');
    });

    test('preserves existing query and sets sid', () {
      final uri = partnerstackReferralUri(
        'https://example.grsm.io/x?foo=1',
        sid: 'reports',
      );
      expect(uri.queryParameters['foo'], '1');
      expect(uri.queryParameters['sid'], 'reports');
    });

    test('skips empty sid', () {
      final uri = partnerstackReferralUri('https://www.deel.com/', sid: '  ');
      expect(uri.queryParameters.containsKey('sid'), isFalse);
    });
  });

  group('isPartnerAffiliateUrl', () {
    test('allows partner and PartnerStack hosts', () {
      expect(isPartnerAffiliateUrl('https://www.rippling.com/'), isTrue);
      expect(isPartnerAffiliateUrl('https://www.deel.com/pricing'), isTrue);
      expect(isPartnerAffiliateUrl('https://rippling.grsm.io/abc'), isTrue);
      expect(isHttpsAffiliateUrl('https://www.gusto.com/'), isTrue);
    });

    test('rejects non-https and unknown hosts', () {
      expect(isPartnerAffiliateUrl('http://www.rippling.com/'), isFalse);
      expect(isPartnerAffiliateUrl('https://evil.example/'), isFalse);
      expect(isPartnerAffiliateUrl('not a url'), isFalse);
    });
  });

  testWidgets('AdminScreen shows favourites strip; Timesheet does not', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = FakeFirebaseFirestore();
    final auth = FakeAuth(user: FakeUser());
    final repo = MemoryRepo(db: db);
    installRecordingApi();

    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth, repo: repo),
        child: const MaterialApp(home: Scaffold(body: AdminScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byKey(const ValueKey('admin-favourites-strip')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('favourite-strip-deel')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('favourite-strip-rippling')),
      findsOneWidget,
    );
    expect(find.text(Copy.adminFavouritesTitle), findsOneWidget);
    expect(find.text('Deel'), findsWidgets);
    expect(find.text(Copy.adminFavouritesRecommend), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: appOverrides(db: db, auth: auth, repo: repo),
        child: const MaterialApp(home: Scaffold(body: TimesheetScreen())),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byType(AdminFavouritesStrip), findsNothing);
    expect(find.byKey(const ValueKey('admin-favourites-strip')), findsNothing);
  });
}
