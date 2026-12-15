import 'package:web/web.dart' as web;

/// Whether the browser's focus is on a text input (Flutter's hidden editing
/// element). False when Flutter thinks a field is focused but the browser
/// has moved focus to the canvas, so keystrokes go nowhere.
bool browserTextInputLive() {
  final tag = web.document.activeElement?.tagName.toUpperCase();
  return tag == 'INPUT' || tag == 'TEXTAREA';
}
