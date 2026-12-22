#!/bin/bash
set -euo pipefail
mkdir -p dist
stage=$(mktemp -d builds/stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
version=$(plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist")
file="Ace-Ripple-$version-arm64.dmg"
ditto "$1" "$stage/Ace Ripple.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Ace Ripple" -srcfolder "$stage" -ov -format UDZO "dist/$file"
hdiutil verify "dist/$file"
(cd dist && shasum -a 256 "$file" > SHA256SUMS)
