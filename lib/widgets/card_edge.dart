import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Dashed rounded-rectangle outline: a suggestion, not a record. Drawn
/// inside the bounds, so a thicker stroke never changes the card's size.
class DashedRRectPainter extends CustomPainter {
  const DashedRRectPainter({
    required this.colour,
    this.radius = 12,
    this.dash = 5,
    this.gap = 4,
    this.strokeWidth = 1,
  });

  final Color colour;
  final double radius;
  final double dash;
  final double gap;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final half = strokeWidth / 2;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        half,
        half,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = colour;
    for (final ui.PathMetric metric
        in (Path()..addRRect(rrect)).computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + dash), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(DashedRRectPainter old) =>
      old.colour != colour ||
      old.radius != radius ||
      old.dash != dash ||
      old.gap != gap ||
      old.strokeWidth != strokeWidth;
}
