import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _ratio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('A new thing card text and inputs meet WCAG on every preset', () {
    for (final p in WorkspaceThemes.presets) {
      final face = p.composeFace;
      // Body text and field values: AA for normal text.
      expect(_ratio(p.ink, face), greaterThanOrEqualTo(4.5), reason: p.id);
      // Labels and hints in the muted ink: AA for large / UI text.
      expect(_ratio(p.mute, face), greaterThanOrEqualTo(3), reason: p.id);
      // The card stands off the page: brighter on light schemes, lifted on
      // dark ones.
      expect(face, isNot(p.canvas), reason: p.id);
      expect(
        face.computeLuminance(),
        p.isDark
            ? greaterThan(p.entryFace.computeLuminance())
            : greaterThan(p.canvas.computeLuminance()),
        reason: p.id,
      );
    }
  });
}
