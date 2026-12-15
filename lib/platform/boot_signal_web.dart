import 'package:web/web.dart' as web;

/// Event name web/index.html waits for before fading the placeholder.
const bootReadyEvent = 'bt-first-screen';

void dispatchBootReady() {
  web.window.dispatchEvent(web.Event(bootReadyEvent));
}
