import 'package:bearabletimesheet/data/analytics.dart';
import 'package:bearabletimesheet/data/firestore_settings.dart';
import 'package:bearabletimesheet/app.dart';
import 'package:bearabletimesheet/app_check.dart';
import 'package:bearabletimesheet/boot_images.dart';
import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:bearabletimesheet/env.dart';
import 'package:bearabletimesheet/firebase_boot.dart';
import 'package:bearabletimesheet/providers.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/platform/app_check_storage.dart';
import 'package:bearabletimesheet/platform/load_trace.dart';
import 'package:bearabletimesheet/platform/theme_cache.dart';
import 'package:bearabletimesheet/platform/workspace_link.dart';
import 'package:bearabletimesheet/firebase_options.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:bearabletimesheet/screens/sign_in_screen.dart'
    show googleConflictOf, redirectGoogleConflict;
import 'package:firebase_core/firebase_core.dart';
import 'package:bearabletimesheet/screens/shell.dart'
    show preloadDeferredScreens;
import 'package:flutter/foundation.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;

/// Widget/integration tests must not leave a [SemanticsHandle] open.
bool enableAppSemantics = !const bool.fromEnvironment('FLUTTER_TEST');

Future<void> main() async {
  // First frame waits for the sign-in images (see boot_images.dart).
  holdFirstFrameForBootImages(WidgetsFlutterBinding.ensureInitialized());
  if (kIsWeb) {
    // The app is one canvas: a long-press on duration −/+ (or other
    // non-text chrome) would open Chrome's Back/Reload menu. The menu
    // stays off until a text field is focused (see WebPaste), when the
    // browser's own Paste is allowed. Flutter's paste reads the clipboard
    // and the browser refuses, so the field must receive the paste itself.
    await BrowserContextMenu.disableContextMenu();
  }
  // Before the router redirects /login to /app and drops the query.
  captureWorkspaceLink(Uri.base);
  initLoadTrace(Uri.base);
  final cachedTheme = readCachedThemePresetId();
  if (cachedTheme != null) {
    final palette = WorkspaceThemes.byId(cachedTheme);
    Paper.bind(palette);
    paintThemeSurface(palette);
  }
  // Path URLs so Hosting /login and /app stay /login and /app (not /login#/login).
  usePathUrlStrategy();
  if (enableAppSemantics) {
    SemanticsBinding.instance.ensureSemantics();
  }
  tzdata.initializeTimeZones();
  // Web fetches these on demand; elsewhere they must be loaded before use.
  if (!kIsWeb) await preloadDeferredScreens();
  requireAppCheckKey(
    emulators: useFirebaseEmulators,
    recaptchaSiteKey: appCheckRecaptchaSiteKey,
  );
  final activate = shouldActivateAppCheck(
    emulators: useFirebaseEmulators,
    recaptchaSiteKey: appCheckRecaptchaSiteKey,
  );
  // The first screen (sign-in, or the loading scene on /app) paints before
  // Firebase starts, so the Firebase SDK and the reCAPTCHA script stay off
  // the path to first paint. Auth, App Check and callables wait for it.
  deferFirebaseBoot();
  if (activate) holdAppCheckUntilStarted();
  runApp(const ProviderScope(retry: neverRetry, child: BearableApp()));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    loadTrace('flutter-first-frame');
  });
  await firstScreenShown();
  loadTrace('firebase-boot-start');
  try {
    await _bootFirebase(activate: activate);
    loadTrace('firebase-boot-end');
    finishFirebaseBoot();
  } catch (e, s) {
    finishFirebaseBoot(e, s);
  }
}

/// Firebase, App Check, Auth, then Firestore settings, in that order.
Future<void> _bootFirebase({required bool activate}) async {
  // FlutterFire activates App Check from localStorage during initializeApp,
  // before Auth restores the saved user. Auth enforces App Check, so a
  // tokenless restore gets a 401 and the SDK signs the user out.
  if (!useFirebaseEmulators && appCheckRecaptchaSiteKey.isNotEmpty) {
    primeFlutterFireAppCheckProvider(appCheckRecaptchaSiteKey);
  }
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  loadTrace('firebase-init');
  if (!useFirebaseEmulators) {
    // IndexedDB (and the mobile disk cache) so a week already stored paints
    // at once. An empty cache snapshot is ignored until the server answers.
    FirebaseFirestore.instance.settings = productionFirestoreSettings();
  }
  if (kIsWeb && !useFirebaseEmulators) {
    // Off until FirstSignInGateHost records Continue (ePrivacy).
    await const FirebaseAnalyticsCollection().setEnabled(false);
    try {
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    } catch (_) {
      // Persistence is best-effort; sign-in still works with the default.
    }
    try {
      // Completes a mobile Google redirect started on a prior page load.
      await FirebaseAuth.instance.getRedirectResult();
    } on FirebaseAuthException catch (e) {
      // Google met an email-link account: the sign-in screen sends a link.
      if (googleConflictOf(e) != null) redirectGoogleConflict = e;
    } catch (_) {
      // Missing sessionStorage state after a failed attempt — ignore.
    }
  }
  if (activate) {
    // Start activate now (do not await). The gate and callables still
    // await getToken().
    startAppCheck(
      activate: () async {
        loadTrace('app-check-activate-start');
        try {
          await FirebaseAppCheck.instance.activate(
            providerWeb: ReCaptchaEnterpriseProvider(appCheckRecaptchaSiteKey),
          );
          loadTrace('app-check-activate-end', 'ok');
        } catch (_) {
          loadTrace('app-check-activate-end', 'error');
          rethrow;
        }
      },
      getToken: () async {
        loadTrace('app-check-token-start');
        try {
          // Cached tokens (TTL 24h) return here without a recaptcha round-trip.
          await FirebaseAppCheck.instance.getToken(false);
          loadTrace('app-check-token', 'ok');
        } catch (_) {
          loadTrace('app-check-token', 'error');
          rethrow;
        }
      },
    );
  }
  if (useFirebaseEmulators) {
    // Emulators bind IPv4. Prefer the page host; fall back if Uri.base is empty
    // at startup (Flutter web) or the app was built with USE_EMULATORS=true.
    final host = emulatorHost(Uri.base.host);
    // Web release: Auth is already talking to the emulator via the loopback
    // fetch rewrite in web/index.html. useAuthEmulator() after initializeApp
    // throws emulator-config-failed (swallowed) and can stall authStateChanges.
    if (!kIsWeb) {
      await FirebaseAuth.instance.useAuthEmulator(
        host,
        9099,
        automaticHostMapping: false,
      );
    }
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirebaseFunctions.instanceFor(region: 'us-central1')
        .useFunctionsEmulator(host, 5001);
  }
}
