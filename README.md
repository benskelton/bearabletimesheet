# Bearable Timesheet 🐻

**Less time on timesheets. More time for work.**

Timesheet for people who already know what they did. Start from usual day and change only what differed. Confirm day. Do not reconstruct it from scratch at six in evening.

Workspaces are free. No weekly submit. Sign in with Google, or with link sent to email. One account may belong to many workspaces. Last one used opens next.

Whole app has phlegmatic tone, reflecting enthusiasm we all have for timesheets.

> Nothing as yet. The day remains uncommitted.
>
> Noted.

Live at [https://bearabletimesheet.com](https://bearabletimesheet.com).

## Pieces

| | |
| --- | --- |
| Firebase project | `bearabletimesheet` |
| Functions | Python, 2nd gen |
| Firestore | database `(default)` |
| Client | Flutter web, Dart SDK |
| Sign-in | Google, or passwordless email link |
| Auth domain | `bearabletimesheet.com` |

## Run locally 🧪

```bash
./start_dev.sh
# emulators only, no Flutter:
./start_dev.sh --emulators-only
```

Creates `functions/venv` and `functions/.env` if missing, starts Auth, Firestore, Functions, and Emulator UI, then runs `flutter run -d chrome --web-port 5008`. Set `PLATFORM_ADMIN_EMAILS` in `functions/.env` to your Google email. Ctrl+C stops Flutter and any emulators script started.

```bash
# Terminal 1
firebase emulators:start
# Functions are discovered from functions/main.py.
# Do not add functions/functions.yaml: it overrides discovery
# and new functions get skipped.

# Terminal 2
flutter run -d chrome --web-port 5008
```

On `localhost` or `127.0.0.1` app talks to emulators, unless build was made with `DISABLE_EMULATORS=true`. `USE_EMULATORS=true` forces them even on another host. In Auth emulator, type Google email and press **Sign in with Google**. Production uses real Google popup.

Serve release build against emulators (useful when `flutter run -d chrome` does not paint):

```bash
flutter build web --dart-define=USE_EMULATORS=true
python3 -m http.server 5008 --directory build/web --bind 127.0.0.1
```

### Platform admin

`PLATFORM_ADMIN_EMAILS` (comma-separated Google emails) is source of truth. Set it in `functions/.env` for emulator, and as Cloud Functions environment variable in production. Not hardcoded in Flutter client.

`start_session` writes `platformAdmins/{uid}` when signed-in email is on that list, and deletes doc when it is not. Taking email off list demotes that person on next sign-in. Callables check env list, not leftover doc.

## Tests

```bash
flutter analyze
flutter test
flutter test --coverage
firebase emulators:exec --only firestore,storage "npm test --prefix test/rules"
node tool/e2e_emulator.mjs   # Auth, Functions, and Firestore emulators already running
```

Widget tests use local package `packages/fake_cloud_firestore` (4.3.0). Its Firestore constraint is widened so it can sit beside `cloud_firestore` 7. Copy published on pub.dev still asks for 6.

## Production 🚀

`deploy.sh` refuses to build without App Check site key, runs `tool/prepare_hosting.sh` (so `/login` is Flutter app, not marketing page), deploys Firestore and Hosting, then Functions.

```bash
./deploy.sh
```

> [!IMPORTANT]
> Do not ship with bare `flutter build web` followed by `firebase deploy`.
> Build without site key throws at startup and sign-in breaks.
> Skipping hosting script leaves marketing page on `/login`.

Blaze billing is required for Functions. Hosting serves `build/web`.

### Workspace icons

Browser uploads need Cloud Storage CORS on default bucket (`bearabletimesheet.firebasestorage.app`). Config is `storage.cors.json`. `firebase deploy` does not apply it. After `gcloud auth login`:

```bash
gsutil cors set storage.cors.json gs://bearabletimesheet.firebasestorage.app
gsutil cors get gs://bearabletimesheet.firebasestorage.app
firebase deploy --only storage   # storage.rules for tenants/{tid}/icon.png
```

Storage rules allow icon through Auth custom claims (`platformAdmin`, `adminTenants`, `memberTenants`), set by `start_session` and by callables that change membership. ID token can keep removed admin's claims for up to an hour. That is Auth token lifetime. Do not switch those checks back to `firestore.get()` or `firestore.exists()` while Firestore App Check is enforced. Cross-service lookups fail closed, and uploads return 403.

`firebase deploy --only hosting` is enough when only Content-Security-Policy `connect-src` (Google Analytics) has changed.

### Admin recommendations

**Admin** screen, not timesheet, shows strip of tools other admins vote for. Some links earn commission. On wide window strip is pinned to bottom. On phone it scrolls with admin pane, so it cannot cover page.

Catalogue is `affiliateTools` collection. Platform admins edit it under **Affiliates**.

| Callable | What it does |
| --- | --- |
| `list_affiliate_favourites` | Strip |
| `recommend_favourite` | Vote |
| `suggest_favourite` | Suggest tool that is not listed |
| `record_affiliate_click` | Click |
| `list_affiliate_admin` / `save_affiliate_tool` | Platform catalogue |


### Contributions

Submit PRs if fancy takes you.
