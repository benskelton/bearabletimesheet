import 'package:bearabletimesheet/domain/duration_parse.dart';
import 'package:bearabletimesheet/domain/duration_scale.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('first two hours take half the track, the rest is linear', () {
    expect(minutesToPosition(0), 0);
    expect(minutesToPosition(60), closeTo(0.25, 1e-9));
    expect(minutesToPosition(120), closeTo(0.5, 1e-9));
    expect(minutesToPosition(300), closeTo(0.75, 1e-9));
    expect(minutesToPosition(kSliderMaxDurationMinutes), 1);
    expect(minutesToPosition(24 * 60), 1);
  });

  test('every 15-minute step round-trips exactly', () {
    for (final m in scaleTickMinutes()) {
      expect(positionToMinutes(minutesToPosition(m)), m, reason: '$m');
    }
  });

  test('positions snap to 15 minutes and stay in range', () {
    expect(positionToMinutes(0), kMinDurationMinutes);
    expect(positionToMinutes(-1), kMinDurationMinutes);
    expect(positionToMinutes(1), kSliderMaxDurationMinutes);
    expect(positionToMinutes(2), kSliderMaxDurationMinutes);
    expect(positionToMinutes(0.26), 60);
    expect(positionToMinutes(0.5), 120);
    for (var p = 0.0; p <= 1; p += 0.013) {
      expect(positionToMinutes(p) % 15, 0);
    }
  });

  test('mapping is monotonic', () {
    var last = -1.0;
    for (final m in scaleTickMinutes()) {
      final p = minutesToPosition(m);
      expect(p, greaterThan(last));
      last = p;
    }
    expect(scaleTickMinutes().length, kSliderMaxDurationMinutes ~/ 15);
  });
}
