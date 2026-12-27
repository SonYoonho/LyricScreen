<p align="center"><img src="docs/images/icon.png" alt="" width="96" height="96"></p>
<h1 align="center">LyricScreen</h1>

<p align="center">
  <a href="https://github.com/SonYoonho/LyricScreen/releases/download/v1.0.0/LyricScreen-1.0.0-universal.dmg"><strong>Download for macOS</strong></a> ·
  <a href="https://github.com/SonYoonho/LyricScreen/releases">Releases</a> ·
  <a href="README.ko.md">한국어</a>
</p>

LyricScreen displays synced lyrics one line at a time in your Mac’s menu bar. The floating window also shows the lines before and after the current lyric.

![LyricScreen on a MacBook desktop with menu bar lyrics and the Dock background](docs/images/04-full-desktop.gif)

## Install

Requires macOS 26 or later. The same installer works on Apple silicon and Intel Macs. The app interface is in Korean.

1. [Download and open the DMG](https://github.com/SonYoonho/LyricScreen/releases/download/v1.0.0/LyricScreen-1.0.0-universal.dmg).
2. Drag LyricScreen to **Applications**, open it, and play a song.
3. To change the display, click the music note in the menu bar and choose **설정 열기…**.

<details>
<summary>Install with Homebrew</summary>

```sh
brew tap sonyoonho/lyricscreen-oss https://github.com/SonYoonho/LyricScreen
brew trust --cask sonyoonho/lyricscreen-oss/lyricscreen
brew install --cask lyricscreen
```

You only need to add and trust the tap once. If your Homebrew version doesn’t have `brew trust`, skip the second line.

</details>

## In action

### Menu bar lyrics

Lyrics change one line at a time as the song plays. The background takes its colors from the album cover.

![Synced lyrics and an album-colored background next to the MacBook notch](docs/images/02-menu-bar-notch.gif)

### Floating lyrics

Switch from the menu bar to a small floating window to see the current lyric and the lines around it.

![The current lyric and nearby lines scrolling in the floating window](docs/images/05-floating-lyrics.gif)

### Dock background

Turn on the Dock background to extend the album cover colors behind the Dock.

![Album colors extending behind the Dock](docs/images/03-dock-background.gif)

## Lyrics and permissions

Lyrics come from [LRCLIB](https://lrclib.net/). If you enable the audio-reactive background, macOS may ask for System Audio Recording permission.

## Updates

LyricScreen doesn’t update itself.

- **DMG:** Download the installer from the [latest release](https://github.com/SonYoonho/LyricScreen/releases/latest) and replace the existing app.
- **Homebrew:** Run `brew update`, then `brew upgrade --cask lyricscreen`.

## Contributing and license

See the [contributing guide](CONTRIBUTING.md) for build instructions, tests, and pull requests.

The source code is [GPL-3.0-only](LICENSE). The original 1.0 installer predates the source release and keeps its [bundled license](docs/1.0-binary-LICENSE.txt). The source license does not cover third-party lyrics or album artwork. See [third-party notices](NOTICE.md).
