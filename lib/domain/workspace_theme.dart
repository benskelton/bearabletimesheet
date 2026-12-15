import 'package:bearabletimesheet/domain/currency.dart';
import 'package:material_ui/material_ui.dart';

/// Paper-compatible colour tokens for a workspace theme.
@immutable
class PaperPalette extends ThemeExtension<PaperPalette> {
  const PaperPalette({
    required this.id,
    required this.label,
    required this.canvas,
    required this.ink,
    required this.mute,
    required this.rule,
    required this.clay,
    required this.ochre,
    required this.mist,
    required this.success,
    required this.warning,
    required this.chipFace,
    required this.entryFace,
    required this.paletteWell,
    required this.ledgerWell,
    required this.boardShadow,
    required this.successSoft,
  });

  final String id;
  final String label;
  final Color canvas;
  final Color ink;
  final Color mute;
  final Color rule;
  final Color clay;
  final Color ochre;
  final Color mist;
  final Color success;
  final Color warning;
  final Color chipFace;
  final Color entryFace;
  final Color paletteWell;
  final Color ledgerWell;
  final Color boardShadow;
  final Color successSoft;

  /// Whether the canvas reads as a dark surface (ink is light).
  bool get isDark => canvas.computeLuminance() < 0.45;

  /// The "A new thing" card: a step brighter than the entry face on light
  /// schemes, lifted a touch on dark ones, so it stands off the page.
  Color get composeFace =>
      Color.lerp(entryFace, const Color(0xFFFFFFFF), isDark ? 0.08 : 0.6)!;

  /// Default Paper — ochre / clay on warm canvas.
  static const classic = PaperPalette(
    id: 'classic',
    label: 'Classic',
    canvas: Color(0xFFF3EEE4),
    ink: Color(0xFF2A241C),
    mute: Color(0xFF7A7166),
    rule: Color(0xFFD8D0C4),
    clay: Color(0xFF8C4A32),
    ochre: Color(0xFFC4A06A),
    mist: Color(0xFFE8E1D4),
    success: Color(0xFF4A7C56),
    warning: Color(0xFF9E3F36),
    chipFace: Color(0xFFEFE6D8),
    entryFace: Color(0xFFF6F1E9),
    paletteWell: Color(0xFFEDE5D5),
    ledgerWell: Color(0xFFE5EAE4),
    boardShadow: Color(0xFF3D3428),
    successSoft: Color(0xFF5A8F66),
  );

  @override
  PaperPalette copyWith({
    String? id,
    String? label,
    Color? canvas,
    Color? ink,
    Color? mute,
    Color? rule,
    Color? clay,
    Color? ochre,
    Color? mist,
    Color? success,
    Color? warning,
    Color? chipFace,
    Color? entryFace,
    Color? paletteWell,
    Color? ledgerWell,
    Color? boardShadow,
    Color? successSoft,
  }) {
    return PaperPalette(
      id: id ?? this.id,
      label: label ?? this.label,
      canvas: canvas ?? this.canvas,
      ink: ink ?? this.ink,
      mute: mute ?? this.mute,
      rule: rule ?? this.rule,
      clay: clay ?? this.clay,
      ochre: ochre ?? this.ochre,
      mist: mist ?? this.mist,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      chipFace: chipFace ?? this.chipFace,
      entryFace: entryFace ?? this.entryFace,
      paletteWell: paletteWell ?? this.paletteWell,
      ledgerWell: ledgerWell ?? this.ledgerWell,
      boardShadow: boardShadow ?? this.boardShadow,
      successSoft: successSoft ?? this.successSoft,
    );
  }

  @override
  PaperPalette lerp(ThemeExtension<PaperPalette>? other, double t) {
    if (other is! PaperPalette) return this;
    if (t < 0.5) return this;
    return other;
  }
}

/// Spectrum-spanning Paper presets (warm → cool → greyscale).
abstract final class WorkspaceThemes {
  static const defaultId = 'classic';

