import 'dart:async';

/// App Check is required in production. The emulator does not issue tokens.
const appCheckRecaptchaSiteKey = String.fromEnvironment(
  'APP_CHECK_RECAPTCHA_SITE_KEY',
);

bool shouldActivateAppCheck({
  required bool emulators,
  required String recaptchaSiteKey,
}) => !emulators && recaptchaSiteKey.isNotEmpty;

void requireAppCheckKey({
  required bool emulators,
  required String recaptchaSiteKey,
}) {
  if (!emulators && recaptchaSiteKey.isEmpty) {
    throw StateError(
      'APP_CHECK_RECAPTCHA_SITE_KEY is required outside the emulator.',
    );
  }
}

Future<void> Function()? _getToken;
Future<void>? _activateStarted;
Future<void>? _ready;
Completer<void>? _pendingStart;

/// Firebase (and so [startAppCheck]) runs after the first screen. Until
/// then [appCheckReady] must not complete, or the gate and callables would
/// go ahead without a token. Call before runApp.
void holdAppCheckUntilStarted() {
  _pendingStart ??= Completer<void>();
  _ready = null;
  appCheckIsReady = false;
}

/// Starts [activate] immediately so the reCAPTCHA script and token
/// exchange overlap Firebase boot and first paint. [appCheckReady]
/// (the signed-in gate and every callable) still waits for [getToken].
/// There is no timeout that opens the gate without a token attempt.
void startAppCheck({
  required Future<void> Function() activate,
  required Future<void> Function() getToken,
}) {
  _getToken = getToken;
  final pending = _pendingStart;
  _pendingStart = null;
  // A held appCheckReady already waits on [pending] and reads these after.
  if (pending == null) _ready = null;
  appCheckIsReady = false;
  // A second call must not load reCAPTCHA again.
  _activateStarted ??= _runActivate(activate);
  pending?.complete();
}

Future<void> _runActivate(Future<void> Function() activate) async {
  try {
    await activate();
  } catch (_) {
    // getToken still runs; a failed activate surfaces there if needed.
  }
}

/// Completes once App Check has a token attempt (or was never needed).
/// Reading it waits for the in-flight [activate] and then [getToken].
Future<void> get appCheckReady => _ready ??= _finish();

/// Tests swap in their own future.
set appCheckReady(Future<void> ready) {
  _pendingStart = null;
  _getToken = null;
  _activateStarted = null;
  _ready = ready;
}

Future<void> _finish() async {
  final pending = _pendingStart;
  if (pending != null) await pending.future;
  try {
    final started = _activateStarted;
    if (started != null) await started;
    final getToken = _getToken;
    if (getToken != null) await getToken();
  } finally {
    appCheckIsReady = true;
  }
}

/// Synchronous view of [appCheckReady], so a ready app skips a loading frame.
bool appCheckIsReady = true;
