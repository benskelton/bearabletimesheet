import 'package:bearabletimesheet/motion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('animations sit in 150-250ms; only the day bar runs longer', () {
    for (final d in [
      Motion.micro,
      Motion.short,
      Motion.page,
      Motion.land,
      Motion.pop,
    ]) {
      expect(d.inMilliseconds, inInclusiveRange(150, 250), reason: '$d');
    }
    expect(Motion.bar.inMilliseconds, inInclusiveRange(400, 500));
  });
}
