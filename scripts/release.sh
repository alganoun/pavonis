#!/bin/sh
# Makes a release of the version in the file VERSION, and publishes nothing: build/Pavonis-<version>.dmg, to install it.
# With a Developer ID, the same app is in a .zip too.
# With PAVONIS_FEED, the https address where its updates will be, also build/updates/, the folder to put there: the same
# image, the notes of docs/releases/<version>.md and the feed, all signed with the key of the updates.
# usage: scripts/release.sh            with a Developer ID, signs the app and sends it to Apple, for any Mac with Apple
#                                      silicon. Without one, for this Mac only. README.md says what it needs, under "Share it".
#        scripts/release.sh --trial    as without a Developer ID, and leaves the app in build/release/Pavonis.app
#        scripts/release.sh --trial --app <Pavonis.app>    of this app, not of a new build, for scripts/updates.sh
# The logos of the agents are taken out: their owners have not allowed them in another app.
set -eu
cd "$(dirname "$0")/.."
fail() { echo "release: $*" >&2; exit 1; }

trial=false
given=
while [ $# -gt 0 ]; do
    case "$1" in
        --trial) trial=true ;;
        --app) given="${2:?}" && shift ;;
        *) fail "unknown option $1" ;;
    esac
    shift
done

# Everything that can be missing is asked before the build, which takes minutes.
identity=-
if ! $trial; then
    found="$(security find-identity -v -p codesigning)" || fail "the Keychain does not say which certificates it has"
    identity="$(echo "$found" | awk '/"Developer ID Application: / { print $2 }')"
    [ "$(echo "$identity" | wc -l)" -eq 1 ] || fail "several Developer ID Application certificates in the Keychain"
fi
# The name that `notarytool store-credentials` gave to the password.
profile=pavonis
feed="${PAVONIS_FEED:-}"
if [ -z "$identity" ]; then
    # Sparkle would install it in place of a notarized app: a certificate that expired must not go unseen.
    [ -z "$feed" ] || fail "no Developer ID in the Keychain. For updates of your own Mac only, add --trial"
    echo "release: no Developer ID in the Keychain, so this release is for this Mac only" >&2
    identity=-
elif [ "$identity" != - ]; then
    xcrun notarytool history --keychain-profile "$profile" >/dev/null ||
        fail "notarytool cannot sign in to Apple, see \"Share it\" in README.md"
fi

if [ -n "$feed" ]; then
    version="$(cat VERSION)"
    case "$feed" in https://*/*.xml | http://127.0.0.1:*/*.xml) ;; *) fail "$feed is not the https address of an .xml file" ;; esac
    notes="docs/releases/$version.md"
    [ -s "$notes" ] || fail "$notes is missing: it says to the user, in French, what is new"

    # The private key stays in the Keychain, where only the tools of Sparkle read it. A check gives a file of its own.
    swift package resolve >&2
    sparkle=.build/artifacts/sparkle/Sparkle/bin
    if [ -n "${PAVONIS_UPDATE_KEY:-}" ]; then
        set -- --ed-key-file "$PAVONIS_UPDATE_KEY"
    else
        set -- --account pavonis
        PAVONIS_PUBLIC_KEY="$("$sparkle/generate_keys" "$@" -p)" ||
            fail "no key for the updates in the Keychain, see \"Updates\" in README.md"
    fi
    export PAVONIS_PUBLIC_KEY

    # Sparkle offers only what is newer than the installed version.
    published="$(mktemp)"
    trap 'rm -f "$published"' EXIT
    code="$(curl -sSL -o "$published" -w '%{http_code}' "$feed")" || fail "$feed does not answer"
    case "$code" in
        200) /usr/bin/python3 -I - "$version" "$published" <<'PY' || fail "VERSION must be newer than what is at $feed" ;;
