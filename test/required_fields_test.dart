import 'package:bearabletimesheet/domain/required_fields.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const p = RequiredField.project;
  const c = RequiredField.category;
  const d = RequiredField.description;

  test('lists empty fields in on-screen order', () {
    expect(missingRequiredFields(project: ' ', category: '', description: ''), [
      p,
      c,
      d,
    ]);
    expect(
      missingRequiredFields(
        project: 'Core',
        category: 'Build',
        description: 'x',
      ),
      isEmpty,
    );
  });

  test('message names exactly what is missing', () {
    expect(missingFieldsMessage([p]), 'Pick a project first.');
    expect(missingFieldsMessage([c]), 'Pick a category first.');
    expect(
      missingFieldsMessage([p, c]),
      'Pick a project and a category first.',
    );
    expect(missingFieldsMessage([d]), 'A description first, if you would.');
    expect(
      missingFieldsMessage([p, d]),
      'Pick a project, then a word of description.',
    );
    expect(
      missingFieldsMessage([p, c, d]),
      'Pick a project and a category, then a word of description.',
    );
  });
}
