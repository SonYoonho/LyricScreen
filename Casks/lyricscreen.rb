cask "lyricscreen" do
  version "1.0.0"
  sha256 "53134436809d4a2a42987273296333ee0f088e6b963a6f71c31c2cd8e406112f"

  url "https://github.com/SonYoonho/LyricScreen/releases/download/v#{version}/LyricScreen-#{version}-universal.dmg"
  name "LyricScreen"
  desc "Synced lyrics in the menu bar or a floating window"
  homepage "https://github.com/SonYoonho/LyricScreen"

  depends_on macos: :tahoe

  app "LyricScreen.app"
end
