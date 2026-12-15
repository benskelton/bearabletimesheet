import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Target edge length for workspace icon uploads.
const kWorkspaceIconSize = 256;

/// Square-cover fit: centre-crop [bytes] into a [size]×[size] PNG.
///
/// Scales so the shorter edge fills [size], crops the longer edge centred,
/// then encodes as PNG (matches Storage rules: PNG only).
Uint8List squareCoverPng(Uint8List bytes, {int size = kWorkspaceIconSize}) {
  if (size < 16 || size > 2048) {
    throw ArgumentError.value(size, 'size', 'must be 16..2048');
  }
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) {
    throw const FormatException('Could not decode image bytes.');
  }
  final src = img.bakeOrientation(decoded);
  final square = img.copyResizeCropSquare(
    src,
    size: size,
    interpolation: img.Interpolation.average,
  );
  return Uint8List.fromList(img.encodePng(square));
}
