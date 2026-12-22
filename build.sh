#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/doomnyan.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="Doomnyan.app"
bundle="$tmp/$app/Contents"
icons="$tmp/AppIcon.iconset"
mkdir -p "$bundle/MacOS" "$bundle/Resources" "$icons"
cp Info.plist "$bundle/"
cp Resources/Doom.png "$bundle/Resources/Mochi.png"
cp Resources/Royal.png LICENSE NOTICE "$bundle/Resources/"
cp -R Herdr Resources/Ultimate "$bundle/Resources/"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Resources/Icon.png --out "$icons/icon_${n}x$n.png" >/dev/null
  sips -z "$((2*n))" "$((2*n))" Resources/Icon.png --out "$icons/icon_${n}x$n@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$bundle/Resources/AppIcon.icns"
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13" main.swift Stage.swift Supervisor.swift Personality.swift -o "$tmp/$arch"
done
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$bundle/MacOS/Doomnyan"
if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$tmp/$app"
else
  codesign --force --sign - --timestamp=none "$tmp/$app"
fi
codesign --verify --deep --strict "$tmp/$app"
if [[ -e "$app" ]]; then mv "$app" "$tmp/previous.app"; fi
mv "$tmp/$app" "$app"
echo "$PWD/$app"
