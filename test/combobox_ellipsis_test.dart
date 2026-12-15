import 'package:bearabletimesheet/domain/ranking.dart';
import 'package:bearabletimesheet/widgets/ranked_combobox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final width in [375.0, 412.0]) {
    testWidgets(
      'a long project name starts with an ellipsis at ${width.toInt()}',
      (tester) async {
        tester.view.physicalSize = Size(width, 812);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const name = 'Meridian ERP Upgrade';
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 180,
                  child: RankedCombobox(
                    label: 'Project',
                    items: rankPickerItems([
                      RankedItem(id: 'm', name: name, usageCount: 1),
                    ]),
                    focusNode: FocusNode(),
                    controller: TextEditingController(text: name),
                    onSelected: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final ellipsized = find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data == name &&
              widget.overflow == TextOverflow.ellipsis &&
              widget.maxLines == 1,
        );
        expect(ellipsized, findsOneWidget);
      },
    );
  }
}
