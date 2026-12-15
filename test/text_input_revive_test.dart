import 'package:bearabletimesheet/widgets/text_input_revive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<(FocusNode, TextEditingController)> pump(WidgetTester tester) async {
    final node = FocusNode();
    final controller = TextEditingController(text: 'Tickets');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(focusNode: node, controller: controller),
        ),
      ),
    );
    node.requestFocus();
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 3);
    return (node, controller);
  }

  testWidgets('a focused field with a dead input refocuses, caret kept', (
    tester,
  ) async {
    final (node, controller) = await pump(tester);
    var lost = false;
    node.addListener(() {
      if (!node.hasFocus) lost = true;
    });
    reviveTextInputOnTap(node, controller, isLive: () => false);
    await tester.pump();
    expect(lost, isTrue);
    await tester.pump(reviveDelay);
    await tester.pump();
    expect(node.hasFocus, isTrue);
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
  });

  testWidgets('a live input is left alone', (tester) async {
    final (node, controller) = await pump(tester);
    var lost = false;
    node.addListener(() {
      if (!node.hasFocus) lost = true;
    });
    reviveTextInputOnTap(node, controller, isLive: () => true);
    await tester.pump();
    expect(lost, isFalse);
    expect(node.hasFocus, isTrue);
  });

  testWidgets('unmounting before reviveDelay is a safe no-op', (tester) async {
    final (node, controller) = await pump(tester);
    reviveTextInputOnTap(node, controller, isLive: () => false);
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    node.dispose();
    controller.dispose();
    await tester.pump(reviveDelay);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
