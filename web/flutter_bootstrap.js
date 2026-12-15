{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    // Primary fonts are bundled. Fallbacks come from our own origin: only
    // Noto Color Emoji is hosted, split in 12 parts fetched on demand when
    // an emoji is first drawn. Nothing extra on first load.
    fontFallbackBaseUrl: '/fallback-fonts/',
  },
});