  static const List<PaperPalette> presets = [
    PaperPalette.classic,
    // Warm coral — red-orange accent on blush paper.
    PaperPalette(
      id: 'coral',
      label: 'Coral',
      canvas: Color(0xFFF6EEEA),
      ink: Color(0xFF2A1E1C),
      mute: Color(0xFF7A6864),
      rule: Color(0xFFDCCFC8),
      clay: Color(0xFFB04838),
      ochre: Color(0xFFE09878),
      mist: Color(0xFFEADFD8),
      success: Color(0xFF4A7C56),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFF0E4DC),
      entryFace: Color(0xFFF8F2EC),
      paletteWell: Color(0xFFEDE0D8),
      ledgerWell: Color(0xFFE5EAE4),
      boardShadow: Color(0xFF3D302C),
      successSoft: Color(0xFF5A8F66),
    ),
    // Amber — golden honey accents.
    PaperPalette(
      id: 'amber',
      label: 'Amber',
      canvas: Color(0xFFF7F1E4),
      ink: Color(0xFF2A2418),
      mute: Color(0xFF7A7060),
      rule: Color(0xFFE0D4BE),
      clay: Color(0xFF9A6820),
      ochre: Color(0xFFD4B060),
      mist: Color(0xFFEFE4D0),
      success: Color(0xFF4A7C56),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFF2E8D4),
      entryFace: Color(0xFFF9F4EA),
      paletteWell: Color(0xFFF0E6D2),
      ledgerWell: Color(0xFFE5EAE4),
      boardShadow: Color(0xFF3D3428),
      successSoft: Color(0xFF5A8F66),
    ),
    // Sage — leafy green on cool paper.
    PaperPalette(
      id: 'sage',
      label: 'Sage',
      canvas: Color(0xFFEEF1E8),
      ink: Color(0xFF1E241C),
      mute: Color(0xFF5E6A5C),
      rule: Color(0xFFCED4C6),
      clay: Color(0xFF3F6B4A),
      ochre: Color(0xFF8FA870),
      mist: Color(0xFFE0E6D8),
      success: Color(0xFF3A6E48),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFE4EAD8),
      entryFace: Color(0xFFF2F4EC),
      paletteWell: Color(0xFFE2E8D6),
      ledgerWell: Color(0xFFDEE8DE),
      boardShadow: Color(0xFF2C3428),
      successSoft: Color(0xFF5A8F66),
    ),
    // Ocean — teal / seafoam.
    PaperPalette(
      id: 'ocean',
      label: 'Ocean',
      canvas: Color(0xFFE8F0F0),
      ink: Color(0xFF1A2426),
      mute: Color(0xFF5A6A6C),
      rule: Color(0xFFC8D4D4),
      clay: Color(0xFF2A6B6E),
      ochre: Color(0xFF5AA8A0),
      mist: Color(0xFFD8E4E4),
      success: Color(0xFF3A7A5A),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFDCE8E8),
      entryFace: Color(0xFFF0F6F6),
      paletteWell: Color(0xFFDAE6E6),
      ledgerWell: Color(0xFFDCE8E2),
      boardShadow: Color(0xFF243032),
      successSoft: Color(0xFF4A9070),
    ),
    // Sky — clear blue.
    PaperPalette(
      id: 'sky',
      label: 'Sky',
      canvas: Color(0xFFEAF0F7),
      ink: Color(0xFF1A2030),
      mute: Color(0xFF5A6478),
      rule: Color(0xFFC8D0DC),
      clay: Color(0xFF2F5A9A),
      ochre: Color(0xFF6A96C8),
      mist: Color(0xFFD8E0EC),
      success: Color(0xFF3A7A5A),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFDCE4F0),
      entryFace: Color(0xFFF2F6FA),
      paletteWell: Color(0xFFDAE2EE),
      ledgerWell: Color(0xFFDCE6E4),
      boardShadow: Color(0xFF243040),
      successSoft: Color(0xFF4A9070),
    ),
    // Violet — purple paper.
    PaperPalette(
      id: 'violet',
      label: 'Violet',
      canvas: Color(0xFFF0EBF5),
      ink: Color(0xFF221C28),
      mute: Color(0xFF6A6078),
      rule: Color(0xFFD4CCD8),
      clay: Color(0xFF6B3D8C),
      ochre: Color(0xFFA888C4),
      mist: Color(0xFFE4DCE8),
      success: Color(0xFF4A7C56),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFE8E0EE),
      entryFace: Color(0xFFF6F2F8),
      paletteWell: Color(0xFFE6DEEC),
      ledgerWell: Color(0xFFE2E8E4),
      boardShadow: Color(0xFF302838),
      successSoft: Color(0xFF5A8F66),
    ),
    // Rose — magenta / berry.
    PaperPalette(
      id: 'rose',
      label: 'Rose',
      canvas: Color(0xFFF5EBEF),
      ink: Color(0xFF2A1C22),
      mute: Color(0xFF7A6470),
      rule: Color(0xFFD8CCD2),
      clay: Color(0xFF8C3D5A),
      ochre: Color(0xFFD488A0),
      mist: Color(0xFFEADCE4),
      success: Color(0xFF4A7C56),
      warning: Color(0xFF9E3F36),
      chipFace: Color(0xFFEEE0E6),
      entryFace: Color(0xFFF8F2F4),
      paletteWell: Color(0xFFECE0E6),
      ledgerWell: Color(0xFFE5EAE4),
      boardShadow: Color(0xFF3A2830),
      successSoft: Color(0xFF5A8F66),
    ),
    // Fog — light greyscale.
    PaperPalette(
      id: 'fog',
      label: 'Fog',
      canvas: Color(0xFFF4F4F2),
      ink: Color(0xFF1C1C1A),
      mute: Color(0xFF6E6E6A),
      rule: Color(0xFFD8D8D4),
      clay: Color(0xFF4A4A48),
      ochre: Color(0xFF9A9A94),
      mist: Color(0xFFE8E8E4),
      success: Color(0xFF3D7A4A),
      warning: Color(0xFFA03A32),
      chipFace: Color(0xFFECECEA),
      entryFace: Color(0xFFF8F8F6),
      paletteWell: Color(0xFFE8E8E4),
      ledgerWell: Color(0xFFE6E8E6),
      boardShadow: Color(0xFF2C2C2A),
      successSoft: Color(0xFF5A8F66),
    ),
    // Graphite — dark greyscale.
    PaperPalette(
      id: 'graphite',
      label: 'Graphite',
      canvas: Color(0xFF1A1A1C),
      ink: Color(0xFFEDEDEA),
      mute: Color(0xFF9A9A96),
      rule: Color(0xFF2E2E32),
      clay: Color(0xFFC4C4BE),
      ochre: Color(0xFF8A8A84),
      mist: Color(0xFF242428),
      success: Color(0xFF6BC47A),
      warning: Color(0xFFE07068),
      chipFace: Color(0xFF242428),
      entryFace: Color(0xFF222226),
      paletteWell: Color(0xFF222226),
      ledgerWell: Color(0xFF1E2420),
      boardShadow: Color(0xFF000000),
      successSoft: Color(0xFF7AD48A),
    ),
  ];

  static final Map<String, PaperPalette> _byId = {
    for (final p in presets) p.id: p,
  };

  static PaperPalette byId(String? id) => _byId[id] ?? PaperPalette.classic;

  static bool isKnownId(String? id) => id != null && _byId.containsKey(id);

  static List<String> get ids => [for (final p in presets) p.id];
}

