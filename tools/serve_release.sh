#!/bin/sh
# Test the one-line install before anything is published (T12a): builds the release, then serves it and the models
# on this Mac only. Run this as the owner; run the printed line in a fresh macOS user's Terminal. Ctrl-C stops both servers.
#
#     tools/serve_release.sh [--no-build]
set -eu
cd "$(dirname "$0")/.."
[ "${1:-}" = --no-build ] || tools/build_app.sh --release
SITE=build/work.noindex/release-site
rm -rf "$SITE" && mkdir -p "$SITE"
cp build/LocalFlow.zip build/LocalFlow.zip.sha256 install.sh uninstall.sh "$SITE/"
python3 tools/serve_models.py --port 8765 &
MODELS=$!
trap 'kill $MODELS 2>/dev/null' EXIT INT TERM
echo
echo "In the other user's Terminal, install with:"
echo "  curl -fsSL http://127.0.0.1:8766/install.sh | LOCALFLOW_URL=http://127.0.0.1:8766 LOCALFLOW_MODEL_SERVER=http://127.0.0.1:8765 sh"
echo "and uninstall with:"
echo "  curl -fsSL http://127.0.0.1:8766/uninstall.sh | sh"
echo
python3 -m http.server 8766 --bind 127.0.0.1 --directory "$SITE"
