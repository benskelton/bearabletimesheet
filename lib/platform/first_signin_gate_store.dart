import 'package:bearabletimesheet/domain/first_signin_gate.dart';
import 'package:bearabletimesheet/platform/affiliate_courtesy_kv.dart';

/// Persists completion of the mandatory first-sign-in gate.
abstract interface class FirstSignInGateStore {
  String? read(String uid);
  void writeDone(String uid);
}

/// In-memory for tests. Production web uses [firstSignInGateStore].
class MemoryFirstSignInGateStore implements FirstSignInGateStore {
  final Map<String, String> _values = {};

  @override
  String? read(String uid) {
    final key = firstSignInGateStorageKey(uid);
    if (key == null) return null;
    return _values[key];
  }

  @override
  void writeDone(String uid) {
    final key = firstSignInGateStorageKey(uid);
    if (key == null) return;
    _values[key] = firstSignInGateDone;
  }
}

class _KvFirstSignInGateStore implements FirstSignInGateStore {
  @override
  String? read(String uid) {
    final key = firstSignInGateStorageKey(uid);
    if (key == null) return null;
    return readAffiliateCourtesyKv(key);
  }

  @override
  void writeDone(String uid) {
    final key = firstSignInGateStorageKey(uid);
    if (key == null) return;
    writeAffiliateCourtesyKv(key, firstSignInGateDone);
  }
}

/// Web persists in localStorage under [firstSignInGateStorageKey].
FirstSignInGateStore firstSignInGateStore = _KvFirstSignInGateStore();
