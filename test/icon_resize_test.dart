import 'dart:typed_data';

import 'package:bearabletimesheet/domain/icon_resize.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _png(int w, int h, {img.Color? color}) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: color ?? img.ColorRgba8(200, 100, 50, 255));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  test('squareCoverPng centre-crops wide source into square', () {
    final out = squareCoverPng(_png(200, 100), size: 64);
    final decoded = img.decodeImage(out)!;
    expect(decoded.width, 64);
    expect(decoded.height, 64);
    // Cover fills the square - corners are opaque, not letterboxed.
    expect(decoded.getPixel(0, 0).a, greaterThan(0));
    expect(decoded.getPixel(63, 0).a, greaterThan(0));
    expect(decoded.getPixel(32, 32).a, greaterThan(0));
  });

  test('squareCoverPng centre-crops tall source into square', () {
    final out = squareCoverPng(_png(80, 160), size: 48);
    final decoded = img.decodeImage(out)!;
    expect(decoded.width, 48);
    expect(decoded.height, 48);
    expect(decoded.getPixel(0, 0).a, greaterThan(0));
    expect(decoded.getPixel(24, 24).a, greaterThan(0));
  });

  test('squareCoverPng rejects undecodable bytes and bad size', () {
    expect(
      () => squareCoverPng(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
    expect(() => squareCoverPng(_png(8, 8), size: 4), throwsArgumentError);
  });

  test('already-square source fills the canvas', () {
    final out = squareCoverPng(_png(32, 32), size: 32);
    final decoded = img.decodeImage(out)!;
    expect(decoded.width, 32);
    expect(decoded.height, 32);
    expect(decoded.getPixel(0, 0).a, greaterThan(0));
    expect(decoded.getPixel(31, 31).a, greaterThan(0));
  });

  test('default size is 256', () {
    final out = squareCoverPng(_png(512, 256));
    final decoded = img.decodeImage(out)!;
    expect(decoded.width, kWorkspaceIconSize);
    expect(decoded.height, kWorkspaceIconSize);
  });
}
