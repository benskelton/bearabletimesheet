#!/usr/bin/env bash
# Local emulators + Flutter web on Chrome (port 5008).
# Usage: ./start_dev.sh [--emulators-only]
set -euo pipefail

cd "$(dirname "$0")"

EMULATORS_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --emulators-only) EMULATORS_ONLY=1 ;;
    -h|--help)
      echo "Usage: $0 [--emulators-only]"
      echo "  Starts Auth (9099), Firestore (8080), Functions (5001), UI (4000),"
      echo "  then flutter run -d chrome --web-port 5008."
      echo "  --emulators-only  skip Flutter (same as README terminal 1)."
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg (try --help)" >&2
      exit 1
      ;;
  esac
done

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Need $1 on PATH." >&2
    exit 1
  }
}

need firebase
need java
if [[ "$EMULATORS_ONLY" -eq 0 ]]; then
  need flutter
fi

if [[ ! -f firebase.json || ! -f .firebaserc ]]; then
  echo "This directory is not a Firebase project. Run firebase init first." >&2
  exit 1
fi

pick_python() {
  local c
  for c in python3.14 python3.13 python3; do
    if command -v "$c" >/dev/null 2>&1; then
      echo "$c"
      return 0
    fi
  done
  return 1
}

port_listening() {
  local port="$1"
  (echo >/dev/tcp/127.0.0.1/"$port") >/dev/null 2>&1
}

STARTED_EMULATORS=0
EMULATOR_PID=""

cleanup() {
  if [[ "$STARTED_EMULATORS" -eq 1 && -n "$EMULATOR_PID" ]]; then
    echo "Stopping emulators."
    kill "$EMULATOR_PID" >/dev/null 2>&1 || true
    wait "$EMULATOR_PID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

PYTHON="$(pick_python)" || {
  echo "Need python3.14 (or python3) on PATH for Cloud Functions." >&2
  exit 1
}

if [[ ! -x functions/venv/bin/python ]]; then
  echo "Creating functions/venv with $PYTHON."
  "$PYTHON" -m venv functions/venv
  functions/venv/bin/pip install -q -r functions/requirements.txt
fi

if [[ ! -f functions/.env ]]; then
  cp functions/.env.example functions/.env
  echo "Copied functions/.env.example → functions/.env"
  echo "Set PLATFORM_ADMIN_EMAILS to your Google email (emulator superadmin)."
fi

if grep -q '^PLATFORM_ADMIN_EMAILS=you@example.com' functions/.env; then
  echo "Warning: PLATFORM_ADMIN_EMAILS is still you@example.com in functions/.env"
fi

ready() {
  port_listening 9099 && port_listening 8080 && port_listening 5001
}

if ready; then
  echo "Emulators already listening on 9099/8080/5001."
else
  for port in 9099 8080 5001 4000; do
    if port_listening "$port"; then
      echo "Port $port is in use, but the emulator suite is not fully up." >&2
      echo "Free Auth 9099, Firestore 8080, Functions 5001, and UI 4000." >&2
      exit 1
    fi
  done

  echo "Starting emulators (log: firebase-emulator.log)."
  # macOS + Python Functions: gunicorn fork can SIGKILL workers
  # (objc initialize-after-fork) or drop the first start_session.
  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES
  export WEB_CONCURRENCY=1
  firebase emulators:start >firebase-emulator.log 2>&1 &
  EMULATOR_PID=$!
  STARTED_EMULATORS=1

  echo "Waiting for Auth 9099, Firestore 8080, Functions 5001."
  deadline=$((SECONDS + 180))
  while ! ready; do
    if ! kill -0 "$EMULATOR_PID" >/dev/null 2>&1; then
      echo "Emulators exited before they were ready. Last log lines:" >&2
      tail -n 40 firebase-emulator.log >&2 || true
      exit 1
    fi
    if (( SECONDS >= deadline )); then
      echo "Timed out waiting for emulators. Last log lines:" >&2
      tail -n 40 firebase-emulator.log >&2 || true
      exit 1
    fi
    sleep 1
  done
fi

echo "Emulator UI  http://127.0.0.1:4000"
echo "Auth         http://127.0.0.1:9099"
echo "Firestore    http://127.0.0.1:8080"
echo "Functions    http://127.0.0.1:5001"
echo "Sign-in uses the Auth emulator: enter a Google email, then Sign in with Google."

if [[ "$EMULATORS_ONLY" -eq 1 ]]; then
  echo "Emulators only. Ctrl+C stops them."
  if [[ "$STARTED_EMULATORS" -eq 1 ]]; then
    wait "$EMULATOR_PID"
  else
    trap - EXIT INT TERM
    exit 0
  fi
  exit 0
fi

echo "Starting Flutter web on http://localhost:5008"
flutter run -d chrome --web-port 5008
