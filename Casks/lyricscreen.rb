cask "lyricscreen" do
  version "1.0.2"
  sha256 "33907ef279b8ca423b420db56b1d799426c4023754b23e4f19f9c8aaec1c0496"

  url "https://github.com/SonYoonho/LyricScreen/releases/download/v#{version}/LyricScreen.dmg"
  name "LyricScreen"
  desc "Synced lyrics in the menu bar or a floating window"
  homepage "https://github.com/SonYoonho/LyricScreen"

  depends_on macos: :tahoe

  app "LyricScreen.app"
end
