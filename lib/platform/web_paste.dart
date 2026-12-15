import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Paste keystrokes Flutter would otherwise swallow.
///
/// On the web, [PasteTextIntent] handles Ctrl/Cmd+V, then reads the clipboard
/// with an API the browser refuses. The key never reaches the field. Mapping
/// those chords to [DoNothingAndStopPropagationIntent] reports them unhandled,
/// so the browser pastes into the field itself. Other platforms keep Flutter's
/// paste, which reads the clipboard without that refusal.
const Map<ShortcutActivator, Intent> webPastePassthrough = {
  SingleActivator(LogicalKeyboardKey.keyV, control: true):
      DoNothingAndStopPropagationIntent(),
  SingleActivator(LogicalKeyboardKey.keyV, meta: true):
      DoNothingAndStopPropagationIntent(),
  SingleActivator(LogicalKeyboardKey.insert, shift: true):
      DoNothingAndStopPropagationIntent(),
};

/// True when [node] (or the primary focus) is a text field, or contains one.
bool editingFieldFocused([FocusNode? node]) {
  final context = (node ?? FocusManager.instance.primaryFocus)?.context;
  if (context == null || !context.mounted) return false;
  if (context.widget is EditableText) return true;
  if (context.findAncestorWidgetOfExactType<EditableText>() != null) {
    return true;
  }
  var found = false;
  void visit(Element element) {
    if (found) return;
    if (element.widget is EditableText) {
      found = true;
      return;
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);
  return found;
}

/// Lets every text field take a paste. On the web, also turns the browser
/// menu back on while a field is focused, so a right-click Paste is the
/// browser's. Elsewhere the menu stays off, and a long-press on a button
/// does not open Back/Reload.
class WebPaste extends StatefulWidget {
  const WebPaste({super.key, required this.child});

  final Widget child;

  @override
  State<WebPaste> createState() => _WebPasteState();
}

class _WebPasteState extends State<WebPaste> {
  var _menuForField = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) return;
    FocusManager.instance.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onFocus());
  }

  @override
  void dispose() {
    if (kIsWeb) {
      FocusManager.instance.removeListener(_onFocus);
      if (_menuForField) BrowserContextMenu.disableContextMenu();
    }
    super.dispose();
  }

  void _onFocus() {
    final editing = editingFieldFocused();
    if (editing == _menuForField) return;
    _menuForField = editing;
    if (editing) {
      BrowserContextMenu.enableContextMenu();
    } else {
      BrowserContextMenu.disableContextMenu();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return widget.child;
    return Shortcuts(shortcuts: webPastePassthrough, child: widget.child);
  }
}
