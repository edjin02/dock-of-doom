#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
name="Dock-of-Doom-$version-universal.dmg"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/doom-dmg.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="Dr. Doomnyan.app"
node test-header.cjs
./build.sh
"$app/Contents/MacOS/DrDoomnyan" --verify
archs="$(lipo -archs "$app/Contents/MacOS/DrDoomnyan")"
for arch in arm64 x86_64; do
  grep -qw "$arch" <<< "$archs"
done
mkdir -p "$tmp/install" dist
ditto "$app" "$tmp/install/$app"
ln -s /Applications "$tmp/install/Applications"
hdiutil create -volname "Dock of Doom" -srcfolder "$tmp/install" -format UDZO "$tmp/$name"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  : "${DEVELOPER_ID:?A Developer ID Application identity is required}"
  codesign --timestamp --sign "$DEVELOPER_ID" "$tmp/$name"
  xcrun notarytool submit "$tmp/$name" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$tmp/$name"
  xcrun stapler validate "$tmp/$name"
fi
hdiutil verify "$tmp/$name"
mv "$tmp/$name" dist/
cd dist
shasum -a 256 "$name" > "$name.sha256"
cat "$name.sha256"
