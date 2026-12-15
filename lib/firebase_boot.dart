import 'dart:async';

/// Firebase starts after the first screen is up (see main.dart), so the
/// reCAPTCHA script and the Firebase JS SDK stay off the path to first
/// paint. Anything that needs Firebase before that waits on [firebaseReady].
/// Ready by default, so tests and other entry points never wait.
Future<void> firebaseReady = Future<void>.value();

/// Synchronous view of [firebaseReady], so a ready app skips the await.
bool firebaseIsReady = true;

Completer<void>? _boot;

/// Called before runApp when Firebase will start after the first screen.
void deferFirebaseBoot() {
  final boot = _boot = Completer<void>();
  firebaseIsReady = false;
  firebaseReady = boot.future;
  // A failed boot surfaces through authUserProvider, not as an uncaught error.
  unawaited(boot.future.catchError((Object _) {}));
}

/// Releases everything waiting on [firebaseReady].
void finishFirebaseBoot([Object? error, StackTrace? stack]) {
  final boot = _boot;
  _boot = null;
  if (boot == null || boot.isCompleted) return;
  if (error == null) {
    firebaseIsReady = true;
    boot.complete();
  } else {
    boot.completeError(error, stack);
  }
}
