import 'package:bearabletimesheet/domain/first_signin_gate.dart';
import 'package:bearabletimesheet/platform/first_signin_gate_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('first sign-in gate', () {
    test('storage key is per uid', () {
      expect(firstSignInGateStorageKey('u1'), 'bearable.firstSignInGate.u1');
      expect(firstSignInGateStorageKey('  '), isNull);
    });

    test('done flag is a single bit', () {
      expect(firstSignInGateIsDone(null), isFalse);
      expect(firstSignInGateIsDone('accepted'), isFalse);
      expect(firstSignInGateIsDone(firstSignInGateDone), isTrue);
    });

    test('memory store round-trips done', () {
      final store = MemoryFirstSignInGateStore();
      expect(store.read('u1'), isNull);
      store.writeDone('u1');
      expect(store.read('u1'), firstSignInGateDone);
      expect(firstSignInGateIsDone(store.read('u1')), isTrue);
    });
  });
}
