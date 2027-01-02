#!/bin/sh
# Builds build/Pavonis.app, signed for this Mac only, with Herdr Core inside. Its version is in the file VERSION.
# With PAVONIS_FEED, the address of its updates, and PAVONIS_PUBLIC_KEY, the key that verifies them, it updates itself.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "bundle: $*" >&2; exit 1; }

version="$(cat VERSION)"
feed="${PAVONIS_FEED:-}"
[ -z "$feed" ] || [ -n "${PAVONIS_PUBLIC_KEY:-}" ] || fail "PAVONIS_FEED needs PAVONIS_PUBLIC_KEY"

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
# The debug map holds the path of each file on the Mac that built it.
strip -S "$app/Contents/MacOS/Pavonis"
mkdir "$app/Contents/Frameworks"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
ditto "$products/Sparkle.framework" "$sparkle"
/usr/bin/python3 -I - Resources/Sparkle.fr.strings "$sparkle/Resources/fr.lproj/Sparkle.strings" <<'PY'
import plistlib, subprocess, sys
read = lambda path: plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", path]))
texts = {**read(sys.argv[2]), **read(sys.argv[1])}
with open(sys.argv[2], "wb") as file:
    plistlib.dump(texts, file)
PY
codesign --force --options runtime --sign - "$sparkle"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/Pavonis"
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
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>fr</string></array>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
info() { plutil -insert "$1" "-$2" "$3" "$app/Contents/Info.plist"; }
info CFBundleShortVersionString string "$version"
info CFBundleVersion string "$version"
if [ -n "$feed" ]; then
    info SUFeedURL string "$feed"
    info SUPublicEDKey string "$PAVONIS_PUBLIC_KEY"
    # The feed and its notes are signed too, and nothing is opened before its signature is verified.
    info SURequireSignedFeed bool YES
    info SUVerifyUpdateBeforeExtraction bool YES
    # Else Sparkle reads a badly signed feed after 20 days, without its notes.
    info SUSignedFeedFailureExpirationInterval integer 0
    info SUEnableAutomaticChecks bool YES
    info SUScheduledCheckInterval integer 86400
    # No box to install without asking.
    info SUAllowsAutomaticUpdates bool NO
fi

# As released: signing it again would take away Herdr's signature, which macOS ties permissions to.
core="$app/Contents/Helpers/Herdr Core.app"
licences="$app/Contents/Resources/Licenses/Herdr Core"
mkdir -p "$app/Contents/Helpers" "$licences"
tar -xzf "$archive" -C "$app/Contents/Helpers" "Herdr Core.app"
tar -xzf "$archive" -C "$licences" LICENSE THIRD-PARTY-NOTICES
# The packages linked into the app on macOS.
for package in SwiftTerm Sparkle; do
    mkdir -p "$app/Contents/Resources/Licenses/$package"
    cp ".build/checkouts/$package/LICENSE" "$app/Contents/Resources/Licenses/$package/"
done
# The one of Pavonis itself.
mkdir -p "$app/Contents/Resources/Licenses/Pavonis"
cp LICENSE "$app/Contents/Resources/Licenses/Pavonis/"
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
