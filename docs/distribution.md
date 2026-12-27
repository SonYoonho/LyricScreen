# Distribution

The original notarized 1.0 DMG predates the open-source release. It is mirrored without changing the signed payload or its bundled license. The README demos were recorded with a newer build of the source in this repository; the original DMG does not include those changes.

For future builds from this repository:

1. Check out the release commit and run `bash Scripts/check.sh`.
2. Archive the LyricScreen scheme in Xcode with a release signing team, macOS 26 or newer SDK, and both `arm64` and `x86_64`. The build compiles the MediaRemote Adapter from the vendored sources and copies both licenses into the app.
3. Sign the bundled helper and app with Developer ID, notarize and staple the app, and verify both code signatures and the Gatekeeper result. Developer ID credentials are not needed for local development or CI.
4. Package the app and an Applications link in a DMG. Verify the image, calculate its SHA-256 and attach it to the GitHub release. Keep the exact corresponding source available via the matching tag and include the source link in the release notes.
5. Update `Casks/lyricscreen.rb` with the new version and checksum. Update the direct DMG links in both READMEs after the release asset is live. Test downloading and installing the released cask before announcing it.

The app contains no auto-update client. Homebrew users can use `brew upgrade --cask lyricscreen`. Do not publish signing keys, notarization credentials, or build output to the source tree.
