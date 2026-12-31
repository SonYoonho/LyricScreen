<p align="center"><img src="docs/images/icon.png" alt="" width="96" height="96"></p>
<h1 align="center">LyricScreen</h1>

<p align="center">
  <a href="https://github.com/SonYoonho/LyricScreen/releases/latest/download/LyricScreen.dmg"><strong>Download for macOS</strong></a> ·
  <a href="https://github.com/SonYoonho/LyricScreen/releases">Releases</a> ·
  <a href="README.ko.md">한국어</a>
</p>

LyricScreen displays synced lyrics one line at a time in your Mac’s menu bar. The floating window also shows the lines before and after the current lyric.

![LyricScreen on a MacBook desktop with menu bar lyrics and the Dock background](docs/images/04-full-desktop.gif)

## Install

Requires macOS 26 or later. The same installer works on Apple silicon and Intel Macs. The app interface is in Korean.

1. [Download and open the DMG](https://github.com/SonYoonho/LyricScreen/releases/latest/download/LyricScreen.dmg).
2. Drag LyricScreen to **Applications**, open it, and play a song.
3. To change the display, click the LyricScreen icon in the menu bar and choose **설정 열기…**.

<details>
<summary>Install with Homebrew</summary>

```sh
brew tap sonyoonho/lyricscreen-oss https://github.com/SonYoonho/LyricScreen
brew install --cask sonyoonho/lyricscreen-oss/lyricscreen
```

You only need to add the tap once.

</details>

## In action

### Menu bar lyrics

Lyrics change one line at a time as the song plays. The background takes its colors from the album cover.

Hovering over the lyrics temporarily hides the overlay, revealing the menus and icons underneath.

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

From 1.0.3, choose **업데이트 확인… (Check for Updates…)** from the LyricScreen menu. You can turn on automatic checks and installation in 설정 (Settings) → 정보 (About). Automatic installation is off by default.

Updating from 1.0.2 or earlier? Replace the app with the [latest release](https://github.com/SonYoonho/LyricScreen/releases/latest), or run `brew update` followed by `brew upgrade --cask sonyoonho/lyricscreen-oss/lyricscreen` if you installed with Homebrew.

## Contributing and license

See the [contributing guide](CONTRIBUTING.md) for build instructions, tests, and pull requests.

Source code: [GPL-3.0-only](LICENSE) · [Notices](NOTICE.md).
