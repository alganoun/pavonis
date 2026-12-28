#!/bin/sh
# Makes build/Pavonis-<version>.zip, which opens on any Mac with Apple silicon: signed with a Developer ID, notarized by
# Apple, and without the logos of the agents, whose owners have not allowed them in another app.
# usage: scripts/release.sh            sends the app to Apple. README.md says what it needs, under "Share it".
#        scripts/release.sh --trial    sends nothing: build/release/Pavonis.app, signed for this Mac only, to check it here
set -eu
cd "$(dirname "$0")/.."
fail() { echo "release: $*" >&2; exit 1; }

trial=false
case "${1:-}" in
    "") ;;
    --trial) trial=true ;;
    *) fail "unknown option $1" ;;
esac

# The name that `notarytool store-credentials` gave to the password.
profile=pavonis
identity=-
if ! $trial; then
    # Before the build, which takes minutes.
    identity="$(security find-identity -v -p codesigning | awk '/"Developer ID Application: / { print $2 }')"
    [ -n "$identity" ] || fail "no Developer ID Application certificate in the Keychain, see \"Share it\" in README.md"
    [ "$(echo "$identity" | wc -l)" -eq 1 ] || fail "several Developer ID Application certificates in the Keychain"
    xcrun notarytool history --keychain-profile "$profile" >/dev/null ||
        fail "notarytool cannot sign in to Apple, see \"Share it\" in README.md"
fi

# The zip is there only once macOS accepts what it holds, whatever stops this script.
$trial || rm -f build/Pavonis-*.zip
scripts/bundle.sh >&2
app=build/release/Pavonis.app
rm -rf build/release
mkdir -p build/release
ditto build/Pavonis.app "$app"
rm -r "$app/Contents/Resources/Pavonis_Pavonis.bundle/Contents/Resources/Logos" "$app/Contents/Resources/Licenses/Lobe Icons"
left="$(find "$app" -name '*.svg')"
[ -z "$left" ] || fail "a logo is still in the app: $left"

# The core inside keeps the signature of Herdr, which is notarized too.
if $trial; then
    codesign --force --options runtime --sign - "$app"
else
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --strict --deep "$app"
if $trial; then
    echo "$app"
    exit
fi

zip="build/Pavonis-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist").zip"
sent=build/release/to-apple.zip
# A refusal is not an error for notarytool, so its answer is read.
ditto -c -k --keepParent "$app" "$sent"
answer=build/release/notarization.json
xcrun notarytool submit "$sent" --keychain-profile "$profile" --wait --output-format json >"$answer" ||
    fail "Apple did not get the app or did not answer: $(cat "$answer")"
if [ "$(plutil -extract status raw "$answer")" != Accepted ]; then
    xcrun notarytool log "$(plutil -extract id raw "$answer")" --keychain-profile "$profile" >&2 || true
    fail "Apple refused the app"
fi
# With the ticket of Apple inside, it opens without a connection too.
xcrun stapler staple "$app" >&2
spctl --assess --type execute "$app" || fail "macOS would not open this app on another Mac"
ditto -c -k --keepParent "$app" "$zip"
echo "$zip"
