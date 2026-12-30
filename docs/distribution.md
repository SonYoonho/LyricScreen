# Distribution

The original notarized 1.0 DMG predates the open-source release and retains its bundled license. The 1.0.1 release contains the newer source shown in the README demos.

For future builds from this repository:

1. Check out the release commit and run `bash Scripts/check.sh`.
2. Archive the LyricScreen scheme in Xcode with a release signing team, macOS 26 or newer SDK, and both `arm64` and `x86_64`. The build compiles the MediaRemote Adapter from the vendored sources and copies both licenses into the app.
3. Sign the bundled helper and app with Developer ID, notarize and staple the app, and verify both code signatures and the Gatekeeper result. Developer ID credentials are not needed for local development or CI.
4. Package the app and an Applications link in a DMG. Verify the image, calculate its SHA-256 and attach it to the GitHub release. Keep the exact corresponding source available via the matching tag and include the source link in the release notes.
5. Attach the DMG as `LyricScreen.dmg` so the README's latest-release download links remain stable. Update `Casks/lyricscreen.rb` with the new version and checksum. Test downloading and installing the released cask before announcing it.

From 1.0.3, LyricScreen supports in-app updates through Sparkle. See [Preparing a release](releasing.md) for packaging and publishing the signed update feed. Users of 1.0.2 or earlier must update manually once. Homebrew users can use `brew upgrade --cask sonyoonho/lyricscreen-oss/lyricscreen`. Do not publish signing keys, notarization credentials, or build output to the source tree.
