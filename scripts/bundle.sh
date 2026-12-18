#!/bin/sh
# Builds build/Pavonis.app, signed for this Mac only. Works without Xcode.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product Pavonis
products="$(swift build -c release --show-bin-path)"
app="build/Pavonis.app"
rm -rf "build/Pavonis.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Pavonis" "$app/Contents/MacOS/"
for bundle in "$products"/*.bundle; do [ -d "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"; done
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Pavonis</string>
    <key>CFBundleIdentifier</key><string>dev.pavonis.app</string>
    <key>CFBundleName</key><string>Pavonis</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleDevelopmentRegion</key><string>fr</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "$app"
