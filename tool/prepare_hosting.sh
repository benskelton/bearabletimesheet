#!/usr/bin/env bash
# After `flutter build web`, swap the Flutter SPA shell to app.html and install
# pure static marketing + legal HTML at clean Hosting paths.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEB_OUT="${1:-$ROOT/build/web}"

if [[ ! -f "$WEB_OUT/index.html" ]]; then
  echo "Missing $WEB_OUT/index.html. Run flutter build web first." >&2
  exit 1
fi

if [[ ! -f "$ROOT/web/home.html" ]]; then
  echo "Missing $ROOT/web/home.html (static marketing)." >&2
  exit 1
fi

# A release build without --dart-define=APP_CHECK_RECAPTCHA_SITE_KEY throws
# "APP_CHECK_RECAPTCHA_SITE_KEY is required" at startup and /login breaks
# (16 Oct 2026). Refuse to stage such a build.
KEY_FILE="$ROOT/tool/app_check_recaptcha_site_key"
if [[ -f "$KEY_FILE" && -f "$WEB_OUT/main.dart.js" ]]; then
  KEY="$(tr -d '[:space:]' < "$KEY_FILE")"
  if [[ -n "$KEY" ]] && ! grep -qF "$KEY" "$WEB_OUT/main.dart.js"; then
    echo "build/web was built without the App Check site key. Rebuild with:" >&2
    echo "  flutter build web --dart-define=DISABLE_EMULATORS=true --dart-define=APP_CHECK_RECAPTCHA_SITE_KEY=\$(cat tool/app_check_recaptcha_site_key)" >&2
    exit 1
  fi
fi

# Safe to run twice. Only a Flutter shell (it loads flutter_bootstrap.js) may
# become app.html: a second run used to move the marketing page over it, and
# /login then served the home page.
if grep -q 'flutter_bootstrap.js' "$WEB_OUT/index.html"; then
  mv "$WEB_OUT/index.html" "$WEB_OUT/app.html"
elif ! grep -q 'flutter_bootstrap.js' "$WEB_OUT/app.html" 2>/dev/null; then
  echo "No Flutter shell in $WEB_OUT (index.html or app.html). Run flutter build web first." >&2
  exit 1
fi
cp "$ROOT/web/home.html" "$WEB_OUT/index.html"
cp "$ROOT/web/privacy.html" "$WEB_OUT/privacy.html"
cp "$ROOT/web/terms.html" "$WEB_OUT/terms.html"
cp "$ROOT/web/about.html" "$WEB_OUT/about.html"
# Hosting serves 404.html for any missing static path (no catch-all rewrite).
cp "$ROOT/web/404.html" "$WEB_OUT/404.html"
cp "$ROOT/web/500.html" "$WEB_OUT/500.html"
cp "$ROOT/web/site.css" "$WEB_OUT/site.css"

# Engine revision for the preload (app.html) and prefetch (home) hints.
REV="$(grep -o '"engineRevision":"[0-9a-f]\{40\}"' "$WEB_OUT/flutter_bootstrap.js" | head -1 | cut -d'"' -f4)"
if [[ -z "$REV" ]]; then
  echo "No engineRevision in flutter_bootstrap.js." >&2
  exit 1
fi
for f in "$WEB_OUT/app.html" "$WEB_OUT/index.html"; do
  sed -i.bak "s/__FLUTTER_ENGINE_REVISION__/$REV/g" "$f" && rm -f "$f.bak"
done
if ! grep -q 'flutter_bootstrap.js' "$WEB_OUT/app.html" || grep -q 'try-day' "$WEB_OUT/app.html"; then
  echo "app.html is not the Flutter shell." >&2
  exit 1
fi
echo "Hosting static: / → index.html (marketing); /privacy|/terms|/about → *.html"
echo "Flutter SPA shell: app.html (rewritten for /login and /app)"
