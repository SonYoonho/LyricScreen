cask "lyricscreen" do
  version "1.0.1"
  sha256 "ab869882422c0f5b5dac20677f9faf74c5a7e2990877ce599e90c7fd94aa0760"

  url "https://github.com/SonYoonho/LyricScreen/releases/download/v#{version}/LyricScreen.dmg"
  name "LyricScreen"
  desc "Synced lyrics in the menu bar or a floating window"
  homepage "https://github.com/SonYoonho/LyricScreen"

  depends_on macos: :tahoe

  app "LyricScreen.app"
end
