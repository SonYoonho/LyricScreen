<p align="center"><img src="docs/images/icon.png" alt="" width="96" height="96"></p>
<h1 align="center">LyricScreen</h1>

<p align="center">
  <a href="https://github.com/SonYoonho/LyricScreen/releases/download/v1.0.0/LyricScreen-1.0.0-universal.dmg"><strong>macOS용 다운로드</strong></a> ·
  <a href="https://github.com/SonYoonho/LyricScreen/releases">릴리스</a> ·
  <a href="README.md">English</a>
</p>

LyricScreen은 재생 중인 곡의 가사를 Mac의 메뉴 막대에 한 줄씩 띄우는 앱입니다. 플로팅 창에서는 앞뒤 가사도 함께 볼 수 있습니다.

![메뉴 막대 가사와 Dock 배경을 함께 켠 맥북 바탕화면](docs/images/04-full-desktop.gif)

## 설치

macOS 26 이상에서 실행됩니다. Apple Silicon과 Intel Mac 모두 같은 설치 파일을 사용합니다.

1. [설치 파일(DMG)](https://github.com/SonYoonho/LyricScreen/releases/download/v1.0.0/LyricScreen-1.0.0-universal.dmg)을 내려받아 엽니다.
2. LyricScreen을 **응용 프로그램** 폴더로 옮긴 뒤 앱을 열고 음악을 틉니다.
3. 표시 방식을 바꾸려면 메뉴 막대의 음표 아이콘에서 **설정 열기…**를 선택합니다.

<details>
<summary>Homebrew로 설치</summary>

```sh
brew tap sonyoonho/lyricscreen-oss https://github.com/SonYoonho/LyricScreen
brew trust --cask sonyoonho/lyricscreen-oss/lyricscreen
brew install --cask lyricscreen
```

Tap 추가와 신뢰 설정은 처음 한 번만 하면 됩니다. 사용 중인 Homebrew에 `brew trust`가 없다면 두 번째 줄은 건너뛰세요.

</details>

## 사용 화면

### 메뉴 막대 가사

노래에 맞춰 가사가 한 줄씩 바뀝니다. 배경색은 앨범 커버에서 가져옵니다.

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

자동 업데이트는 지원하지 않습니다.

- **DMG:** [최신 릴리스](https://github.com/SonYoonho/LyricScreen/releases/latest)에서 설치 파일을 내려받아 기존 앱을 교체하세요.
- **Homebrew:** `brew update`를 실행한 뒤 `brew upgrade --cask lyricscreen`을 실행하세요.

## 개발과 라이선스

빌드와 테스트, PR 제출 방법은 [기여 가이드](CONTRIBUTING.md)에 있습니다.

소스 코드는 [GPL-3.0-only](LICENSE)로 배포합니다. 소스를 공개하기 전에 만든 1.0 설치 파일에는 [기존 사용 조건](docs/1.0-binary-LICENSE.txt)이 적용됩니다. 가사와 앨범 이미지는 이 소스 코드 라이선스의 대상이 아닙니다. 자세한 내용은 [서드파티 고지](NOTICE.md)를 참고하세요.
