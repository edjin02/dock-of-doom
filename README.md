<p align="center"><img src="docs/icon.png" width="128" alt="Doomnyan waving"></p>

# Dock of Doom

**Doomnyan** patrols your macOS Dock, summons tiny robot cats, and occasionally issues a royal decree. By default, the floating window lets clicks pass through and fades when your pointer comes near.

We used Codex Astra 6.3 for AI assistance throughout the project, including the app, animations, and trailer.

https://github.com/user-attachments/assets/186d2e89-bdcd-4ae5-bc5d-a2912d0ed61a

[Download the full-quality trailer](https://raw.githubusercontent.com/edjin02/dock-of-doom/main/docs/trailer.mp4) · 33 seconds · 17 MB

## Install the beta

Requires **macOS 13 or newer** on Apple Silicon or Intel.

**v0.1.0 is ad-hoc signed and has not been notarized by Apple.** Gatekeeper may block it. Only open it if you trust the source. If necessary, use Apple's [per-app approval instructions](https://support.apple.com/en-us/102445).

1. Download the universal DMG and SHA-256 checksum from [GitHub Releases](https://github.com/edjin02/dock-of-doom/releases).
2. In the download folder, verify with `shasum -a 256 -c Dock-of-Doom-0.1.0-universal.dmg.sha256`.
3. Open the disk image, drag the app into **Applications**, and launch it. Look for the paw in the menu bar.

Or use Homebrew. Review the [cask](https://github.com/edjin02/homebrew-tap/blob/main/Casks/dock-of-doom.rb) before trusting it. Older Homebrew versions without `brew trust` can skip the second command.

```sh
brew tap edjin02/tap
brew trust --cask edjin02/tap/dock-of-doom
brew install --cask edjin02/tap/dock-of-doom
```

## Meet the ruler of your Dock

- Open **Paw → Doom Powers** to pick a spell, summon Doombots, or issue a decree.
- Start a drag on Doomnyan to provoke lightning. Hold the mouse button to keep the zap going until you release. With **Fade on Hover** enabled, the drag still reaches the app underneath. Turn it off in the paw menu to keep Doomnyan visible and click him directly during patrol for a short zap, or press and hold for continuous lightning.
- With **AI Supervisor** enabled and Herdr in front, Doom’s Judgment targets a working agent’s status once per run after five minutes. **Paw → Doom Powers → Doom’s Judgment** skips the wait for the oldest working agent. Both require a confirmed pane position and stop if the target disappears.
- Doomnyan stays at a random destination for three full seconds before returning.
- When the Dock switches monitors, Doomnyan takes a portal to the new display. While the Dock is hidden, Doomnyan stays on its last detected display.
- Five hidden moods shape Doomnyan’s pace, powers, and dialogue. The current mood survives short breaks.
- Pause or hide Doomnyan from the paw menu. Automatic dialogue, Doombots, and teleportation have separate switches.

![Rendered animation frames showing Doomnyan and the Doombots](docs/casts.png)

## Optional Herdr integration

**AI Supervisor** is off by default. In [Herdr](https://github.com/herdrdev/herdr-app), select the `terminals` layout. Then turn on **AI Supervisor** in Doomnyan’s paw menu. Doomnyan installs a pane mod and a dedicated layout. If Herdr doesn’t switch automatically, select **Doomnyan Terminals** in Herdr.

Switching away from Herdr or minimizing its window stops visits, scouts, and automatic Judgment. Job time still counts in the background. While Herdr is in front, Doomnyan can visit a detected working status for 4.75 seconds and send scouts to two other visible working panes. Targeting is approximate, especially in resized splits. The mod checks up to 16 rows at the bottom of each terminal locally. Doomnyan and the mod exchange only pane and terminal IDs, timing, animation style, match flags, and coordinates. No terminal text is saved or sent to the app.

Turning off supervision stops visits. Switch back to your original Herdr layout to stop the pane mod as well.

## Uninstall

Quit Doomnyan from the paw menu. If you enabled AI Supervisor, switch back to your original Herdr layout. Remove the app from Applications or run `brew uninstall --cask dock-of-doom`. To remove the optional integration and its local data, follow the [Herdr cleanup guide](docs/herdr-cleanup.md).

## Build and test

On macOS with Xcode Command Line Tools and Node.js:

```sh
node test-header.cjs
# Optional: regenerate the bundled sprites with Blender 5.3
# blender -b -t 4 --python-exit-code 1 -P render_doom.py
# blender -b -t 4 --python-exit-code 1 -P render_magic.py
./build.sh
Doomnyan.app/Contents/MacOS/Doomnyan --verify
open Doomnyan.app
```

See [packaging and signing](docs/RELEASING.md) for release instructions.

Original code: [MIT](LICENSE). Herdr derivatives: [Apache-2.0](Herdr/LICENSE). Artwork and previews are excluded from MIT. See [NOTICE](NOTICE).
