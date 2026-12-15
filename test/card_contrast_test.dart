// Card greys (category, icons) clear WCAG AA on every card face,
// and stay lighter than the description ink.
import 'dart:io';

import 'package:bearabletimesheet/domain/project_colour.dart';
import 'package:bearabletimesheet/motion.dart';
import 'package:bearabletimesheet/widgets/card_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _ratio(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  test('muteOn is AA on card faces and below description ink', () {
    final faces = {
      'chipFace': Paper.chipFace,
      'mist': Paper.mist,
      'entryFace': Paper.entryFace,
      'cool grey-blue': const Color(0xFFF1F5F9),
    };
    for (final MapEntry(:key, :value) in faces.entries) {
      final grey = CardType.muteOn(value);
      final r = _ratio(grey, value);
      // ignore: avoid_print
      print(
        '$key: mute ${_ratio(Paper.mute, value).toStringAsFixed(2)} '
        '-> ${r.toStringAsFixed(2)}, ink ${_ratio(Paper.ink, value).toStringAsFixed(2)}',
      );
      expect(r, greaterThanOrEqualTo(4.5), reason: key);
      expect(r, lessThan(_ratio(Paper.ink, value)), reason: '$key hierarchy');
      final category = CardType.categoryOn(value);
      expect(
        _ratio(category, value),
        greaterThan(r),
        reason: '$key category is darker than the mute grey',
      );
      expect(
        _ratio(category, value),
        lessThan(_ratio(Paper.ink, value)),
        reason: '$key category stays short of the description',
      );
    }
  });

  test('marketing demo card colours match the app', () {
    final css = File('web/site.css').readAsStringSync();
    String prop(String name) {
      final m = RegExp('--$name:\\s*(#[0-9A-Fa-f]{6});').firstMatch(css);
      expect(m, isNotNull, reason: '--$name in site.css');
      return m!.group(1)!.toUpperCase();
    }

    String hex(Color c) =>
        '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    expect(prop('entry'), hex(Paper.entryFace), reason: 'group face');
    expect(prop('chip'), hex(Paper.chipFace), reason: 'item card face');
    expect(prop('card-mute'), hex(CardType.muteOn(Paper.chipFace)));
    expect(
      prop('card-category'),
      hex(CardType.categoryOn(Paper.chipFace)),
      reason: 'category on a logged card',
    );
    expect(prop('ink'), hex(CardType.descriptionInk));
    expect(css, isNot(contains('.try-day-group + .try-day-group')));
    // Demo projects use app palette colours, so their names read as text.
    final html = File('web/home.html').readAsStringSync();
    final edges = RegExp(r'--edge:(#[0-9A-Fa-f]{6})').allMatches(html).toList();
    expect(edges, isNotEmpty);
    final palette = {for (final c in kProjectPalette) hex(Color(c))};
    for (final m in edges) {
      expect(palette, contains(m.group(1)!.toUpperCase()));
    }
  });
}
