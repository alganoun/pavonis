# Make a release

`scripts/release.sh` makes `build/Pavonis-<version>.dmg`. The version is in the file `VERSION`: raise it before each release.

Without a certificate of Apple, macOS asks each user to allow the app in its settings. To avoid it, the script signs the app and has it
notarized by Apple. It needs this, once:

1. A membership of the [Apple Developer Program](https://developer.apple.com/programs/), which is paid every year.
2. A certificate: in Xcode, **Settings > Accounts > Manage Certificates**, then **+** and **Developer ID Application**.
3. An app-specific password, made on [account.apple.com](https://account.apple.com), then kept in the Keychain by this command,
   which asks for it:

   ```sh
   xcrun notarytool store-credentials pavonis --apple-id <your Apple account> --team-id <your team>
   ```

`scripts/release.sh --trial` needs none of it and sends nothing. It also leaves the app in `build/release/`.

## Updates

Pavonis updates itself with [Sparkle](https://sparkle-project.org) when it is built with the address of its updates. Each update is
signed with a key of yours. Make it once, with this command, which keeps it in your Keychain:

```sh
swift package resolve && .build/artifacts/sparkle/Sparkle/bin/generate_keys --account pavonis
```

Keep a copy of the key in a safe place: `generate_keys --account pavonis -x <file>` writes it. Without the key, no installed Pavonis can be
updated again.

For each release:

1. Raise `VERSION`, and write what is new in `docs/releases/<version>.md`, in English: the user reads it before they install.
2. Run this. macOS may ask to let the tools of Sparkle use the key.

   ```sh
   PAVONIS_FEED=https://github.com/samkincaid/pavonis/releases/latest/download/appcast.xml scripts/release.sh
   ```

   Without a certificate of Apple, add `--trial`.

3. The script publishes nothing. Publish the files of `build/updates/` as a release of GitHub, whose last one is at that address:

   ```sh
   gh release create "v$(cat VERSION)" build/updates/* --title "Pavonis $(cat VERSION)" --notes-file "docs/releases/$(cat VERSION).md"
   ```

The address stays in each installed app, so it must not change. The script refuses a version that is not newer than what is there.
