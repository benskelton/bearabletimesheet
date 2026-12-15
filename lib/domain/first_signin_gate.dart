/// One-bit flag: the mandatory first-sign-in gate was completed for [uid].
String? firstSignInGateStorageKey(String uid) {
  final id = uid.trim();
  if (id.isEmpty) return null;
  return 'bearable.firstSignInGate.$id';
}

const firstSignInGateDone = 'done';

bool firstSignInGateIsDone(String? stored) => stored == firstSignInGateDone;
