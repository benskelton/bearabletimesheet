import 'dart:async';

import 'package:bearabletimesheet/platform/text_input_live.dart';
import 'package:material_ui/material_ui.dart';

/// Call from a text field's onTap. On the web, a field can hold Flutter focus
/// while the browser's focus has gone back to the canvas: focus moved to it
/// in code during a pointer event (picking from the Project list moves on to
/// Description), and the browser then refocused the page. Typing goes nowhere
/// and clicking the field does nothing, because it already has focus. When
/// that has happened, drop focus for a frame and take it back, which opens a
/// fresh text input, and keep the caret where the click put it.
/// How long the field stays unfocused while its input is revived.
const reviveDelay = Duration(milliseconds: 50);

Timer? reviveTextInputOnTap(
  FocusNode node,
  TextEditingController controller, {
  bool Function() isLive = browserTextInputLive,
}) {
  if (!node.hasFocus || isLive()) return null;
  final selection = controller.selection;
  node.unfocus();
  // Give the browser a moment to drop the dead input before asking again;
  // refocusing on the very next frame was not always enough.
  return Timer(reviveDelay, () {
    final ctx = node.context;
    if (ctx == null || !ctx.mounted) return;
    node.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final postCtx = node.context;
      if (postCtx == null || !postCtx.mounted) return;
      if (selection.isValid && selection.end <= controller.text.length) {
        controller.selection = selection;
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  });
}
