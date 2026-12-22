<p align="center"><img src="docs/icon.png" width="128" alt="Doomnyan waving"></p>

# Dock of Doom

**Doomnyan** patrols your macOS Dock, summons tiny robot cats, and occasionally issues a royal decree. The floating window lets clicks pass through and fades when your pointer comes near.

<p align="center"><img src="docs/patrol.gif" width="400" alt="Doomnyan emerges from a portal, inspects a target and casts a spell"></p>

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
- Doomnyan stays at a random destination for three full seconds before returning.
- When the Dock switches monitors, Doomnyan takes a portal to the new display. While the Dock is hidden, Doomnyan stays on its last detected display.
- Five hidden moods shape Doomnyan’s pace, powers, and dialogue. The current mood survives short breaks.
- Pause or hide Doomnyan from the paw menu. Automatic dialogue, Doombots, and teleportation have separate switches.

![Rendered animation frames showing Doomnyan and the Doombots](docs/casts.png)

## Optional Herdr integration

**AI Supervisor** starts off on fresh installs. With [Herdr](https://github.com/herdrdev/herdr-app) installed and its `terminals` layout selected, enable the option in the paw menu. It installs a dedicated pane mod and can switch to `mochi-terminals`. These internal names preserve compatibility with earlier builds. If the layout doesn't switch automatically, select **Doomnyan Terminals** in Herdr.

While Herdr is in front, Doomnyan can visit a detected working status for 4.75 seconds and send scouts to two other visible working panes. Targeting is approximate, especially in resized splits. The mod matches up to 16 bottom rows locally. Only pane and terminal IDs, timing, style, match flags and coordinates pass through `~/Library/Application Support/Mochi Dock/`. No terminal text is saved or sent to the app.

Turning off supervision stops visits. Switch back to your original Herdr layout to stop the pane mod as well.

## Uninstall

Quit from the paw menu. Remove the app from Applications or run `brew uninstall --cask dock-of-doom`. If you enabled supervision, switch back to your original Herdr layout first. You can then remove the following dedicated files if you haven't customized them:

- `~/.config/herdr-app/mods/mochi-pane/`
- `~/.config/herdr-app/layouts/mochi-terminals.json`
- `~/Library/Application Support/Mochi Dock/`

## Build and test

On macOS with Xcode Command Line Tools and Node.js:

```sh
node test-header.cjs
./build.sh
Doomnyan.app/Contents/MacOS/Doomnyan --verify
open Doomnyan.app
```

See [packaging and signing](docs/RELEASING.md) for release instructions.

Original code: [MIT](LICENSE). Herdr derivatives: [Apache-2.0](Herdr/LICENSE). Artwork and previews are excluded from MIT. See [NOTICE](NOTICE).
