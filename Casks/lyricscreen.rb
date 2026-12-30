cask "lyricscreen" do
  version "1.0.3"
  sha256 "6e6aabe0531b952fa8a46979fe7042d89f81d88b50801bd0ec864c4b5e0cb02e"

  url "https://github.com/SonYoonho/LyricScreen/releases/download/v#{version}/LyricScreen.dmg"
  name "LyricScreen"
  desc "Synced lyrics in the menu bar or a floating window"
  homepage "https://github.com/SonYoonho/LyricScreen"

  auto_updates true
  depends_on macos: :tahoe

  app "LyricScreen.app"
end
