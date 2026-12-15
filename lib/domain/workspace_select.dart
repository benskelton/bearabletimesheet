/// Pure helpers for picking which membership to open.
library;

import 'package:bearabletimesheet/domain/models.dart';

/// Query parameter on invite / sign-in links (`?workspace=<slug>`).
const kWorkspaceQueryParam = 'workspace';

/// Read a workspace slug from a URI (invite deep link).
String? workspaceSlugFromUri(Uri uri) {
  final value = uri.queryParameters[kWorkspaceQueryParam];
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Keep `?workspace=` when a redirect changes path. Other query keys are dropped.
String locationWithWorkspaceQuery(String path, Uri uri) {
  final slug = workspaceSlugFromUri(uri);
  if (slug == null) return path;
  return Uri(
    path: path,
    queryParameters: {kWorkspaceQueryParam: slug},
  ).toString();
}

/// Slug captured at startup, before the router can strip the query.
String? _bootSlug;

/// Remember a slug for this page load. Empty clears it.
void rememberBootWorkspaceSlug(String? slug) {
  final trimmed = slug?.trim() ?? '';
  _bootSlug = trimmed.isEmpty ? null : trimmed;
}

/// URL slug, else the slug captured before routing.
String? currentWorkspaceSlug(Uri uri) {
  return workspaceSlugFromUri(uri) ?? _bootSlug;
}

/// Which tenant to open, or null when the workspace picker should show.
///
/// Rules: honour an explicit [current] selection; else match [querySlug] to a
/// membership slug (a link beats a remembered workspace); else reopen
/// [lastTenantId] when it is still a membership, so a refresh stays put;
/// else auto-select when there is exactly one membership; else null (picker).
/// A fresh sign-in with no remembered workspace still shows the picker.
String? resolveSelectedTenantId({
  required List<Membership> memberships,
  String? querySlug,
  String? current,
  String? lastTenantId,
}) {
  if (memberships.isEmpty) return null;
  if (current != null &&
      current.isNotEmpty &&
      memberships.any((m) => m.tenantId == current)) {
    return current;
  }
  final slug = querySlug?.trim();
  if (slug != null && slug.isNotEmpty) {
    for (final m in memberships) {
      if (m.slug == slug) return m.tenantId;
    }
  }
  final remembered = lastTenantId?.trim();
  if (remembered != null &&
      remembered.isNotEmpty &&
      memberships.any((m) => m.tenantId == remembered)) {
    return remembered;
  }
  if (memberships.length == 1) return memberships.first.tenantId;
  return null;
}