/// `#RRGGBB` for the page background painted before Flutter starts.
String cssHex(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

/// Palette to paint while workspace branding is still unknown.
///
/// A reload keeps the previous branding event. Until [brandingSettled], that
/// event is not this tenant's preset — often the signed-out Classic
/// placeholder — so a refresh or a new page would flash it. Keep the cached
/// preset until the current document has answered.
PaperPalette paletteBeforeBranding({
  required bool tenantReady,
  required PaperPalette? loaded,
  required String? cachedPresetId,
  bool brandingSettled = true,
}) {
  if (tenantReady && brandingSettled && loaded != null) return loaded;
  if (WorkspaceThemes.isKnownId(cachedPresetId)) {
    return WorkspaceThemes.byId(cachedPresetId);
  }
  if (brandingSettled && loaded != null) return loaded;
  return PaperPalette.classic;
}

/// What the shell header paints in the mark slot.
///
/// The bear is only for a workspace that has no custom mark. While that is
/// still unknown, or while a custom image has not arrived, the slot stays
/// empty so a refresh does not fill it with the bear.
@immutable
class HeaderMark {
  const HeaderMark({required this.showBear, this.imageUrl});

  /// Nothing in the slot. The box stays so the title does not shift.
  static const empty = HeaderMark(showBear: false);

  final bool showBear;
  final String? imageUrl;
}

/// [cached] is the last answer this browser stored: a URL, `''` when the
/// workspace has no mark, or null when it has not learned yet.
/// [loaded] is ignored until [brandingSettled]; a reload can still be
/// holding the previous tenant's document.
HeaderMark headerMark({
  required bool brandingSettled,
  required String? loaded,
  required String? cached,
}) {
  String? urlOf(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  if (brandingSettled) {
    final url = urlOf(loaded);
    if (url == null) return const HeaderMark(showBear: true);
    return HeaderMark(showBear: false, imageUrl: url);
  }
  final remembered = urlOf(cached);
  if (remembered != null) {
    return HeaderMark(showBear: false, imageUrl: remembered);
  }
  // A stored blank means we already learned there is no custom mark.
  if (cached != null) return const HeaderMark(showBear: true);
  return HeaderMark.empty;
}

/// Branding stored on `tenants/{id}`. Carries the workspace currency too,
/// since it rides on the same document and stream.
@immutable
class const WorkspaceBranding({
  required final String themePresetId,
  final String? iconUrl,
  final String? iconPath,
  final String? currency,
}) {
  factory fromMap(Map<String, dynamic>? data) {
    final raw = data ?? const <String, dynamic>{};
    final preset = _string(raw['themePresetId'], WorkspaceThemes.defaultId);
    return WorkspaceBranding(
      themePresetId: WorkspaceThemes.isKnownId(preset)
          ? preset
          : WorkspaceThemes.defaultId,
      iconUrl: _stringOrNull(raw['iconUrl']),
      iconPath: _stringOrNull(raw['iconPath']),
      currency: switch (raw['currency']) {
        final String c when isCurrencyCode(c) => c,
        _ => null,
      },
    );
  }

  PaperPalette get palette => WorkspaceThemes.byId(themePresetId);

  static String _string(Object? value, [String fallback = '']) =>
      switch (value) {
        final String s => s,
        _ => fallback,
      };

  static String? _stringOrNull(Object? value) => switch (value) {
    final String s when s.isNotEmpty => s,
    _ => null,
  };
}
