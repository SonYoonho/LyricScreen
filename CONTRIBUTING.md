# Contributing to LyricScreen

Bug reports and pull requests are welcome in Korean or English.

1. Search existing issues. Open an issue first for changes to playback detection, permissions, external services, or overall layout.
2. Fork the repository, create a branch from `main`, and keep the change focused. Preserve the menu bar entry point and the existing panel lifecycle.
3. Run `bash Scripts/check.sh` and the Xcode build below. For visible changes, include the macOS version, the player and what you verified manually. Mention any checks you couldn't run.
4. Open a PR against `main`. Explain the issue, your change, and how you checked it. Only maintainers can merge, after review and passing CI.

Please keep comments that explain constraints or trade-offs. Don't include secrets, signing files, personal logs, full lyrics, or album artwork in issues or commits.

By submitting original work, you agree to license it under GPL-3.0-only. Keep existing notices for third-party files and state the origin and license of any code you bring in.

## Optional AI review

Once CodeRabbit is enabled for this repository, post `@coderabbitai review` as a separate comment on a pull request. Automatic reviews are disabled. CodeRabbit comments are advisory; maintainers still decide whether to merge after CI passes.

## Build and test

Open `LyricScreen.xcodeproj` and select the LyricScreen scheme in Xcode with the macOS 26 SDK or later. For a command-line build and offline checks:

```sh
xcodebuild -project LyricScreen.xcodeproj -scheme LyricScreen \
  -configuration Debug -destination 'generic/platform=macOS' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
bash Scripts/check.sh
```

The build compiles the vendored MediaRemote Adapter. These checks do not need an Apple account or an API key, do not launch the app, and do not exercise current music playback.
