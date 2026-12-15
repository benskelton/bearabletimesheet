import 'package:bearabletimesheet/data/firestore_settings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'production Firestore uses persistence and the SDK long-polling default',
    () {
      final settings = productionFirestoreSettings();
      expect(settings.persistenceEnabled, isTrue);
      expect(
        settings.webPersistentTabManager,
        isA<WebPersistentMultipleTabManager>(),
      );
      expect(settings.webExperimentalForceLongPolling, isNull);
      expect(settings.webExperimentalAutoDetectLongPolling, isNull);
    },
  );
}
