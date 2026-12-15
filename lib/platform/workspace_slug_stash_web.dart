import 'package:web/web.dart' as web;

/// Bridges a Google redirect that returns without `?workspace=`.
const workspaceSlugStorageKey = 'bearable.workspaceSlug';

void stashWorkspaceSlug(String slug) {
  try {
    web.window.sessionStorage.setItem(workspaceSlugStorageKey, slug);
  } catch (_) {
    // Private mode: the in-memory copy still covers this page load.
  }
}

/// Read and clear. One navigation only, so a later visit is not stuck.
String? takeStashedWorkspaceSlug() {
  try {
    final storage = web.window.sessionStorage;
    final raw = storage.getItem(workspaceSlugStorageKey);
    storage.removeItem(workspaceSlugStorageKey);
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  } catch (_) {
    return null;
  }
}
