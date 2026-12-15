import 'dart:convert';
import 'dart:io';

import 'package:bearabletimesheet/app_check.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/data/api.dart';
import 'package:bearabletimesheet/sign_in_error.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sign-in errors stay generic', () {
    expect(publicSignInError(Exception('api-key-not-valid')), Copy.error);
    expect(publicSignInError('configuration-not-found'), Copy.error);
    expect(
      publicSignInError(
        'Unable to process request due to missing initial state',
      ),
      Copy.signInInterrupted,
    );
    expect(
      publicError(ApiException('Cannot remove the last tenant admin.')),
      Copy.lastAdmin,
    );
    expect(
      publicError(ApiException('Day total cannot exceed 24 hours.')),
      Copy.dayTooLong,
    );
    expect(
      publicError(ApiException('Tomorrow has not occurred.')),
      Copy.futureDay,
    );
    expect(publicError(ApiException('This day is locked.')), Copy.locked);
    expect(
      publicError(ApiException('The invitation did not settle.')),
      Copy.inviteUnsettled,
    );
    expect(
      publicError(ApiException('They are already of this place.')),
      Copy.alreadyMember,
    );
    expect(
      publicError(ApiException('That invitation already stands.')),
      Copy.alreadyInvited,
    );
    expect(
      publicError(
        ApiException('Member is deactivated. Reactivate them, then invite.'),
      ),
      Copy.reactivateInstead,
    );
    expect(
      publicError(ApiException('description must be at least 3 characters.')),
      Copy.shortDescription,
    );
    expect(
      publicError(ApiException('description must be at most 200 characters.')),
      Copy.longDescription,
    );
    expect(publicError(ApiException('permission-denied')), Copy.error);
  });

  test('paper theme uses bundled families, not Google Fonts', () {
    final theme = paperTheme();
    expect(theme.textTheme.displayMedium?.fontFamily, 'Fraunces');
    expect(theme.textTheme.bodyLarge?.fontFamily, kBodyFontFamily);
    // CanvasKit fetches every listed asset once per family. Each file is
    // listed once, and a "Roboto" family stops the gstatic Roboto download.
    final assets = RegExp(r'- asset: (assets/fonts/\S+)')
        .allMatches(File('pubspec.yaml').readAsStringSync())
        .map((m) => m.group(1))
        .toList();
    expect(assets.toSet().length, assets.length, reason: '$assets');
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('- family: Roboto'),
    );
    expect(File('assets/fonts/Fraunces-Medium.ttf').existsSync(), isTrue);
    expect(File('assets/fonts/SourceSans3-Regular.ttf').existsSync(), isTrue);
    expect(File('assets/fonts/SourceSans3-SemiBold.ttf').existsSync(), isTrue);
  });

  test('hosting sends the production security headers', () {
    final json = jsonDecode(
      File('firebase.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final hosting = json['hosting'] as Map<String, dynamic>;
    final blocks = hosting['headers'] as List<dynamic>;
    final bySource = <String, Map<String, String>>{};
    final headers = <String, String>{};
    for (final block in blocks) {
      final map = Map<String, dynamic>.from(block as Map);
      final source = map['source'] as String;
      final rowHeaders = <String, String>{};
      for (final row in map['headers'] as List) {
        final item = Map<String, dynamic>.from(row as Map);
        rowHeaders[item['key'] as String] = item['value'] as String;
        headers[item['key'] as String] = item['value'] as String;
      }
      bySource[source] = rowHeaders;
    }
    expect(headers['X-Frame-Options'], 'DENY');
    expect(headers['Referrer-Policy'], 'strict-origin-when-cross-origin');
    expect(headers['Strict-Transport-Security'], contains('max-age='));
    expect(headers['Content-Security-Policy'], contains("default-src 'self'"));
    expect(headers['Content-Security-Policy'], contains('frame-ancestors'));
    expect(
      headers['Content-Security-Policy'],
      contains('recaptcha.google.com'),
    );
    expect(
      headers['Content-Security-Policy'],
      contains('https://apis.google.com'),
    );
    expect(
      headers['Content-Security-Policy'],
      contains(
        "script-src 'self' 'unsafe-eval' 'wasm-unsafe-eval' 'unsafe-inline' https://www.gstatic.com https://www.google.com https://apis.google.com https://accounts.google.com https://www.googletagmanager.com blob:",
      ),
    );
    expect(
      headers['Content-Security-Policy'],
      contains('firebaseappcheck.googleapis.com'),
    );
    // Flutter CanvasKit fetches wasm from gstatic; Roboto is fetched as a
    // connect, not only as a font. Without these, the web app stays blank.
    // CanvasKit wasm from gstatic; primary fonts are self-hosted (no fonts.gstatic).
    expect(
      headers['Content-Security-Policy'],
      contains(
        "connect-src 'self' blob: https://www.google-analytics.com https://*.google-analytics.com https://*.analytics.google.com https://www.gstatic.com https://www.google.com",
      ),
    );
    expect(
      headers['Content-Security-Policy'],
      contains("font-src 'self' data:"),
    );
    expect(
      headers['Content-Security-Policy'],
      isNot(contains('fonts.gstatic.com')),
    );
    expect(
      headers['Content-Security-Policy'],
      isNot(contains('fonts.googleapis.com')),
    );
    expect(
      bySource['/index.html']!['Cache-Control'],
      'no-cache, no-store, must-revalidate',
    );
    expect(
      bySource['/']!['Cache-Control'],
      'no-cache, no-store, must-revalidate',
    );
    expect(bySource['/robots.txt']!['Cache-Control'], 'public, max-age=3600');
    expect(bySource['/sitemap.xml']!['Cache-Control'], 'public, max-age=3600');
    expect(
      bySource['/sitemap.xml']!['Content-Type'],
      'application/xml; charset=utf-8',
    );
    // Static marketing/legal HTML; Flutter SPA shell only for /login and /app.
    final rewrites = hosting['rewrites'] as List<dynamic>;
    Map<String, String> rewriteMap = {
      for (final row in rewrites)
        (row as Map)['source'] as String: row['destination'] as String,
    };
    expect(rewriteMap['/privacy'], '/privacy.html');
    expect(rewriteMap['/terms'], '/terms.html');
    expect(rewriteMap['/about'], '/about.html');
    expect(rewriteMap['/login'], '/app.html');
    expect(rewriteMap['/login/**'], '/app.html');
    expect(rewriteMap['/app'], '/app.html');
    expect(rewriteMap['/app/**'], '/app.html');
    expect(rewriteMap.containsKey('**'), isFalse);
    expect(
      bySource['/app.html']!['Cache-Control'],
      'no-cache, no-store, must-revalidate',
    );
    expect(
      bySource['/privacy.html']!['Cache-Control'],
      'no-cache, no-store, must-revalidate',
    );
  });

  test('Flutter web uses path URL strategy (not hash /login#/login)', () {
    final mainSrc = File('lib/main.dart').readAsStringSync();
    expect(mainSrc, contains('usePathUrlStrategy'));
    expect(mainSrc, contains("package:flutter_web_plugins/url_strategy.dart"));
    final routerSrc = File('lib/router.dart').readAsStringSync();
    expect(routerSrc, contains('spaInitialLocation'));
    expect(routerSrc, isNot(contains("initialLocation: AppRoutes.login,")));
  });

  test('static marketing home is crawlable without Flutter', () {
    final html = File('web/home.html').readAsStringSync();
    expect(html, contains('https://bearabletimesheet.com/'));
    expect(html, contains('<title>Bearable Timesheet'));
    expect(html, contains('name="description"'));
    expect(html, contains('property="og:title"'));
    expect(html, contains('property="og:description"'));
    expect(html, contains('property="og:image"'));
    expect(html, contains('name="twitter:card"'));
    expect(html, contains('rel="canonical"'));
    expect(html, contains('name="theme-color" content="#F3EEE4"'));
    expect(html, contains('application/ld+json'));
    expect(html, contains('SoftwareApplication'));
    expect(html, contains('No seats to buy.'));
    expect(html, contains('you have better things to do.'));
    expect(html, contains('Less time on timesheets. More time for work.'));
    expect(html, contains('Workers see no adverts.'));
    expect(html, isNot(contains('id="marketing-absent-card"')));
    expect(html, isNot(contains(r'$0.50')));
    expect(html, isNot(contains('per capita')));
    expect(html, isNot(contains('aggregateRating')));
    expect(html, contains('href="/login"'));
    expect(html, contains('Get Started, Free'));
    expect(html, contains('id="copy-home-link"'));
    expect(html, contains('Share to the Boss'));
    expect(html, contains('Link copied.'));
    expect(html, contains("writeText(url)"));
    expect(
      html,
      contains('Make the form less onerous and the picture gets oddly honest.'),
    );
    expect(html, contains('id="marketing-managers-note"'));
    expect(html, isNot(contains('flutter_bootstrap.js')));
    expect(html, isNot(contains('Sign in. It barely hurts.')));
    expect(html, isNot(contains('\u2014')));
    expect(File('web/site.css').readAsStringSync(), contains('#F3EEE4'));

    final shell = File('web/index.html').readAsStringSync();
    expect(shell, contains('flutter_bootstrap.js'));
    expect(shell, contains('name="robots" content="noindex, nofollow"'));
    expect(shell, isNot(contains('application/ld+json')));

    expect(File('web/robots.txt').readAsStringSync(), contains('Allow: /'));
    expect(
      File('web/robots.txt').readAsStringSync(),
      contains('Allow: /login'),
    );
    expect(
      File('web/robots.txt').readAsStringSync(),
      contains('Disallow: /app'),
    );
    final robots = File('web/robots.txt').readAsStringSync();
    expect(robots, contains('Disallow: /privacy'));
    expect(robots, contains('Disallow: /terms'));
    expect(robots, contains('Disallow: /about'));
    expect(
      robots,
      contains('Sitemap: https://bearabletimesheet.com/sitemap.xml'),
    );
    final sitemap = File('web/sitemap.xml').readAsStringSync();
    expect(sitemap, contains('https://bearabletimesheet.com/'));
    expect(sitemap, contains('https://bearabletimesheet.com/login'));
    expect(sitemap, isNot(contains('/app')));
    expect(sitemap, isNot(contains('/privacy')));
    expect(sitemap, isNot(contains('/terms')));
    expect(sitemap, isNot(contains('/about')));
  });

  test('privacy and terms omit personal names and disclose Analytics', () {
    final privacy = File('web/privacy.html').readAsStringSync();
    final about = File('web/about.html').readAsStringSync();
    final terms = File('web/terms.html').readAsStringSync();
    for (final page in [privacy, terms, about]) {
      expect(page, isNot(contains('Benjamin')));
      expect(page, isNot(contains('Skelton')));
      expect(page, contains('Aethos Solutions LLC'));
      expect(page, isNot(contains('Operated by Bearable Timesheet')));
    }
    expect(privacy, contains('Google Analytics'));
    expect(privacy, contains('first-sign-in step'));
    expect(privacy, contains('18 or older'));
    expect(privacy, contains('We do not sell'));
    expect(privacy, contains('Legal bases'));
    expect(privacy, contains('us-central1'));
    expect(privacy, contains('controller'));
    expect(privacy, contains('processor'));
    expect(privacy, isNot(contains('anonymous')));
    expect(privacy, contains('your local data protection authority'));
    expect(privacy, isNot(contains('Philippin')));
    expect(privacy, contains('<h2>Email</h2>'));
    expect(privacy, contains('every one has an unsubscribe link'));
    expect(
      privacy,
      contains('Workers get an email only to deliver their invitation'),
    );
    expect(privacy, contains("never for anyone else's marketing"));
    expect(privacy, isNot(contains('\u2014')));
    expect(privacy, isNot(contains('behavioural analytics store')));
    expect(privacy, contains('name="robots" content="noindex, nofollow"'));
    expect(terms, contains('name="robots" content="noindex, nofollow"'));
    expect(about, contains('name="robots" content="noindex, nofollow"'));
    expect(about, contains('Aethos Solutions LLC'));
    expect(about, contains('had simply had enough of painful timesheets.'));
    expect(about, contains('<h2>Open-source licences</h2>'));
    expect(about, contains('SIL Open Font License 1.1'));
    expect(about, contains('href="/fonts/OFL.txt"'));
    expect(about, contains('href="/assets/NOTICES"'));
    expect(File('web/fonts/OFL.txt').existsSync(), isTrue);
    expect(terms, contains('Bearable Timesheet'));
    expect(terms, contains(r'ONE HUNDRED US DOLLARS (US$100)'));
    expect(terms, isNot(contains('POUNDS STERLING')));
    expect(terms, contains("at least 30 days' notice"));
    expect(terms, contains('Who you can claim against'));
    expect(terms, contains('free for ordinary workspace use'));
    expect(terms, isNot(contains('Paid features')));
    expect(privacy, isNot(contains('\u2014')));
    expect(terms, isNot(contains('\u2014')));
    expect(about, isNot(contains('\u2014')));
    expect(
      File('lib/firebase_options.dart').readAsStringSync(),
      contains("measurementId: 'G-BWT0KY2GQJ'"),
    );
    expect(
      File('deploy.sh').readAsStringSync(),
      contains('prepare_hosting.sh'),
    );
    expect(File('tool/prepare_hosting.sh').existsSync(), isTrue);
  });

  test('production deploy bakes in the App Check site key', () {
    final readme = File('README.md').readAsStringSync();
    expect(readme, contains('./deploy.sh'));
    expect(readme, isNot(contains('firebase deploy\n```')));
    final deploy = File('deploy.sh').readAsStringSync();
    expect(deploy, contains('APP_CHECK_RECAPTCHA_SITE_KEY'));
    expect(deploy, contains('https://bearabletimesheet.com'));
    expect(File('tool/app_check_recaptcha_site_key').existsSync(), isTrue);
    expect(
      File('tool/app_check_recaptcha_site_key').readAsStringSync().trim(),
      isNotEmpty,
    );
  });

  test('App Check is required outside the emulator', () {
    expect(
      shouldActivateAppCheck(emulators: true, recaptchaSiteKey: ''),
      isFalse,
    );
    expect(
      shouldActivateAppCheck(emulators: false, recaptchaSiteKey: 'site'),
      isTrue,
    );
    requireAppCheckKey(emulators: true, recaptchaSiteKey: '');
    expect(
      () => requireAppCheckKey(emulators: false, recaptchaSiteKey: ''),
      throwsStateError,
    );
  });

  test('account callables are wired', () async {
    String? last;
    final api = FunctionsApi(
      invoke: (name, data) async {
        last = name;
        return {'ok': true};
      },
    );
    await api.inviteMember(
      tenantId: 't1',
      email: 'new@paper.test',
      role: 'worker',
      assignedProjectIds: const [],
    );
    expect(last, 'invite_member');
    await api.recordSupportAccess(tenantId: 't1');
    expect(last, 'record_support_access');
    await api.leaveWorkspace(tenantId: 't1');
    expect(last, 'leave_workspace');
    await api.deleteAccount();
    expect(last, 'delete_account');
    await api.deleteEntry(tenantId: 't1', entryId: 'e1');
    expect(last, 'delete_entry');
  });

  test('leave and delete copy stays plain on the buttons', () {
    expect(Copy.signOut, 'Sign Out');
    expect(Copy.leaveWorkspace, 'Leave Workspace');
    expect(Copy.deleteAccount, 'Delete Account');
    expect(Copy.cancel, 'Cancel');
    expect(Copy.confirm, 'Confirm');
  });
}
