#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

build_dir="$(mktemp -d "${TMPDIR:-/tmp}/mochi-dock-build.XXXXXX")"
trap 'rm -rf "$build_dir"' EXIT
bundle="$build_dir/Mochi Dock.app/Contents"
output="$PWD/Mochi Dock.app"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
cp Info.plist "$bundle/Info.plist"
cp Resources/Doom.png "$bundle/Resources/Mochi.png"
cp Resources/Royal.png "$bundle/Resources/"
swiftc -O -target "$(uname -m)-apple-macos13" -module-cache-path /tmp/mochi-dock-swift-modules main.swift Stage.swift Supervisor.swift Personality.swift -o "$bundle/MacOS/MochiDock"
cp -R Herdr "$bundle/Resources/"
codesign --force --sign - --timestamp=none "$build_dir/Mochi Dock.app"
codesign --verify --strict "$build_dir/Mochi Dock.app"
for style in 0 1 2 3; do
  rm -f "$output/Contents/Resources/Herdr/mods/mochi-pane/cast-$style.gif"
done
ditto "$build_dir/Mochi Dock.app" "$output"
codesign --verify --strict "$output"
printf '%s\n' "$output"
