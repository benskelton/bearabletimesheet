import 'package:bearabletimesheet/domain/workspace_theme.dart';

/// VM and tests have no page cache. Web reads localStorage.
String? readCachedThemePresetId() => null;

void paintThemeSurface(PaperPalette palette) {}

void rememberWorkspaceTheme(PaperPalette palette) {}

/// Null: not learned. `''`: no custom mark. Otherwise the icon URL.
String? readCachedWorkspaceIconUrl() => null;

void rememberWorkspaceIcon(String? iconUrl) {}

void forgetWorkspaceIcon() {}
