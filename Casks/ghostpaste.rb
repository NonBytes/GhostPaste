cask "ghostpaste" do
  version "1.1.1"
  sha256 "7f47f5f1d951dcab88062424c8b5fb1dd00d54021f637eab3f2cffdf95c1fc3b"

  url "https://github.com/NonBytes/GhostPaste/releases/download/v#{version}/GhostPaste-#{version}-macos-arm64.zip"
  name "GhostPaste"
  desc "Offline macOS app to mask sensitive text, screenshots, and PDFs before sharing with AI"
  homepage "https://github.com/NonBytes/GhostPaste"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "GhostPaste.app"

  zap trash: [
    "~/Library/Preferences/local.maskdata.app.plist",
    "~/Library/Application Support/GhostPaste",
  ]
end
