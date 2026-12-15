import 'dart:convert';

import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/email_link.dart';
import 'package:bearabletimesheet/domain/workspace_select.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/theme.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'support/harness.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => rememberBootWorkspaceSlug(null));

  test('spots a returned sign-in link and nothing else', () {
    expect(
      looksLikeEmailSignInLink(
        Uri.parse('https://x.test/login?mode=signIn&oobCode=abc&apiKey=k'),
      ),
      isTrue,
    );
    expect(
      looksLikeEmailSignInLink(Uri.parse('https://x.test/login')),
      isFalse,
    );
    expect(
      looksLikeEmailSignInLink(Uri.parse('https://x.test/login?mode=signIn')),
      isFalse,
    );
    expect(
      looksLikeEmailSignInLink(
        Uri.parse('https://x.test/login?mode=resetPassword&oobCode=a'),
      ),
      isFalse,
    );
  });

  test('continue URL is origin + /login and keeps the invite workspace', () {
    expect(
      emailLinkContinueUrl(Uri.parse('https://x.test/login?foo=1')),
      'https://x.test/login',
    );
    expect(
      emailLinkContinueUrl(
        Uri.parse('http://localhost:5000/login?workspace=jr'),
      ),
      'http://localhost:5000/login?workspace=jr',
    );
    // Slug captured at boot survives a router that stripped the query.
    rememberBootWorkspaceSlug('kettle');
    expect(
      emailLinkContinueUrl(Uri.parse('https://x.test/login')),
      'https://x.test/login?workspace=kettle',
    );
  });

  test('plausible emails', () {
    expect(plausibleEmail('ben@example.com'), isTrue);
    expect(plausibleEmail(' ben@example.co.uk '), isTrue);
    for (final bad in [
      '',
      'ben',
      '@x.com',
      'ben@x',
      'a@b@c.com',
      'b n@x.com',
      'ben@x.',
    ]) {
      expect(plausibleEmail(bad), isFalse, reason: bad);
    }
  });

  test('pending Google credential round-trips and expires', () {
    final now = DateTime(2026, 10, 14, 12);
    final raw = PendingGoogle(
      idToken: 'id',
      accessToken: 'at',
      expires: now.add(PendingGoogle.lifetime),
    ).encode();
    final back = PendingGoogle.decode(raw, now)!;
    expect(back.idToken, 'id');
    expect(back.accessToken, 'at');
    expect(
      PendingGoogle.decode(raw, now.add(const Duration(hours: 2))),
      isNull,
    );
    expect(PendingGoogle.decode('not json', now), isNull);
    expect(PendingGoogle.decode(null, now), isNull);
    final empty = PendingGoogle(expires: now.add(PendingGoogle.lifetime))
        .encode();
    expect(PendingGoogle.decode(empty, now), isNull);
  });

  test('pending Google accepts a JSON number expires, not only int', () {
    final now = DateTime(2026, 10, 14, 12);
    final ms = now.add(PendingGoogle.lifetime).millisecondsSinceEpoch;
    final raw = jsonEncode({
      'idToken': 'id',
      'accessToken': 'at',
      'expires': ms.toDouble(),
    });
    expect(PendingGoogle.decode(raw, now)?.idToken, 'id');
    expect(
      PendingGoogle.decode('{"idToken":"id","expires":"nope"}', now),
      isNull,
    );
  });

  test('copy stays dry and dash-free', () {
    for (final s in [
      Copy.sendLink,
      Copy.linkSent,
      Copy.linkSentDetail,
      Copy.orEmailLink,
      Copy.linkConfirmHint,
      Copy.linkStale,
      Copy.linkGoogleAttach,
    ]) {
      expect(s.contains('\u2014'), isFalse, reason: s);
    }
    expect(Copy.linkSent, 'Link sent. Check your inbox.');
  });

  testWidgets('email field and Send link sit under the Google button', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        child: MaterialApp(theme: paperTheme(), home: const SignInScreen()),
      ),
    );
    await tester.pump();
    final google = find.byKey(const ValueKey('sign-in-google'));
    final field = find.byKey(const ValueKey('link-email'));
    final send = find.byKey(const ValueKey('send-link'));
    expect(field, findsOneWidget);
    expect(find.text(Copy.sendLink), findsOneWidget);
    expect(
      tester.getTopLeft(field).dy,
      greaterThan(tester.getTopLeft(google).dy),
    );
    // A bad address never reaches Firebase.
    await tester.enterText(field, 'not-an-email');
    await tester.tap(send);
    await tester.pump();
    expect(find.text(Copy.linkEmailNeeded), findsOneWidget);
  });

  test('googleConflictOf picks out only the account-exists case', () {
    final cred = GoogleAuthProvider.credential(idToken: 'id');
    final hit = googleConflictOf(
      FirebaseAuthException(
        code: 'account-exists-with-different-credential',
        email: 'jr@hartley.test',
        credential: cred,
      ),
    );
    expect(hit?.email, 'jr@hartley.test');
    expect(hit?.credential.idToken, 'id');
    expect(
      googleConflictOf(
        FirebaseAuthException(
          code: 'account-exists-with-different-credential',
          credential: cred,
        ),
      ),
      isNull,
    );
    expect(
      googleConflictOf(FirebaseAuthException(code: 'popup-blocked')),
      isNull,
    );
    expect(googleConflictOf(StateError('no')), isNull);
  });

  testWidgets('a redirect conflict sends a link and says why', (tester) async {
    final auth = FakeAuth();
    redirectGoogleConflict = FirebaseAuthException(
      code: 'account-exists-with-different-credential',
      email: 'jr@hartley.test',
      credential: GoogleAuthProvider.credential(idToken: 'id'),
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [firebaseAuthProvider.overrideWithValue(auth)],
        child: MaterialApp(theme: paperTheme(), home: const SignInScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(redirectGoogleConflict, isNull);
    expect(auth.sentLinks.single.$1, 'jr@hartley.test');
    expect(auth.sentLinks.single.$2.handleCodeInApp, isTrue);
    expect(find.text(Copy.linkGoogleAttach), findsOneWidget);
    expect(find.text(Copy.linkSent), findsOneWidget);
  });

  testWidgets('Send link sends to the typed address', (tester) async {
    final auth = FakeAuth();
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: [firebaseAuthProvider.overrideWithValue(auth)],
        child: MaterialApp(theme: paperTheme(), home: const SignInScreen()),
      ),
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('link-email')),
      'ben@x.test',
    );
    await tester.tap(find.byKey(const ValueKey('send-link')));
    await tester.pump();
    expect(auth.sentLinks.single.$1, 'ben@x.test');
    expect(auth.sentLinks.single.$2.url, endsWith('/login'));
    expect(find.text(Copy.linkSent), findsOneWidget);
  });
}
