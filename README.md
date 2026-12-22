# Doomnyan Dock

A native macOS Dock companion with animated portals, mood-driven powers, Royal Decrees, and optional Herdr terminal patrols.

## Build and run

On macOS 13 or later with Xcode Command Line Tools installed:

```sh
./build.sh
open "Mochi Dock.app"
```

The app bundle and local settings retain the original Mochi Dock name. Use the paw menu to pause, summon Doombots, or adjust automatic behavior.

AI Supervisor is enabled by default. On compatible Herdr installations it can install the bundled mod and switch the `terminals` layout to `mochi-terminals`. Status matching runs locally; terminal text stays inside the matcher.

## Verify

```sh
node test-header.cjs
./build.sh
"Mochi Dock.app/Contents/MacOS/MochiDock" --verify
```
