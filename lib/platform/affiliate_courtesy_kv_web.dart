import 'package:web/web.dart' as web;

String? readAffiliateCourtesyKv(String key) {
  try {
    return web.window.localStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

void writeAffiliateCourtesyKv(String key, String value) {
  try {
    web.window.localStorage.setItem(key, value);
  } catch (_) {
    // Private mode or a blocked storage API: the courtesy can show again.
  }
}
