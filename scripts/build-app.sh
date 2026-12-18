#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
swift build -c release --disable-sandbox --cache-path .build/cache -Xswiftc -module-cache-path -Xswiftc .build/modules
version=$(cat VERSION)
app="dist/GhostPaste.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/MaskData "$app/Contents/MacOS/GhostPaste"
build_icns() {
    local src_png="$1"
    local iconset="$2"
    local out_icns="$3"
    rm -rf "$iconset"
    mkdir -p "$iconset"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$src_png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
        doubled=$((size * 2))
        sips -z "$doubled" "$doubled" "$src_png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    python3 scripts/package-icon.py "$iconset" "$out_icns"
}

swift -module-cache-path .build/icon-modules scripts/generate-icon.swift Assets/GhostPaste.png
build_icns Assets/GhostPaste.png ".build/GhostPaste.iconset" "$app/Contents/Resources/GhostPaste.icns"

swift -module-cache-path .build/icon-modules scripts/generate-doc-icon.swift Assets/GhostPaste.png .build/GhostPasteDoc.png
build_icns .build/GhostPasteDoc.png ".build/GhostPasteDoc.iconset" "$app/Contents/Resources/GhostPasteDoc.icns"
cp Assets/GhostPaste.png "$app/Contents/Resources/GhostPaste.png"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>GhostPaste</string>
<key>CFBundleIdentifier</key><string>local.maskdata.app</string>
<key>CFBundleName</key><string>GhostPaste</string>
<key>CFBundleDisplayName</key><string>GhostPaste</string>
<key>CFBundleIconFile</key><string>GhostPaste.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key>
<array>
<dict>
<key>CFBundleTypeName</key><string>GhostPaste Project</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>CFBundleTypeIconFile</key><string>GhostPasteDoc.icns</string>
<key>CFBundleTypeExtensions</key><array><string>ghostpaste</string></array>
<key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>local.maskdata.ghostpaste</string></array>
</dict>
<dict>
<key>CFBundleTypeName</key><string>Images and PDFs</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>LSItemContentTypes</key><array><string>public.image</string><string>com.adobe.pdf</string></array>
</dict>
</array>
<key>UTExportedTypeDeclarations</key>
<array>
<dict>
<key>UTTypeIdentifier</key><string>local.maskdata.ghostpaste</string>
<key>UTTypeDescription</key><string>GhostPaste Project</string>
<key>UTTypeIconFile</key><string>GhostPasteDoc.icns</string>
<key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>
<key>UTTypeTagSpecification</key>
<dict>
<key>public.filename-extension</key><array><string>ghostpaste</string></array>
</dict>
</dict>
</array>
</dict></plist>
PLIST
xcrun strip -S -x "$app/Contents/MacOS/GhostPaste"
codesign --force --sign - "$app"
echo "Built $app"
