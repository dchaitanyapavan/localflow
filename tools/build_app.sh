#!/bin/sh
# Build LocalFlow.app into build/.
#   tools/build_app.sh            daily-use copy, signed with the stable dev certificate
#   tools/build_app.sh --release  ad-hoc signed into work.noindex/release, zipped to build/LocalFlow.zip with a SHA-256
#   tools/build_app.sh --bench    work.noindex/LocalFlowBench.app: plays audio files into the app and times it (Session/Bench.swift)
set -eu
cd "$(dirname "$0")/.."
MODE=${1:-}
# Spotlight skips folders ending in .noindex, so it only ever finds build/LocalFlow.app.
WORK=build/work.noindex
APP=build/LocalFlow.app CONFIG=Release
COMMIT=$(git rev-parse --short HEAD)
git diff --quiet HEAD -- app engine || COMMIT="$COMMIT+"
tools/get_xcodegen.sh
tools/bin/xcodegen/bin/xcodegen --quiet --spec app/project.yml
# The benchmark has its own bundle id, so it never touches the real app's permissions or settings.
[ "$MODE" != --bench ] || { APP=$WORK/LocalFlowBench.app; CONFIG=Bench; }
# The release is signed differently, so it must never replace the daily copy (its permissions would stop working).
[ "$MODE" != --release ] || APP=$WORK/release/LocalFlow.app
xcodebuild -project app/LocalFlow.xcodeproj -scheme LocalFlow -configuration $CONFIG -destination "platform=macOS,arch=arm64" \
  -derivedDataPath $WORK/DerivedData -skipPackagePluginValidation -skipMacroValidation -quiet \
  "LF_COMMIT=$COMMIT" "LF_BUILD_DATE=$(date +%Y-%m-%d)" build
rm -rf "$APP"
mkdir -p "$(dirname "$APP")"
ditto "$WORK/DerivedData/Build/Products/$CONFIG/LocalFlow.app" "$APP"
# Xcode registers its own copy as an installed app. Forget it, so macOS knows only one LocalFlow.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u "$PWD/$WORK/DerivedData/Build/Products/$CONFIG/LocalFlow.app" >/dev/null 2>&1 || true
IDENTITY=-
[ "$MODE" = --release ] || IDENTITY=$(tools/make_dev_cert.sh)
codesign --force --deep --options runtime --timestamp=none --entitlements app/build/LocalFlow.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
# Only the daily copy should show up as an installed app; the benchmark and release copies stay out of the app list.
[ -z "$MODE" ] || /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u "$PWD/$APP" >/dev/null 2>&1 || true
if [ "$MODE" = --release ]; then
  rm -f build/LocalFlow.zip
  ditto -c -k --keepParent "$APP" build/LocalFlow.zip
  (cd build && shasum -a 256 LocalFlow.zip > LocalFlow.zip.sha256)
fi
echo "built $APP ($(du -sh "$APP" | cut -f1 | tr -d ' '))"
