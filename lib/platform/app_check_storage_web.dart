import 'package:web/web.dart' as web;

/// FlutterFire reads these in `ensurePluginInitialized` during
/// `Firebase.initializeApp` and activates App Check before Auth restores
/// the saved user. Without them, Auth's accounts:lookup goes out with no
/// App Check token, the enforced backend answers 401, and the Firebase
/// SDK deletes the saved user (a sign-out on every fresh load).
const flutterFireAppCheckTypeKey = 'FlutterFire-[DEFAULT]-recaptchaType';
const flutterFireAppCheckSiteKey = 'FlutterFire-[DEFAULT]-recaptchaSiteKey';
const flutterFireAppCheckEnterprise = 'enterprise';

/// Writes the Enterprise provider so App Check is active before Auth.
/// Our later `activate()` with the same key gets the same JS instance.
void primeFlutterFireAppCheckProvider(String siteKey) {
  try {
    web.window.localStorage.setItem(
      flutterFireAppCheckTypeKey,
      flutterFireAppCheckEnterprise,
    );
    web.window.localStorage.setItem(flutterFireAppCheckSiteKey, siteKey);
    web.window.sessionStorage.removeItem(flutterFireAppCheckTypeKey);
    web.window.sessionStorage.removeItem(flutterFireAppCheckSiteKey);
  } catch (_) {}
}
