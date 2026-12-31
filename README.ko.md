<p align="center"><img src="docs/images/icon.png" alt="" width="96" height="96"></p>
<h1 align="center">LyricScreen</h1>

<p align="center">
  <a href="https://github.com/SonYoonho/LyricScreen/releases/latest/download/LyricScreen.dmg"><strong>macOS용 다운로드</strong></a> ·
  <a href="https://github.com/SonYoonho/LyricScreen/releases">릴리스</a> ·
  <a href="README.md">English</a>
</p>

LyricScreen은 재생 중인 곡의 가사를 Mac의 메뉴 막대에 한 줄씩 띄우는 앱입니다. 플로팅 창에서는 앞뒤 가사도 함께 볼 수 있습니다.

![메뉴 막대 가사와 Dock 배경을 함께 켠 맥북 바탕화면](docs/images/04-full-desktop.gif)

## 설치

macOS 26 이상에서 실행됩니다. Apple Silicon과 Intel Mac 모두 같은 설치 파일을 사용합니다.

1. [설치 파일(DMG)](https://github.com/SonYoonho/LyricScreen/releases/latest/download/LyricScreen.dmg)을 내려받아 엽니다.
2. LyricScreen을 **응용 프로그램** 폴더로 옮긴 뒤 앱을 열고 음악을 틉니다.
3. 표시 방식을 바꾸려면 메뉴 막대의 LyricScreen 아이콘에서 **설정 열기…**를 선택합니다.

<details>
<summary>Homebrew로 설치</summary>

```sh
brew tap sonyoonho/lyricscreen-oss https://github.com/SonYoonho/LyricScreen
brew install --cask sonyoonho/lyricscreen-oss/lyricscreen
```

Tap은 처음 한 번만 추가하면 됩니다.

</details>

## 사용 화면

### 메뉴 막대 가사

노래에 맞춰 가사가 한 줄씩 바뀝니다. 배경색은 앨범 커버에서 가져옵니다.

메뉴 막대의 가사 위에 마우스를 올리면 가사 표시가 잠시 사라져, 가려졌던 메뉴와 아이콘이 보입니다.

![맥북 노치 옆에 표시되는 가사와 앨범 배경](docs/images/02-menu-bar-notch.gif)

### 플로팅 창

메뉴 막대 대신 작은 창을 띄워 현재 가사와 앞뒤 줄을 함께 볼 수 있습니다.

![현재 가사와 앞뒤 줄이 표시되는 플로팅 창](docs/images/05-floating-lyrics.gif)

### Dock 배경

Dock 배경 확장을 켜면 앨범 커버에서 가져온 색이 Dock 뒤에도 표시됩니다.

![앨범 색이 Dock 뒤로 번지는 모습](docs/images/03-dock-background.gif)

## 가사와 권한

가사는 [LRCLIB](https://lrclib.net/)에서 가져옵니다. 음악에 반응하는 배경을 켜면 macOS가 시스템 오디오 녹음 권한을 요청할 수 있습니다.

## 업데이트

1.0.3부터 메뉴 막대의 LyricScreen 아이콘에서 **업데이트 확인…**을 선택할 수 있습니다. 자동 확인과 자동 설치는 설정 → 정보에서 켜거나 끌 수 있으며, 자동 설치는 기본으로 꺼져 있습니다.

1.0.2 이하를 쓰고 있다면 [최신 릴리스](https://github.com/SonYoonho/LyricScreen/releases/latest)에서 앱을 받아 기존 앱을 교체하세요. Homebrew로 설치했다면 `brew update`를 실행한 뒤 `brew upgrade --cask sonyoonho/lyricscreen-oss/lyricscreen`을 실행하세요.

## 개발과 라이선스

빌드와 테스트, PR 제출 방법은 [기여 가이드](CONTRIBUTING.md)에 있습니다.

소스 코드: [GPL-3.0-only](LICENSE) · [라이선스 고지](NOTICE.md).
