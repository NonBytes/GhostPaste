cask "ghostpaste" do
  version "1.0.4"
  sha256 "7eac290374c543c5422898dcdab82a8d63714a58248b6fe70825aacd768e1c8f"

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
