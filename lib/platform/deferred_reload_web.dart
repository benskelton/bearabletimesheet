import 'package:web/web.dart' as web;

/// sessionStorage flag so a stale deferred chunk only forces one reload.
const deferredReloadGuardKey = 'bearable.deferredReload';

var _memoryTried = false;

bool deferredReloadAlreadyTried() {
  try {
    return web.window.sessionStorage.getItem(deferredReloadGuardKey) == '1';
  } catch (_) {
    return _memoryTried;
  }
}

void markDeferredReloadTried() {
  _memoryTried = true;
  try {
    web.window.sessionStorage.setItem(deferredReloadGuardKey, '1');
  } catch (_) {}
}

void clearDeferredReloadTried() {
  _memoryTried = false;
  try {
    web.window.sessionStorage.removeItem(deferredReloadGuardKey);
  } catch (_) {}
}

void reloadPageForDeferredLoad() {
  try {
    web.window.location.reload();
  } catch (_) {}
}
