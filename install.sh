#!/bin/sh
# Install or update LocalFlow, local dictation for Apple Silicon Macs.
#
#     curl -fsSL https://raw.githubusercontent.com/dchaitanyapavan/localflow/main/install.sh | sh
#
# Downloads the app from the GitHub Release, checks its SHA-256, puts it in /Applications (or ~/Applications if that
# isn't writable) and opens it. Running it again replaces the app and keeps your models, settings and history.
# The app downloads its models (about 1.3 GB) from Hugging Face the first time it opens.
#
# For testing before publishing:
#     LOCALFLOW_URL=http://127.0.0.1:8766          where LocalFlow.zip and LocalFlow.zip.sha256 are
#     LOCALFLOW_MODEL_SERVER=http://127.0.0.1:8765 where the app downloads its models from (tools/serve_models.py)
set -eu

ID=io.github.dchaitanyapavan.localflow
URL=${LOCALFLOW_URL:-https://github.com/dchaitanyapavan/localflow/releases/latest/download}

say() { printf '%s\n' "$*"; }
fail() { say "LocalFlow: $*" >&2; exit 1; }

# Apple Silicon only. sysctl tells the truth even in a Terminal running under Rosetta.
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ] || fail "needs a Mac with Apple Silicon (M1 or later)."
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
[ "$MAJOR" -ge 15 ] || fail "needs macOS 15 or later (this Mac has $(sw_vers -productVersion))."

TMP=$(mktemp -d)
OLD=""
DEST=""
# On any failure after the old app was moved aside, put it back.
cleanup() {
  status=$?
  if [ $status -ne 0 ] && [ -n "$OLD" ] && [ -d "$OLD" ] && [ ! -d "$DEST/LocalFlow.app" ]; then
    mv "$OLD" "$DEST/LocalFlow.app" && say "Your previous LocalFlow was put back." >&2
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

say "Downloading LocalFlow…"
curl -fL --progress-bar -o "$TMP/LocalFlow.zip" "$URL/LocalFlow.zip" || fail "download failed from $URL"
curl -fsSL -o "$TMP/LocalFlow.zip.sha256" "$URL/LocalFlow.zip.sha256" || fail "couldn't download the checksum"
EXPECTED=$(cut -d' ' -f1 < "$TMP/LocalFlow.zip.sha256")
ACTUAL=$(shasum -a 256 "$TMP/LocalFlow.zip" | cut -d' ' -f1)
[ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || fail "the download is damaged (checksum doesn't match). Nothing was changed."

ditto -x -k "$TMP/LocalFlow.zip" "$TMP/new"
NEW="$TMP/new/LocalFlow.app"
[ -d "$NEW" ] || fail "the download doesn't contain LocalFlow.app"
codesign --verify --deep --strict "$NEW" 2>/dev/null || fail "the app's signature is broken. Nothing was changed."

# Update in place if it's installed already, otherwise /Applications, or ~/Applications without write access there.
if [ -d "$HOME/Applications/LocalFlow.app" ] && [ ! -d /Applications/LocalFlow.app ]; then
  DEST="$HOME/Applications"
elif [ -w /Applications ]; then
  DEST=/Applications
else
  DEST="$HOME/Applications"
fi
mkdir -p "$DEST"
APP="$DEST/LocalFlow.app"

if [ -d "$APP" ]; then
  if pgrep -qf "$APP/Contents/MacOS/LocalFlow"; then
    say "Quitting LocalFlow…"
    pkill -TERM -f "$APP/Contents/MacOS/LocalFlow" || true
    n=0
    while pgrep -qf "$APP/Contents/MacOS/LocalFlow" && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    pkill -KILL -f "$APP/Contents/MacOS/LocalFlow" 2>/dev/null || true
  fi
  # macOS ties permissions to the exact build. A new build would show as allowed but not work, so ask again cleanly.
  cdhash() { codesign -dvvv "$1" 2>&1 | sed -n 's/^CDHash=//p'; }
  if [ "$(cdhash "$APP")" != "$(cdhash "$NEW")" ]; then
    for service in Accessibility Microphone ListenEvent PostEvent; do tccutil reset "$service" "$ID" >/dev/null 2>&1 || true; done
    CHANGED=1
  fi
  OLD="$TMP/old.app"
  mv "$APP" "$OLD"
fi

ditto "$NEW" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" >/dev/null 2>&1 || true
OLD=""
[ -z "${LOCALFLOW_MODEL_SERVER:-}" ] || defaults write "$ID" modelServer "$LOCALFLOW_MODEL_SERVER"

open "$APP"
say "LocalFlow is installed in $DEST."
if [ "${CHANGED:-0}" = 1 ]; then
  say "This is a new build, so macOS will ask for the microphone and control permissions again."
fi
say "Look for its icon in the menu bar. Your models, settings and history were kept."
