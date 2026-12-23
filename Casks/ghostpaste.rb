cask "ghostpaste" do
  version "1.1.6"
  sha256 "7edbd8830c6b5ac094ce9a5a886434e9da70b796797e0bdea4fab9e5f7b835ff"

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
