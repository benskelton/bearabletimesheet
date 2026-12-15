import 'dart:typed_data';

import 'package:bearabletimesheet/domain/icon_resize.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Implementation loaded only via [uploadWorkspaceIconDeferred].
Future<({String url, String path})> uploadWorkspaceIconImpl(
  String tenantId,
  Uint8List bytes, {
  FirebaseStorage? storage,
}) async {
  final png = squareCoverPng(bytes);
  try {
    await FirebaseAuth.instance.currentUser?.getIdToken(true);
  } catch (_) {
    // Proceed if FirebaseAuth is unavailable in isolated unit tests.
  }
  final path = 'tenants/$tenantId/icon.png';
  final ref = (storage ?? FirebaseStorage.instance).ref(path);
  await ref.putData(
    png,
    SettableMetadata(
      contentType: 'image/png',
      cacheControl: 'public,max-age=3600',
    ),
  );
  final url = await ref.getDownloadURL();
  return (url: url, path: path);
}
