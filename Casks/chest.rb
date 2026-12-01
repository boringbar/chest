cask "chest" do
  version "0.2.7"
  sha256 "0c6fad1f6290429de25ed7a8855a3a9e44c3e96017a66d33274dee40c4d16eac"

  url "https://files.boringbar.app/chest/Chest-#{version}.zip"
  name "Chest"
  desc "Hide menu bar items away into a separate space"
  homepage "https://github.com/boringbar/chest"

  livecheck do
    url "https://files.boringbar.app/chest/appcast.xml"
    strategy :sparkle, &:short_version
  end

  # Chest updates itself with Sparkle.
  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :golden_gate

  app "Chest.app"

  # A normal quit makes Chest put every hidden item back in the menu bar before it goes.
  uninstall quit: "app.boringbar.chest"

  zap trash: [
    "~/Library/Caches/app.boringbar.chest",
    "~/Library/HTTPStorages/app.boringbar.chest",
    "~/Library/Preferences/app.boringbar.chest.plist",
  ]

  caveats <<~EOS
    Chest needs Accessibility and Full Disk Access, and asks for both on first launch.
    After switching on Full Disk Access, choose "Quit & Reopen" when macOS asks.
  EOS
end
