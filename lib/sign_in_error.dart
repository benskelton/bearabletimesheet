import 'package:bearabletimesheet/copy.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Auth failures shown to people, not Firebase internals.
String publicSignInError([Object? error]) {
  final text = '${error ?? ''}'.toLowerCase();
  if (text.contains('missing initial state') ||
      text.contains('missing-initial-state') ||
      text.contains('sessionstorage')) {
    return Copy.signInInterrupted;
  }
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'popup-blocked':
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
      case 'user-cancelled':
        return Copy.signInInterrupted;
      default:
        break;
    }
  }
  return Copy.error;
}

/// Callable and Firestore failures shown to people, not server wording.
String publicError([Object? error]) {
  final text = '${error ?? ''}'.toLowerCase();
  if (text.contains('last tenant admin')) return Copy.lastAdmin;
  if (text.contains('did not settle')) return Copy.inviteUnsettled;
  if (text.contains('cannot exceed 24')) return Copy.dayTooLong;
  if (text.contains('description must be at most')) {
    return Copy.longDescription;
  }
  if (text.contains('description must be')) return Copy.shortDescription;
  if (text.contains('has not occurred')) return Copy.futureDay;
  if (text.contains('this day is locked')) return Copy.locked;
  if (text.contains('already of this place')) return Copy.alreadyMember;
  if (text.contains('invitation already stands')) return Copy.alreadyInvited;
  if (text.contains('deactivated') && text.contains('reactivate')) {
    return Copy.reactivateInstead;
  }
  return Copy.error;
}
