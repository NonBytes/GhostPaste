#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."

install_app=0
launch_app=1
regen_icons=0

for arg in "$@"; do
    case "$arg" in
        --install) install_app=1 ;;
        --no-launch) launch_app=0 ;;
        --regen-icons) regen_icons=1 ;;
        -h|--help)
            cat <<'USAGE'
Usage: zsh scripts/build-app.sh [options]
  --install      Install built app to /Applications/GhostPaste.app and launch it
  --no-launch    With --install, skip relaunching after installing
  --regen-icons  Force regenerating Assets/GhostPaste.png and .icns bundles
USAGE
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

swift build -c release --disable-sandbox --cache-path .build/cache -Xswiftc -module-cache-path -Xswiftc .build/modules
version=$(tr -d '[:space:]' < VERSION)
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

app_icns="$app/Contents/Resources/GhostPaste.icns"
doc_icns="$app/Contents/Resources/GhostPasteDoc.icns"

if (( regen_icons )) || [[ ! -f Assets/GhostPaste.png ]]; then
    swift -module-cache-path .build/icon-modules scripts/generate-icon.swift Assets/GhostPaste.png
fi

if (( regen_icons )) || [[ ! -f "$app_icns" ]] || [[ Assets/GhostPaste.png -nt "$app_icns" ]] || [[ scripts/package-icon.py -nt "$app_icns" ]]; then
    build_icns Assets/GhostPaste.png ".build/GhostPaste.iconset" "$app_icns"
fi

if (( regen_icons )) || [[ ! -f "$doc_icns" ]] || [[ Assets/GhostPaste.png -nt "$doc_icns" ]] || [[ scripts/generate-doc-icon.swift -nt "$doc_icns" ]] || [[ scripts/package-icon.py -nt "$doc_icns" ]]; then
    swift -module-cache-path .build/icon-modules scripts/generate-doc-icon.swift Assets/GhostPaste.png .build/GhostPasteDoc.png
    build_icns .build/GhostPasteDoc.png ".build/GhostPasteDoc.iconset" "$doc_icns"
fi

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
codesign --verify --deep --strict "$app"
echo "Built $app ($version)"

if (( install_app )); then
    pkill -x GhostPaste 2>/dev/null || true
    sleep 0.5
    rm -rf /Applications/GhostPaste.app
    ditto "$app" /Applications/GhostPaste.app
    codesign --verify --deep --strict /Applications/GhostPaste.app
    echo "Installed /Applications/GhostPaste.app ($version)"
    if (( launch_app )); then
        open -a /Applications/GhostPaste.app
    fi
fi
