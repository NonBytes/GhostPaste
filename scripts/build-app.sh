#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
swift build -c release --disable-sandbox --cache-path .build/cache -Xswiftc -module-cache-path -Xswiftc .build/modules
version=$(cat VERSION)
app="dist/RedactLens.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/MaskData "$app/Contents/MacOS/RedactLens"
swift -module-cache-path .build/icon-modules scripts/generate-icon.swift Assets/RedactLens.png
iconset=".build/RedactLens.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/RedactLens.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
    doubled=$((size * 2))
    sips -z "$doubled" "$doubled" Assets/RedactLens.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
python3 scripts/package-icon.py "$iconset" "$app/Contents/Resources/RedactLens.icns"
cp Assets/RedactLens.png "$app/Contents/Resources/RedactLens.png"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>RedactLens</string>
<key>CFBundleIdentifier</key><string>local.maskdata.app</string>
<key>CFBundleName</key><string>RedactLens</string>
<key>CFBundleDisplayName</key><string>RedactLens</string>
<key>CFBundleIconFile</key><string>RedactLens.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key>
<array><dict>
<key>CFBundleTypeName</key><string>Images and PDFs</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.image</string><string>com.adobe.pdf</string></array>
</dict></array>
</dict></plist>
PLIST
xcrun strip -S -x "$app/Contents/MacOS/RedactLens"
codesign --force --sign - "$app"
echo "Built $app"
