import 'package:bearabletimesheet/copy.dart';
import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/widgets/ranked_combobox.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Enter selects the most-used matching project', (tester) async {
    String? selectedId;
    final items = rankPickerItems([
      RankedItem(id: 'extra', name: 'Bake Extra', usageCount: 1),
      RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: items,
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Bake');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    expect(selectedId, 'core');
    expect(
      tester
          .widget<TextField>(find.byType(TextField))
          .enableIMEPersonalizedLearning,
      isFalse,
    );
  });

  testWidgets('Tab commits the current typeahead match', (tester) async {
    String? selectedId;
    final items = rankPickerItems([
      RankedItem(id: 'extra', name: 'Bake Extra', usageCount: 1),
      RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: items,
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Bake');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selectedId, 'core');
  });

  testWidgets('Tab on no match clears the pick', (tester) async {
    String? selectedId = 'core';
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: rankPickerItems([
              RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
            ]),
            focusNode: focus,
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selectedId, isNull);
    expect(focus.hasFocus, isTrue);
  });

  testWidgets('typeahead with no match says as much', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: rankPickerItems([
              RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
            ]),
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text(Copy.noMatch), findsOneWidget);
  });

  testWidgets('arrow keys mark the highlighted typeahead option', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: rankPickerItems([
              RankedItem(id: 'extra', name: 'Bake Extra', usageCount: 1),
              RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
            ]),
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Bake');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('highlight-core')), findsOneWidget);
    expect(find.byKey(const ValueKey('highlight-extra')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.byKey(const ValueKey('highlight-core')), findsNothing);
    expect(find.byKey(const ValueKey('highlight-extra')), findsOneWidget);
  });

  testWidgets('Tab commits the highlighted typeahead option', (tester) async {
    String? selectedId;
    final items = rankPickerItems([
      RankedItem(id: 'extra', name: 'Bake Extra', usageCount: 1),
      RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: items,
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Bake');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selectedId, 'extra');
  });

  testWidgets('Tab keeps an exact name over a longer prefix match', (
    tester,
  ) async {
    String? selectedId;
    final items = rankPickerItems([
      RankedItem(id: 'sys', name: 'Design System', usageCount: 9),
      RankedItem(id: 'des', name: 'Design', usageCount: 1),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: items,
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Design');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selectedId, 'des');
  });

  testWidgets('Tab after a query change commits the new best match', (
    tester,
  ) async {
    String? selectedId;
    final items = rankPickerItems([
      RankedItem(id: 'sys', name: 'Design System', usageCount: 9),
      RankedItem(id: 'des', name: 'Design', usageCount: 1),
      RankedItem(id: 'ext', name: 'Design Extra', usageCount: 2),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: items,
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Des');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Design');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(selectedId, 'des');
  });

  testWidgets('focus selects the primed project name', (tester) async {
    final focus = FocusNode();
    final controller = TextEditingController(text: 'Bake Core');
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: rankPickerItems([
              RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
            ]),
            focusNode: focus,
            controller: controller,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    expect(controller.selection.baseOffset, 0);
    expect(controller.selection.extentOffset, 'Bake Core'.length);
  });

  testWidgets('typing an exact name commits without Tab', (tester) async {
    String? selectedId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Project',
            items: rankPickerItems([
              RankedItem(id: 'extra', name: 'Bake Extra', usageCount: 1),
              RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
            ]),
            focusNode: FocusNode(),
            controller: TextEditingController(),
            onSelected: (item) => selectedId = item?.id,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Bake Extra');
    await tester.pump();
    expect(selectedId, 'extra');
  });

  testWidgets('blur commits a typeahead prefix match', (tester) async {
    String? selectedId;
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              RankedCombobox(
                label: 'Project',
                items: rankPickerItems([
                  RankedItem(id: 'extra', name: 'Bake Extra', usageCount: 1),
                  RankedItem(id: 'core', name: 'Bake Core', usageCount: 9),
                ]),
                focusNode: focus,
                controller: TextEditingController(),
                onSelected: (item) => selectedId = item?.id,
              ),
              TextField(key: const ValueKey('other'), focusNode: FocusNode()),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'Bake E');
    await tester.pump();
    expect(selectedId, isNull);
    await tester.tap(find.byKey(const ValueKey('other')));
    await tester.pump();
    expect(selectedId, 'extra');
  });

  group('combo box', () {
    late List<RankedItem> items;
    late TextEditingController controller;
    late FocusNode focus;
    String? selectedId;

    Future<void> pump(WidgetTester tester) async {
      items = rankPickerItems([
        RankedItem(id: 'core', name: 'Core', usageCount: 3),
        RankedItem(id: 'jr', name: 'JR Hartley & Co', usageCount: 2),
        RankedItem(id: 'int', name: 'Internal', usageCount: 1),
      ]);
      controller = TextEditingController();
      focus = FocusNode();
      selectedId = null;
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                RankedCombobox(
                  label: 'Project',
                  items: items,
                  focusNode: focus,
                  controller: controller,
                  onSelected: (item) => selectedId = item?.id,
                ),
                const TextField(key: ValueKey('elsewhere')),
              ],
            ),
          ),
        ),
      );
    }

    testWidgets('a click lists every option, even with a pick', (tester) async {
      await pump(tester);
      controller.text = 'Core';
      await tester.tap(find.byKey(const ValueKey('project')));
      await tester.pump();
      for (final id in ['core', 'jr', 'int']) {
        expect(find.byKey(ValueKey(id)), findsOneWidget, reason: id);
      }
    });

    testWidgets('typing filters, case-insensitive contains', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('project')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('project')), 'HART');
      await tester.pump();
      expect(find.byKey(const ValueKey('jr')), findsOneWidget);
      expect(find.byKey(const ValueKey('core')), findsNothing);
      expect(find.byKey(const ValueKey('int')), findsNothing);
    });

    testWidgets('arrows and Enter pick from the full list', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('project')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(selectedId, 'jr');
      expect(controller.text, 'JR Hartley & Co');
    });


    testWidgets('focus on an empty field lists every option', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('project')));
      await tester.pump();
      for (final id in ['core', 'jr', 'int']) {
        expect(find.byKey(ValueKey(id)), findsOneWidget, reason: id);
      }
    });

    testWidgets('text naming nothing is cleared on blur', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('project')));
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('project')), 'zzz');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('elsewhere')));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(selectedId, isNull);
    });
  });

  testWidgets('an empty list opens with a clear message', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RankedCombobox(
            label: 'Category',
            items: const [],
            focusNode: focus,
            controller: TextEditingController(),
            emptyListLabel: Copy.noCategories,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('category')));
    await tester.pump();
    expect(find.text(Copy.noCategories), findsOneWidget);
  });
}
