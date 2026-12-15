import 'package:web/web.dart' as web;

/// The address a sign-in link was sent to. localStorage, not session, so the
/// link still completes when the email opens it in a new tab.
const emailForLinkStorageKey = 'bearable.emailForSignIn';

void saveEmailForLink(String email) {
  try {
    web.window.localStorage.setItem(emailForLinkStorageKey, email);
  } catch (_) {
    // Private mode: the screen will ask for the address on return.
  }
}

String? readEmailForLink() {
  try {
    final raw = web.window.localStorage.getItem(emailForLinkStorageKey);
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  } catch (_) {
    return null;
  }
}

void clearEmailForLink() {
  try {
    web.window.localStorage.removeItem(emailForLinkStorageKey);
  } catch (_) {}
}

/// A Google credential waiting for its email-link sign-in, as JSON with an
/// expiry. Google id tokens last an hour, so this does too; read once.
const pendingGoogleStorageKey = 'bearable.pendingGoogle';

void savePendingGoogle(String json) {
  try {
    web.window.localStorage.setItem(pendingGoogleStorageKey, json);
  } catch (_) {}
}

String? takePendingGoogle() {
  try {
    final storage = web.window.localStorage;
    final raw = storage.getItem(pendingGoogleStorageKey);
    storage.removeItem(pendingGoogleStorageKey);
    return raw;
  } catch (_) {
    return null;
  }
}
