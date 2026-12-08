#!/bin/sh
# Fetch the pinned XcodeGen release into tools/bin (gitignored) and verify its checksum.
set -eu
VERSION=2.49.0
SHA256=ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53
cd "$(dirname "$0")"
[ -x bin/xcodegen/bin/xcodegen ] && exit 0
mkdir -p bin
curl -fsSL -o bin/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SHA256  bin/xcodegen.zip" | shasum -a 256 -c -
ditto -x -k bin/xcodegen.zip bin
rm bin/xcodegen.zip
