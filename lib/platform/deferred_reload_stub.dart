/// VM and tests have no page to reload.
const deferredReloadGuardKey = 'bearable.deferredReload';

bool deferredReloadAlreadyTried() => false;

void markDeferredReloadTried() {}

void clearDeferredReloadTried() {}

void reloadPageForDeferredLoad() {}
