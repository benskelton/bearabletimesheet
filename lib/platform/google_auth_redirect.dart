import 'package:flutter/foundation.dart';

import 'google_auth_redirect_stub.dart'
    if (dart.library.js_interop) 'google_auth_redirect_web.dart'
    as impl;

/// Prefer full-page [signInWithRedirect] on mobile web.
///
/// [signInWithPopup] on iOS Chrome/Safari falls back to a storage-partitioned
/// bridge and surfaces Firebase's "missing initial state" page.
bool preferGoogleAuthRedirect() {
  if (!kIsWeb) return false;
  switch (defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.android:
      return true;
    default:
      return impl.googleAuthRedirectFromUa();
  }
}
