import 'package:web/web.dart' as web;

void openUrl(String url) {
  web.window.open(url, '_blank');
}

/// Same-tab navigation out of the Flutter shell (e.g. static marketing `/`).
void navigateSameTab(String url) {
  web.window.location.assign(url);
}
