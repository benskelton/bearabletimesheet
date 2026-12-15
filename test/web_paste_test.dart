import 'package:bearabletimesheet/platform/web_paste.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('paste chords are handed to the field', () {
    expect(
      webPastePassthrough[const SingleActivator(
        LogicalKeyboardKey.keyV,
        control: true,
      )],
      isA<DoNothingAndStopPropagationIntent>(),
    );
    expect(
      webPastePassthrough[const SingleActivator(
        LogicalKeyboardKey.keyV,
        meta: true,
      )],
      isA<DoNothingAndStopPropagationIntent>(),
    );
    expect(
      webPastePassthrough[const SingleActivator(
        LogicalKeyboardKey.insert,
        shift: true,
      )],
      isA<DoNothingAndStopPropagationIntent>(),
    );
  });

  testWidgets('a focused text field is recognised; a button is not', (
    tester,
  ) async {
    final field = FocusNode();
    final button = FocusNode();
    addTearDown(field.dispose);
    addTearDown(button.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextField(focusNode: field),
              TextButton(focusNode: button, onPressed: () {}, child: const Text('Go')),
            ],
          ),
        ),
      ),
    );
    field.requestFocus();
    await tester.pump();
    expect(editingFieldFocused(), isTrue);
    button.requestFocus();
    await tester.pump();
    expect(editingFieldFocused(), isFalse);
  });
}
