# Releasing Dock of Doom

1. Set the version and increment `CFBundleVersion` in `Info.plist`. Run
   `./package.sh` on macOS with the Swift toolchain and Node.js installed.
2. Mount the DMG, verify the signature and test the packaged app. For Developer ID
   builds, set `DEVELOPER_ID` to the signing identity and `NOTARY_PROFILE` to a
   configured notarytool Keychain profile before packaging.
3. Tag the tested commit as `v<version>`. Publish the DMG and its SHA-256 file
   together. Mark ad-hoc builds as prereleases and disclose the Gatekeeper warning.
4. Update `version` and `sha256` in `edjin02/homebrew-tap/Casks/dock-of-doom.rb`
   using the **published** DMG's checksum.

For automated ad-hoc prereleases, a maintainer with workflow write access can
install `docs/release.yml` as `.github/workflows/release.yml` **before** pushing
the next tag. It checks the version, builds and verifies both architectures,
then uploads the disk image and checksum. It does not use signing secrets.
