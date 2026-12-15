import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normaliseName', () {
    test('folds case', () {
      expect(normaliseName('Le PRoj'), 'leproj');
      expect(normaliseName('ÉTÉ'), 'été');
      expect(normaliseName('Straße'), normaliseName('STRASSE'));
      expect(normaliseName('ΟΔΟΣ'), normaliseName('οδος'));
      expect(normaliseName('οδός'), isNot(normaliseName('οδοσ')));
    });

    test('drops whitespace of every kind', () {
      expect(normaliseName('le  proj'), 'leproj');
      expect(normaliseName('le\tproj\n'), 'leproj');
      expect(normaliseName('le\u00A0proj\u3000'), 'leproj');
    });

    test('drops punctuation and symbols', () {
      expect(normaliseName('le-proj'), 'leproj');
      expect(normaliseName('LE  PROJ!'), 'leproj');
      expect(normaliseName('(Le) "Proj", £5 & co.'), 'leproj5co');
      expect(normaliseName('Kettle ☕ governance'), 'kettlegovernance');
      expect(normaliseName('a_b/c\\\\d·e'), 'abcde');
    });

    test('drops control and format characters', () {
      expect(normaliseName('le\u0000pr\u0007oj'), 'leproj');
      expect(normaliseName('le\u200Bproj\u200D'), 'leproj');
    });

    test('keeps letters and digits in any script', () {
      expect(normaliseName('Проект 2'), 'проект2');
      expect(normaliseName('项目 一'), '项目一');
      expect(normaliseName('مشروع ٣'), 'مشروع٣');
      expect(normaliseName('परियोजना'), 'परियोजना');
      expect(normaliseName('Q3 2026'), 'q32026');
    });

    test('empty after normalising', () {
      expect(normaliseName(''), '');
      expect(normaliseName('  !?--  '), '');
      expect(normaliseName('☕✨'), '');
    });
  });

  group('similarName', () {
    const existing = [
      (id: 'p1', name: 'Le PRoj'),
      (id: 'p2', name: 'Internal'),
    ];

    test('finds the clash and names it', () {
      expect(similarName(existing, 'le-proj')?.name, 'Le PRoj');
      expect(similarName(existing, 'LE  PROJ!')?.id, 'p1');
      expect(similarName(existing, 'Ledger'), isNull);
    });

    test('leaves out the item being edited', () {
      expect(similarName(existing, 'le proj', editingId: 'p1'), isNull);
      expect(similarName(existing, 'INTERNAL', editingId: 'p1')?.id, 'p2');
    });

    test('an empty key clashes with nothing', () {
      expect(similarName([(id: 'x', name: '!!')], '??'), isNull);
    });
  });

  group('nameProblem', () {
    const existing = [(id: 'p1', name: 'Le PRoj')];

    test('nothing typed is not yet a problem', () {
      expect(nameProblem('', existing), isNull);
      expect(nameProblem('   ', existing), isNull);
    });

    test('no letters or digits', () {
      expect(nameProblem('--!', existing), Copy.nameNeedsLetters);
    });

    test('names the clashing item', () {
      expect(
        nameProblem('le-proj', existing),
        'Already got one of those: "Le PRoj".',
      );
      expect(nameProblem('le-proj', existing, editingId: 'p1'), isNull);
      expect(nameProblem('Ledger', existing), isNull);
    });
  });
}
