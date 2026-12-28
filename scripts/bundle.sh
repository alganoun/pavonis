#!/bin/sh
# Builds build/Pavonis.app, signed for this Mac only, with Herdr Core inside.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "bundle: $*" >&2; exit 1; }

# The version Pavonis was measured with. The checksum is the one of its release:
# https://releases.herdr.dev/core/<version>/manifest.json
core_version=0.1.23
core_sha256=42627cb9328d181b80aaa82f64e4f404fd7df12f9f8c723269d7208d5ea76d09
[ "$(uname -m)" = arm64 ] || fail "the Herdr Core shipped in Pavonis is for Apple silicon"
archive=".build/herdr-core/$core_version-macos-aarch64.tar.gz"
intact() { echo "$core_sha256  $archive" | shasum -a 256 --check --status 2>/dev/null; }
if ! intact; then
    mkdir -p "${archive%/*}"
    curl -fsSL "https://releases.herdr.dev/core/$core_version/herdr-core-macos-aarch64.tar.gz" -o "$archive"
    intact || fail "the download of Herdr Core $core_version does not have the expected checksum"
fi

swift build -c release --product Pavonis
products="$(swift build -c release --show-bin-path)"
app="build/Pavonis.app"
rm -rf "build/Pavonis.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$products/Pavonis" "$app/Contents/MacOS/"
for bundle in "$products"/*.bundle; do [ -d "$bundle" ] && cp -R "$bundle" "$app/Contents/Resources/"; done
temporary="$(mktemp -d)"
trap 'rm -rf "$temporary"' EXIT
iconset="$temporary/AppIcon.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z $size $size Resources/AppIcon.png --out "$iconset/icon_${size}x$size.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$iconset/icon_${size}x$size@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Pavonis</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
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

# As released: signing it again would take away Herdr's signature, which macOS ties permissions to.
core="$app/Contents/Helpers/Herdr Core.app"
licences="$app/Contents/Resources/Licenses/Herdr Core"
mkdir -p "$app/Contents/Helpers" "$licences"
tar -xzf "$archive" -C "$app/Contents/Helpers" "Herdr Core.app"
tar -xzf "$archive" -C "$licences" LICENSE THIRD-PARTY-NOTICES
# The only package linked into the app on macOS.
mkdir -p "$app/Contents/Resources/Licenses/SwiftTerm"
cp .build/checkouts/SwiftTerm/LICENSE "$app/Contents/Resources/Licenses/SwiftTerm/"
# The logos of the agents, which are files of the resource bundle too.
mkdir -p "$app/Contents/Resources/Licenses/Lobe Icons"
cp Sources/Pavonis/Logos/LICENSE "$app/Contents/Resources/Licenses/Lobe Icons/LICENSE"
# The fonts, which are files of the resource bundle.
for font in Geist "JetBrains Mono"; do
    mkdir -p "$app/Contents/Resources/Licenses/$font"
    cp "Sources/Pavonis/Fonts/$font/OFL.txt" "$app/Contents/Resources/Licenses/$font/OFL.txt"
done
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
codesign --verify --strict -R '=identifier "dev.herdr.core" and anchor apple generic and certificate leaf[subject.OU] = "2W9652Q7QR"' "$core"
echo "$app"
