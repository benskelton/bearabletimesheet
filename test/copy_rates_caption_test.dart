import 'package:bearabletimesheet/copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rates help text', () {
    expect(
      Copy.ratesCaption,
      'Rates seen by admins only, workers oblivious. Optional.',
    );
  });
}
