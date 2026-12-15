import 'dart:typed_data';

import 'package:bearabletimesheet/data/icon_upload_impl.dart' deferred as impl;

/// On-demand workspace icon upload.
///
/// Defers `firebase_storage` and `image` (via [icon_resize]) until the first
/// call — typically when Themes / icon upload runs.
///
/// ## Residual always-loaded cost
/// - This stub is tiny; [TenantRepo] may import it eagerly.
/// - On **web**, deferred imports split the JS bundle so Storage / `image`
///   stay out of the main bundle until this runs.
/// - On **IO**, Flutter still registers native plugins at startup via
///   GeneratedPluginRegistrant, so a residual Firebase Storage plugin
///   registration cost may remain even when Dart code is deferred.
/// - Keep `icon_upload_impl.dart` (and direct `firebase_storage` / `image`
///   imports) out of eager app libraries so the web split sticks.
Future<({String url, String path})> uploadWorkspaceIconDeferred(
  String tenantId,
  Uint8List bytes,
) async {
  await impl.loadLibrary();
  return impl.uploadWorkspaceIconImpl(tenantId, bytes);
}
