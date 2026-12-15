import 'package:bearabletimesheet/domain/workspace_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('spectrum presets with unique ids', () {
    expect(WorkspaceThemes.presets, hasLength(10));
    final ids = WorkspaceThemes.ids;
    expect(ids.toSet(), hasLength(10));
    expect(ids, contains(WorkspaceThemes.defaultId));
    expect(
      ids,
      containsAll([
        'classic',
        'coral',
        'amber',
        'sage',
        'ocean',
        'sky',
        'violet',
        'rose',
        'fog',
        'graphite',
      ]),
    );
    expect(WorkspaceThemes.byId(null), PaperPalette.classic);
    expect(WorkspaceThemes.byId('nope'), PaperPalette.classic);
    expect(WorkspaceThemes.byId('coral').label, 'Coral');
    expect(WorkspaceThemes.isKnownId('sage'), isTrue);
    expect(WorkspaceThemes.isKnownId('fog'), isTrue);
    expect(WorkspaceThemes.isKnownId('graphite'), isTrue);
    expect(WorkspaceThemes.isKnownId('neon'), isFalse);
    expect(WorkspaceThemes.isKnownId('honey'), isFalse);
  });

  test('each preset keeps paper-family brand colours distinct from ink', () {
    for (final p in WorkspaceThemes.presets) {
      expect(p.clay, isNot(p.ink));
      expect(p.ochre, isNot(p.canvas));
      expect(p.clay.toARGB32(), isNot(p.ochre.toARGB32()));
    }
  });

  test('fog is light and graphite is dark with readable ink', () {
    final fog = WorkspaceThemes.byId('fog');
    final graphite = WorkspaceThemes.byId('graphite');
    expect(fog.isDark, isFalse);
    expect(graphite.isDark, isTrue);
    expect(fog.canvas.computeLuminance(), greaterThan(0.5));
    expect(graphite.canvas.computeLuminance(), lessThan(0.2));
    expect(fog.ink.computeLuminance(), lessThan(fog.canvas.computeLuminance()));
    expect(
      graphite.ink.computeLuminance(),
      greaterThan(graphite.canvas.computeLuminance()),
    );
  });

  test('branding fromMap defaults and sanitizes', () {
    final empty = WorkspaceBranding.fromMap(null);
    expect(empty.themePresetId, WorkspaceThemes.defaultId);
    expect(empty.iconUrl, isNull);
    expect(empty.palette.id, 'classic');

    final loaded = WorkspaceBranding.fromMap({
      'themePresetId': 'amber',
      'iconUrl': 'https://example.test/icon.png',
      'iconPath': 'tenants/t1/icon.png',
    });
    expect(loaded.themePresetId, 'amber');
    expect(loaded.iconUrl, 'https://example.test/icon.png');
    expect(loaded.palette.label, 'Amber');

    final bad = WorkspaceBranding.fromMap({'themePresetId': 'laser'});
    expect(bad.themePresetId, 'classic');
  });

  test('palette theme extension copyWith and lerp', () {
    final a = PaperPalette.classic;
    final b = WorkspaceThemes.byId('rose');
    expect(a.copyWith(clay: b.clay).clay, b.clay);
    expect(a.lerp(b, 0.2), same(a));
    expect(a.lerp(b, 0.8), same(b));
    expect(a.lerp(null, 0.9), same(a));
  });

  test('cssHex is an uppercase page colour', () {
    expect(cssHex(PaperPalette.classic.canvas), '#F3EEE4');
    expect(cssHex(WorkspaceThemes.byId('graphite').canvas), '#1A1A1C');
    expect(cssHex(WorkspaceThemes.byId('graphite').ink), isNot('#1A1A1C'));
  });

  test('cached preset covers the gap before branding loads', () {
    expect(
      paletteBeforeBranding(
        tenantReady: false,
        loaded: PaperPalette.classic,
        cachedPresetId: 'graphite',
      ).id,
      'graphite',
    );
    expect(
      paletteBeforeBranding(
        tenantReady: true,
        loaded: null,
        cachedPresetId: 'amber',
      ).id,
      'amber',
    );
    expect(
      paletteBeforeBranding(
        tenantReady: true,
        loaded: WorkspaceThemes.byId('sage'),
        cachedPresetId: 'amber',
      ).id,
      'sage',
    );
    expect(
      paletteBeforeBranding(
        tenantReady: true,
        loaded: null,
        cachedPresetId: 'neon',
      ).id,
      'classic',
    );
    expect(
      paletteBeforeBranding(
        tenantReady: false,
        loaded: null,
        cachedPresetId: null,
      ).id,
      'classic',
    );
  });

  test('header mark stays empty while a custom icon may still be loading', () {
    final ready = headerMark(
      brandingSettled: true,
      loaded: 'https://example.test/icon.png',
      cached: null,
    );
    expect(ready.showBear, isFalse);
    expect(ready.imageUrl, 'https://example.test/icon.png');

    final none = headerMark(
      brandingSettled: true,
      loaded: '  ',
      cached: 'https://example.test/icon.png',
    );
    expect(none.showBear, isTrue);
    expect(none.imageUrl, isNull);

    final remembered = headerMark(
      brandingSettled: false,
      loaded: null,
      cached: ' https://example.test/icon.png ',
    );
    expect(remembered.showBear, isFalse);
    expect(remembered.imageUrl, 'https://example.test/icon.png');

    final knownNone = headerMark(
      brandingSettled: false,
      loaded: null,
      cached: '',
    );
    expect(knownNone.showBear, isTrue);
    expect(knownNone.imageUrl, isNull);

    // Not learned yet: do not fill the slot with the bear.
    expect(
      headerMark(brandingSettled: false, loaded: null, cached: null),
      HeaderMark.empty,
    );
  });

  test('unsettled branding does not cover the cached preset', () {
    expect(
      paletteBeforeBranding(
        tenantReady: true,
        loaded: PaperPalette.classic,
        cachedPresetId: 'graphite',
        brandingSettled: false,
      ).id,
      'graphite',
    );
    expect(
      paletteBeforeBranding(
        tenantReady: true,
        loaded: PaperPalette.classic,
        cachedPresetId: null,
        brandingSettled: false,
      ).id,
      'classic',
    );
  });
}
