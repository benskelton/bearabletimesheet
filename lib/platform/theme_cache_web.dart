import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:web/web.dart' as web;

/// Keys read by the blocking script in web/index.html. Keep them in sync.
const themePresetStorageKey = 'bearable.themePresetId';
const themeCanvasStorageKey = 'bearable.themeCanvas';
const themeInkStorageKey = 'bearable.themeInk';

/// Resolved colours for the boot placeholder, as JSON. Read by the head
/// script in web/index.html before first paint.
const themeColoursStorageKey = 'bearable.theme';

/// Last workspace mark. Empty string: the workspace has none. Absent: unknown.
/// Read by the boot script in web/index.html before first paint.
const workspaceIconStorageKey = 'bearable.workspaceIcon';

String? _remembered;
String? _painted;

/// The colours the placeholder paints: page and header background, text,
/// the wash stops and the spinner.
String themeColoursJson(PaperPalette p) =>
    '{"canvas":"${cssHex(p.canvas)}","ink":"${cssHex(p.ink)}",'
    '"chipFace":"${cssHex(p.chipFace)}","mist":"${cssHex(p.mist)}",'
    '"accent":"${cssHex(p.clay)}","header":"${cssHex(p.canvas)}"}';

String? readCachedThemePresetId() {
  try {
    final id = web.window.localStorage.getItem(themePresetStorageKey);
    if (!WorkspaceThemes.isKnownId(id)) return null;
    return id;
  } catch (_) {
    return null;
  }
}

/// Match the document behind the canvas to [palette]. A route change can
/// clear a frame; the stylesheet default is Classic, which would show
/// through unless these variables already name the selected preset.
void paintThemeSurface(PaperPalette palette) {
  final json = themeColoursJson(palette);
  if (_painted == json) return;
  try {
    final root = web.document.documentElement as web.HTMLElement?;
    if (root == null) return;
    root.style.setProperty('--bt-canvas', cssHex(palette.canvas));
    root.style.setProperty('--bt-ink', cssHex(palette.ink));
    root.style.setProperty('--bt-chip', cssHex(palette.chipFace));
    root.style.setProperty('--bt-mist', cssHex(palette.mist));
    root.style.setProperty('--bt-accent', cssHex(palette.clay));
    root.style.setProperty('--bt-header', cssHex(palette.canvas));
    web.document
        .querySelector('meta[name="theme-color"]')
        ?.setAttribute('content', cssHex(palette.canvas));
    _painted = json;
  } catch (_) {
    // Private mode or a blocked DOM: the stylesheet default stands.
  }
}

/// Remember the resolved workspace theme so the next refresh paints it
/// before Firestore branding loads. Called when the tenant document has
/// settled; a no-op when nothing changed.
void rememberWorkspaceTheme(PaperPalette palette) {
  final json = themeColoursJson(palette);
  final key = '${palette.id}|$json';
  if (_remembered == key) return;
  try {
    final storage = web.window.localStorage;
    storage.setItem(themePresetStorageKey, palette.id);
    storage.setItem(themeCanvasStorageKey, cssHex(palette.canvas));
    storage.setItem(themeInkStorageKey, cssHex(palette.ink));
    storage.setItem(themeColoursStorageKey, json);
    _remembered = key;
  } catch (_) {
    // Private mode or a blocked storage API: the next load uses the default.
  }
}

String? _rememberedIcon;

/// The icon URL from the last settled branding, so a refresh can leave the
/// header slot empty (or start the custom image) before Firestore answers.
/// Pass null or blank when the workspace has no custom mark.
void rememberWorkspaceIcon(String? iconUrl) {
  final value = iconUrl?.trim() ?? '';
  if (_rememberedIcon == value) return;
  try {
    web.window.localStorage.setItem(workspaceIconStorageKey, value);
    _rememberedIcon = value;
  } catch (_) {
    // Same as the theme: the next load uses whatever was already stored.
  }
}

String? readCachedWorkspaceIconUrl() {
  try {
    return web.window.localStorage.getItem(workspaceIconStorageKey);
  } catch (_) {
    return null;
  }
}

void forgetWorkspaceIcon() {
  _rememberedIcon = null;
  try {
    web.window.localStorage.removeItem(workspaceIconStorageKey);
  } catch (_) {
    // The boot placeholder will keep the previous mark until it can be cleared.
  }
}
