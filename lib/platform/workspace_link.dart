import 'package:bearabletimesheet/domain/workspace_select.dart';
import 'package:bearabletimesheet/platform/workspace_slug_stash.dart';

/// Capture `?workspace=` before routing, and keep it across a sign-in redirect.
void captureWorkspaceLink(Uri uri) {
  final fromUri = workspaceSlugFromUri(uri);
  if (fromUri != null) {
    rememberBootWorkspaceSlug(fromUri);
    stashWorkspaceSlug(fromUri);
    return;
  }
  rememberBootWorkspaceSlug(takeStashedWorkspaceSlug());
}