import sys, xml.etree.ElementTree as tree
# As Sparkle, for which 0.2 is 0.2.0.
number = lambda text: [int(part) for part in (text + ".0.0.0").split(".")][:4]
there = [one.text for one in tree.parse(sys.argv[2]).iter("{http://www.andymatuschak.org/xml-namespaces/sparkle}version")]
sys.exit(any(number(one) >= number(sys.argv[1]) for one in there))
PY
        404) echo "release: nothing at $feed yet, so this is the first release" >&2 ;;
        *) fail "$feed answers $code" ;;
    esac
fi

# The results are there only once everything is done, whatever stops this script.
rm -rf build/Pavonis-*.dmg build/Pavonis-*.zip build/updates
if [ -z "$given" ]; then
    scripts/bundle.sh >&2
    given=build/Pavonis.app
fi
app=build/release/Pavonis.app
rm -rf build/release
mkdir -p build/release/image
ditto "$given" "$app"
rm -rf "$app/Contents/Resources/Pavonis_Pavonis.bundle/Contents/Resources/Logos" "$app/Contents/Resources/Licenses/Lobe Icons"
left="$(find "$app" -name '*.svg')"
[ -z "$left" ] || fail "a logo is still in the app: $left"

# Sends a file to Apple. A refusal is not an error for notarytool, so its answer is read.
notarize() {
    answer=build/release/notarization.json
    xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json >"$answer" ||
        fail "Apple did not get $1 or did not answer: $(cat "$answer")"
    if [ "$(plutil -extract status raw "$answer")" != Accepted ]; then
        xcrun notarytool log "$(plutil -extract id raw "$answer")" --keychain-profile "$profile" >&2 || true
        fail "Apple refused $1"
    fi
}

# The core inside keeps the signature of Herdr, which is notarized too.
if [ "$identity" = - ]; then
    # Sparkle and the app have no team in common then, and the hardened runtime would not load it.
    codesign --force --options runtime --entitlements Resources/local.entitlements --sign - "$app"
else
    framework="$app/Contents/Frameworks/Sparkle.framework"
    for inside in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do
        codesign --force --options runtime --timestamp --preserve-metadata=entitlements --sign "$identity" \
            "$framework/Versions/B/$inside"
    done
    codesign --force --options runtime --timestamp --sign "$identity" "$framework"
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi
codesign --verify --strict --deep "$app"
if [ "$identity" != - ]; then
    ditto -c -k --keepParent "$app" build/release/to-apple.zip
    notarize build/release/to-apple.zip
    # With the ticket of Apple inside, it opens without a connection too.
    xcrun stapler staple "$app" >&2
    spctl --assess --type execute "$app" || fail "macOS would not open this app on another Mac"
fi

# What the window of the image shows, and where, is in the .DS_Store. To change it, arrange the window of a writable
# image in the Finder, and copy its .DS_Store.
name="Pavonis-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
image="build/release/$name.dmg"
ditto "$app" build/release/image/Pavonis.app
ln -s /Applications build/release/image/Applications
cp Resources/disk-image.DS_Store build/release/image/.DS_Store
hdiutil create -quiet -volname Pavonis -srcfolder build/release/image -fs HFS+ -format ULFO "$image"
rm -rf build/release/image
if [ "$identity" != - ]; then
    codesign --timestamp --sign "$identity" "$image"
    notarize "$image"
    xcrun stapler staple "$image" >&2
fi

if [ -n "$feed" ]; then
    updates=build/release/updates
    mkdir "$updates"
    cp "$image" "$updates/"
    cp "$notes" "$updates/$name.md"
    "$sparkle/generate_appcast" "$@" --embed-release-notes --maximum-deltas 0 -o "$updates/${feed##*/}" "$updates" >&2
    grep -q 'sparkle:edSignature=' "$updates/${feed##*/}" || fail "the key does not sign for the one in the app"
    "$sparkle/sign_update" "$@" --verify "$updates/${feed##*/}" >&2 || fail "the feed is not signed"
fi
[ "$identity" = - ] || ditto -c -k --keepParent "$app" "build/release/$name.zip"
[ "$identity" = - ] || mv "build/release/$name.zip" build/
mv "$image" build/
if [ -n "$feed" ]; then
    mv "$updates" build/updates
    echo build/updates
fi
echo "build/$name.dmg"
