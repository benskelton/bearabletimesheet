// File generated for FlutterFire. Web API keys are public client identifiers,
// not server secrets. Service account JSON is never committed.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
        throw UnsupportedError('bearabletimesheet v1 is Flutter web only.');
      default:
        throw UnsupportedError('Unsupported platform.');
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDSJ5UgqSESTuqSLy6II83luv53MnrzqIY',
    appId: '1:780974403105:web:b0ac1dd2b51d71c28a3d60',
    messagingSenderId: '780974403105',
    projectId: 'bearabletimesheet',
    authDomain: 'bearabletimesheet.com',
    storageBucket: 'bearabletimesheet.firebasestorage.app',
    measurementId: 'G-BWT0KY2GQJ',
  );
}
