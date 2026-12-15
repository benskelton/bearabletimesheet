import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/harness.dart';

void main() {
  setUpAll(() async {
    tzdata.initializeTimeZones();
  });
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    installRecordingApi();
    markFirstSignInDone();
  });

  test('spaInitialLocation uses path URLs, never doubles /login', () {
    expect(
      spaInitialLocation(Uri.parse('https://bearabletimesheet.com/login')),
      AppRoutes.login,
    );
    expect(
      spaInitialLocation(Uri.parse('https://bearabletimesheet.com/login/')),
      AppRoutes.login,
    );
    expect(
      spaInitialLocation(Uri.parse('https://bearabletimesheet.com/app')),
      AppRoutes.app,
    );
    expect(
      spaInitialLocation(Uri.parse('https://bearabletimesheet.com/app/extra')),
      AppRoutes.app,
    );
    expect(
      spaInitialLocation(Uri.parse('https://bearabletimesheet.com/')),
      AppRoutes.login,
    );
    expect(
      spaInitialLocation(
        Uri.parse('https://bearabletimesheet.com/login#/login'),
      ),
      AppRoutes.login,
    );
    // Path strategy: location is /login, not /login#/login.
    expect(
      spaInitialLocation(Uri.parse('https://bearabletimesheet.com/login')),
      isNot(contains('#')),
    );
    expect(
      spaInitialLocation(
        Uri.parse('https://bearabletimesheet.com/login?workspace=paper-ab12'),
      ),
      '/login?workspace=paper-ab12',
    );
  });

  test('auth redirect keeps the workspace query', () {
    final uri = Uri.parse(
      'https://bearabletimesheet.com/login?workspace=paper-ab12',
    );
    expect(
      authRedirect(
        authLoading: false,
        authHasError: false,
        loggedIn: true,
        matchedLocation: AppRoutes.login,
        uri: uri,
      ),
      '/app?workspace=paper-ab12',
    );
    expect(
      authRedirect(
        authLoading: false,
        authHasError: false,
        loggedIn: false,
        matchedLocation: AppRoutes.app,
        uri: Uri.parse(
          'https://bearabletimesheet.com/app?workspace=paper-ab12',
        ),
      ),
      '/login?workspace=paper-ab12',
    );
    expect(
      authRedirect(
        authLoading: true,
        authHasError: false,
        loggedIn: false,
        matchedLocation: AppRoutes.login,
        uri: uri,
      ),
      isNull,
    );
  });

  Future<ProviderContainer> pumpApp(
    WidgetTester tester, {
    required List<Override> overrides,
  }) async {
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        retry: neverRetry,
        overrides: overrides,
        child: Builder(
          builder: (context) {
            container = ProviderScope.containerOf(context);
            return const BearableApp();
          },
        ),
      ),
    );
    await tester.pump();
    return container;
  }

  testWidgets('signed-out guests land on `/login`', (tester) async {
    ensurePhoneSurface(tester);
    final db = await seedWorkspace();
    final container = await pumpApp(
      tester,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(FakeAuth()),
        authUserProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    expect(find.text(Copy.signIn), findsOneWidget);
    expect(find.byKey(const ValueKey('sign-in-google')), findsOneWidget);
    expect(find.text('Time tracking, less grizzly than usual.'), findsNothing);
    final loc = container.read(goRouterProvider).state.uri;
    expect(loc.path, AppRoutes.login);
    expect(loc.fragment, isEmpty);
    expect(loc.toString(), isNot(contains('#')));
  });

  testWidgets('`/login` is reachable via the router', (tester) async {
    ensurePhoneSurface(tester);
    final db = await seedWorkspace();
    final container = await pumpApp(
      tester,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(FakeAuth()),
        authUserProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    container.read(goRouterProvider).go(AppRoutes.login);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.signIn), findsOneWidget);
    expect(find.text(Copy.login), findsOneWidget);
  });

  testWidgets('signed-in users hitting `/login` redirect into the app', (
    tester,
  ) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    final container = await pumpApp(
      tester,
      overrides: appOverrides(db: db, auth: auth),
    );
    await tester.pump(Motion.short);
    container.read(goRouterProvider).go(AppRoutes.login);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.timesheetTab), findsOneWidget);
    expect(find.text(Copy.signIn), findsNothing);
  });

  testWidgets('guests on `/app` are sent to `/login`', (tester) async {
    ensurePhoneSurface(tester);
    final db = await seedWorkspace();
    final container = await pumpApp(
      tester,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(FakeAuth()),
        authUserProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    container.read(goRouterProvider).go(AppRoutes.app);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.signIn), findsOneWidget);
    final loc = container.read(goRouterProvider).state.uri;
    expect(loc.path, AppRoutes.login);
    expect(loc.fragment, isEmpty);
    expect(loc.toString(), isNot(contains('#')));
  });

  testWidgets('router sends `/` to `/login` inside the Flutter shell', (
    tester,
  ) async {
    ensurePhoneSurface(tester);
    final db = await seedWorkspace();
    final container = await pumpApp(
      tester,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(FakeAuth()),
        authUserProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    container.read(goRouterProvider).go(AppRoutes.landing);
    await tester.pump();
    await tester.pump(Motion.page);
    expect(find.text(Copy.signIn), findsOneWidget);
    expect(find.byKey(const ValueKey('sign-in-google')), findsOneWidget);
  });

  testWidgets('login screen shows brand header and Login label', (
    tester,
  ) async {
    ensurePhoneSurface(tester);
    final db = await seedWorkspace();
    await pumpApp(
      tester,
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(FakeAuth()),
        authUserProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    expect(find.text(Copy.appName), findsOneWidget);
    expect(find.text(Copy.login), findsOneWidget);
    expect(find.byType(Hero), findsNothing);
    expect(find.byKey(const ValueKey('signin-home-link')), findsOneWidget);
  });

  testWidgets('signed-in users land in the app shell', (tester) async {
    ensureWideSurface(tester);
    final db = await seedWorkspace();
    final auth = FakeAuth(user: FakeUser());
    await pumpApp(
      tester,
      overrides: appOverrides(db: db, auth: auth),
    );
    await tester.pump();
    await tester.pump(Motion.short);
    await tester.pump(Motion.page);
    expect(find.text(Copy.timesheetTab), findsOneWidget);
    expect(find.text(Copy.signIn), findsNothing);
  });
}
