import 'package:bearabletimesheet/domain/duration_parse.dart';

/// Piecewise-linear duration slider: the first [kScaleKneeMinutes] take
/// [kScaleKneePosition] of the width, the rest of the day is spread evenly.
/// Short entries are common, long ones are not, so short ones get the room.
const int kScaleKneeMinutes = 120;
const double kScaleKneePosition = 0.5;

/// Track position 0..1 for [minutes] (clamped to the slider's range).
double minutesToPosition(int minutes) {
  final m = minutes.clamp(0, kSliderMaxDurationMinutes);
  if (m <= kScaleKneeMinutes) {
    return kScaleKneePosition * m / kScaleKneeMinutes;
  }
  return kScaleKneePosition +
      (1 - kScaleKneePosition) *
          (m - kScaleKneeMinutes) /
          (kSliderMaxDurationMinutes - kScaleKneeMinutes);
}

/// Minutes at track [position], snapped to 15 and kept within the slider.
int positionToMinutes(double position) {
  final p = position.clamp(0.0, 1.0);
  final double raw = p <= kScaleKneePosition
      ? p / kScaleKneePosition * kScaleKneeMinutes
      : kScaleKneeMinutes +
            (p - kScaleKneePosition) /
                (1 - kScaleKneePosition) *
                (kSliderMaxDurationMinutes - kScaleKneeMinutes);
  return snapToQuarterHour(raw.round())
      .clamp(kMinDurationMinutes, kSliderMaxDurationMinutes);
}

/// Every 15-minute mark on the slider, from the first step to the end.
Iterable<int> scaleTickMinutes() sync* {
  for (
    var m = kDurationStepMinutes;
    m <= kSliderMaxDurationMinutes;
    m += kDurationStepMinutes
  ) {
    yield m;
  }
}
