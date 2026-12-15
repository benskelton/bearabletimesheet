#!/usr/bin/env bash
# Production deploy: Flutter web + Firestore + Functions + Hosting.
set -euo pipefail

cd "$(dirname "$0")"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Need $1 on PATH." >&2
    exit 1
  }
}

need flutter
need firebase

if [[ ! -f firebase.json || ! -f .firebaserc ]]; then
  echo "This directory is not a Firebase project. Run firebase init first." >&2
  exit 1
fi

SITE_KEY="${APP_CHECK_RECAPTCHA_SITE_KEY:-}"
if [[ -z "$SITE_KEY" && -f tool/app_check_recaptcha_site_key ]]; then
  SITE_KEY="$(tr -d '[:space:]' < tool/app_check_recaptcha_site_key)"
fi
if [[ -z "$SITE_KEY" ]]; then
  echo "Need APP_CHECK_RECAPTCHA_SITE_KEY (env or tool/app_check_recaptcha_site_key)." >&2
  exit 1
fi

echo "Building web (emulators off)."
flutter build web \
  --tree-shake-icons \
  --dart-define=DISABLE_EMULATORS=true \
  --dart-define=APP_CHECK_RECAPTCHA_SITE_KEY="$SITE_KEY"

echo "Installing static marketing + legal HTML for Hosting."
./tool/prepare_hosting.sh

# Hosting is uploaded early in a combined deploy but only released if every
# later product succeeds. A functions failure (Eventarc, artifact cleanup
# policy) left the live channel with no release and bearabletimesheet.web.app
# on Firebase's "Site Not Found" page. Deploy hosting on its own so the site
# goes live even if functions fail.
echo "Deploying firestore and hosting."
# --only keeps the firebase.json auth block (authorizedDomains: localhost) off production.
firebase deploy --only firestore,hosting --non-interactive "$@"

echo "Deploying functions."
# No --force: if discovery ever misses a function, the deploy aborts instead of
# deleting it from production. The Artifact Registry cleanup policy is already set.
firebase deploy --only functions --non-interactive "$@"

echo "Live at https://bearabletimesheet.com (https://bearabletimesheet.web.app until DNS is pointed)"
