cask "chest" do
  version "0.2.8"
  sha256 "e94918d34d1fd45ff278f3adb9168b78749d3a76ec16a3e19b58b3e6d987d35f"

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
    Chest requires macOS 27.3 or later.
    On first launch it walks you through granting System & App Protection Override
    (formerly Accessibility) and access to two menu bar files.
  EOS
end
