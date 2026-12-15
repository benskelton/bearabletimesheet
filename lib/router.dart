import 'package:bearabletimesheet/domain/workspace_select.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/screens/authenticated_gate.dart';
import 'package:bearabletimesheet/screens/not_found_screen.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart';
import 'package:bearabletimesheet/widgets/app_check_gate.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Path constants. Marketing (`/`) and legal pages are static HTML outside this
/// Flutter shell; the SPA only owns [/login] and [/app].
abstract final class AppRoutes {
  /// Static marketing home (Hosting). Use [navigateSameTab] from Flutter.
  static const landing = '/';
  static const login = '/login';
  static const app = '/app';
}

/// Initial [GoRouter] location for the SPA shell.
///
/// Firebase Hosting rewrites `/login` and `/app` to `app.html`, so the browser
/// path is already the route. Prefer that path so we never force `/login` again
/// (hash strategy used to yield `/login#/login`).
@visibleForTesting
String spaInitialLocation([Uri? base]) {
  final uri = base ?? Uri.base;
  final path = uri.path;
  final loc = (path == AppRoutes.app || path.startsWith('${AppRoutes.app}/'))
      ? AppRoutes.app
      : AppRoutes.login;
  return locationWithWorkspaceQuery(loc, uri);
}

/// Auth redirect. Keeps `?workspace=` so an invite link can skip the picker.
@visibleForTesting
String? authRedirect({
  required bool authLoading,
  required bool authHasError,
  required bool loggedIn,
  required String matchedLocation,
  required Uri uri,
}) {
  if (authLoading) return null;
  String go(String path) => locationWithWorkspaceQuery(path, uri);
  // Local `flutter run` still serves this shell at `/`; send guests to login.
  if (matchedLocation == AppRoutes.landing) return go(AppRoutes.login);
  final onLogin = matchedLocation == AppRoutes.login;
  final onApp = matchedLocation == AppRoutes.app;
  // Surface auth failures on the signed-in gate (loading/error chrome).
  if (authHasError) {
    return onApp ? null : go(AppRoutes.app);
  }
  if (loggedIn && onLogin) return go(AppRoutes.app);
  if (!loggedIn && onApp) return go(AppRoutes.login);
  return null;
}

/// Notifies [GoRouter] when [authUserProvider] settles or changes.
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(this._ref) {
    _sub = _ref.listen(
      authUserProvider,
      (_, _) => notifyListeners(),
      fireImmediately: true,
    );
  }

  final Ref _ref;
  late final ProviderSubscription<AsyncValue<User?>> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final refresh = _AuthRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: spaInitialLocation(),
    refreshListenable: refresh,
    debugLogDiagnostics: kDebugMode,
    errorBuilder: (context, state) =>
        const NotFoundScreen(key: ValueKey('not-found')),
    redirect: (context, state) {
      final auth = ref.read(authUserProvider);
      return authRedirect(
        authLoading: auth.isLoading,
        authHasError: auth.hasError,
        loggedIn: auth.asData?.value != null,
        matchedLocation: state.matchedLocation,
        uri: state.uri,
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (context, state) =>
            const SignInScreen(key: ValueKey('signin')),
      ),
      GoRoute(
        path: AppRoutes.app,
        name: 'app',
        // No Firestore listener or callable starts before App Check is up.
        builder: (context, state) => const AppCheckGate(
          child: AuthenticatedGate(key: ValueKey('app-gate')),
        ),
      ),
    ],
  );
});
