cask "ghostpaste" do
  version "1.1.0"
  sha256 "70051e57328828912467e1be1179332a7dd84a081b3c937d421185cf3b2750ed"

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
