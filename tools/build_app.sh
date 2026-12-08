#!/bin/sh
# Build LocalFlow.app into build/.
#   tools/build_app.sh            daily-use copy, signed with the stable dev certificate
#   tools/build_app.sh --release  ad-hoc signed, zipped with a SHA-256 for the GitHub Release
set -eu
cd "$(dirname "$0")/.."
tools/get_xcodegen.sh
tools/bin/xcodegen/bin/xcodegen --quiet --spec app/project.yml
xcodebuild -project app/LocalFlow.xcodeproj -scheme LocalFlow -configuration Release -destination "platform=macOS,arch=arm64" \
  -derivedDataPath build/DerivedData -skipPackagePluginValidation -skipMacroValidation -quiet build
APP=build/LocalFlow.app
rm -rf "$APP"
ditto build/DerivedData/Build/Products/Release/LocalFlow.app "$APP"
IDENTITY=-
[ "${1:-}" = --release ] || IDENTITY=$(tools/make_dev_cert.sh)
codesign --force --deep --options runtime --timestamp=none --entitlements app/build/LocalFlow.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
if [ "${1:-}" = --release ]; then
  (cd build && rm -f LocalFlow.zip && ditto -c -k --keepParent LocalFlow.app LocalFlow.zip && shasum -a 256 LocalFlow.zip > LocalFlow.zip.sha256)
fi
echo "built $APP ($(du -sh "$APP" | cut -f1 | tr -d ' '))"
