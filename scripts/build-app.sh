#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
swift build -c release --disable-sandbox --cache-path .build/cache -Xswiftc -module-cache-path -Xswiftc .build/modules
version=$(cat VERSION)
app="dist/PromptShield.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/MaskData "$app/Contents/MacOS/PromptShield"
swift -module-cache-path .build/icon-modules scripts/generate-icon.swift Assets/PromptShield.png
iconset=".build/PromptShield.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/PromptShield.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    doubled=$((size * 2))
    sips -z "$doubled" "$doubled" Assets/PromptShield.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
python3 scripts/package-icon.py "$iconset" "$app/Contents/Resources/PromptShield.icns"
cp Assets/PromptShield.png "$app/Contents/Resources/PromptShield.png"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PromptShield</string>
<key>CFBundleIdentifier</key><string>local.maskdata.app</string>
<key>CFBundleName</key><string>PromptShield</string>
<key>CFBundleDisplayName</key><string>PromptShield</string>
<key>CFBundleIconFile</key><string>PromptShield.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
xcrun strip -S -x "$app/Contents/MacOS/PromptShield"
codesign --force --sign - "$app"
echo "Built $app"
