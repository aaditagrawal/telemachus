# Release Guide

Releases are intentionally stricter than local development builds. A public
release tag must use numeric `MAJOR.MINOR.PATCH`, optionally prefixed with `v`
and optionally followed by a prerelease identifier. It must have a matching
`CHANGELOG.md` section and be pushed from a clean commit that has passed CI.
Android and macOS bundle versions use the numeric core of the tag. Android
version codes use a `100000` Telemachus epoch so the reset version line remains
newer than historical `0.x` builds.

## Declare repository ownership

Repository setup and release ownership:

1. Create the Telemachus-owned repository and configure it as `origin`.
2. Keep the original SideScreen repository as `upstream`.
3. Keep the website's `repository-url` meta value pointed at the canonical
   Telemachus repository.
4. For a public repository, enable GitHub private vulnerability reporting and
   verify the report form before announcing the repository or release.

The release script refuses to push when `origin` is absent, matches `upstream`,
the worktree is dirty, the current branch is not `main`, or local `HEAD`
differs from `origin/main`. The tag workflow independently rejects a tag that
does not point exactly at `origin/main`.

## Android signing

Store the following GitHub Actions secrets:

- `TELEMACHUS_KEYSTORE_BASE64`: base64-encoded release keystore;
- `TELEMACHUS_KEYSTORE_PASSWORD`;
- `TELEMACHUS_KEY_ALIAS`; and
- `TELEMACHUS_KEY_PASSWORD`.

The workflow decodes the keystore into the runner's temporary directory and
passes the corresponding `TELEMACHUS_KEYSTORE_FILE` path to Gradle. Release
assembly fails when any credential is missing, and the workflow rejects the
standard Android debug certificate.

Back up the keystore and passwords offline. Losing them prevents trusted
in-place updates to the existing Android application ID.

Release CI also requires the signing certificate SHA-256 fingerprint to match
the established Telemachus update key:

```text
9202835a99e6d311ae98536d616b7cbbfe8ada31b320d55aa37810a255e1ed71
```

Changing that fingerprint creates an APK that cannot update existing public
installs and therefore requires an explicit application-ID migration.

Pull-request CI uses a one-run ephemeral certificate whose subject explicitly
says `Telemachus CI Ephemeral`. That artifact verifies the release build path
but is not published.

The Android build resolves `releaseRuntimeClasspath`, writes
`ANDROID_RUNTIME_DEPENDENCY_LICENSES.md`, and fails if a runtime dependency
belongs to an unreviewed license group. Review that report whenever dependency
versions change; release CI packages it inside the APK and attaches it to the
GitHub release.

## macOS signing and notarization

### Local builds: keep the same identity across updates

`./scripts/build_mac.sh` works without a certificate. By default (or with
`TELEMACHUS_SIGNING_IDENTITY=-`) it signs ad hoc and produces an
`unsigned-source-build` DMG. A changed ad-hoc build can have a new code hash.
The bundle ID alone cannot preserve macOS privacy (TCC) grants for Screen
Recording or Accessibility.

For a Mac you build on regularly:

1. Use an existing code signing certificate and private key, such as Apple
   Development or Developer ID Application. Alternatively, **for your own Mac
   only**, open **Keychain Access → Certificate Assistant → Create a Certificate**.
   Give it a unique name (e.g. `Telemachus Local`), choose **Self Signed Root**
   and **Code Signing**, and save it in your login keychain. If needed, open
   that certificate's **Trust** settings and set **Code Signing** only to
   **Always Trust**. Never trust someone else's self-signed certificate.
2. Run `security find-identity -v -p codesigning`. Pick one valid identity.
   Keep its certificate and private key; creating another certificate with the
   same name is not the same identity.
3. From the repository root, use its full unique name or, preferably, the
   40-character fingerprint from that list. Repeat the export in new shells.

   ```bash
   export TELEMACHUS_SIGNING_IDENTITY='Telemachus Local'
   ./scripts/build_mac.sh
   codesign --verify --deep --strict --verbose=2 Telemachus.app
   codesign -d --verbose=4 -r- Telemachus.app
   ```

   Check `Identifier=dev.telemachus.display`, the signing authority and the
   `designated =>` requirement. Compare the requirement after rebuilding; it
   should stay the same even when `CDHash` changes. An empty or unusable
   identity fails the build rather than silently switching to ad hoc.
4. Quit Telemachus and replace `/Applications/Telemachus.app` with the new
   bundle before launching and granting permissions. Use that same location
   and identity on subsequent updates. Test actual screen capture after the
   next update: a valid signature doesn't guarantee macOS won't prompt again.

Switching from ad hoc or changing identities may require a fresh grant. If an
old entry looks enabled but capture fails, open **System Settings → Privacy &
Security → Screen Recording** (or **Screen & System Audio Recording**), remove
Telemachus with **−**, add the installed app with **+**, then relaunch it.
Repeat under **Accessibility** only if using tablet touch to control the Mac.

The `mac-universal-local-signed` DMG and app are signed without an Apple
timestamp, not notarized, and **not for distribution**. The same identity
setting applies to the Mac build in `scripts/dev-test.sh` and to
`./scripts/package_mac.sh` with an existing universal binary. Unset
`TELEMACHUS_SIGNING_IDENTITY` to return to the ad-hoc default.

### Release CI

For a trusted macOS release, configure all of:

- `TELEMACHUS_MACOS_CERTIFICATE_BASE64`: base64-encoded Developer ID
  Application certificate in PKCS#12 form;
- `TELEMACHUS_MACOS_CERTIFICATE_PASSWORD`;
- `TELEMACHUS_MACOS_SIGNING_IDENTITY`;
- `TELEMACHUS_APPLE_ID`;
- `TELEMACHUS_APPLE_TEAM_ID`; and
- `TELEMACHUS_APP_SPECIFIC_PASSWORD`.

With all six values configured, CI applies the hardened runtime, signs the app
and DMG, submits the DMG to Apple's notary service, staples the ticket, and
validates the result.

When none of the six values are configured, CI may publish an explicitly named
`unsigned-source-build`. That build is ad-hoc signed, is not notarized, and
causes the GitHub release to be marked as a prerelease. Partial signing
configuration fails: CI will never silently downgrade a release that appears
to have been configured for Developer ID distribution.

Contributors can create the same source artifact locally with
`TELEMACHUS_SIGNING_IDENTITY=- ./scripts/package_mac.sh`.

## Publish

Move the completed changes from `Unreleased` into a matching version section.
The release gate permits a standing `Planned` subsection but refuses tags while
completed Added, Changed, Fixed, or Security entries remain unreleased. Commit
and push the clean release commit. After CI passes:

```bash
TELEMACHUS_RELEASE_CONFIRM=0.12.0 ./scripts/release.sh 0.12.0
```

Prerelease tags use the complete tag for the changelog, confirmation, release
name, and artifact filenames:

```bash
TELEMACHUS_RELEASE_CONFIRM=v0.0.1-experimental-variable-edition \
  ./scripts/release.sh v0.0.1-experimental-variable-edition
```

The release workflow publishes the APK, DMG, legal notices and dependency
license text, individual checksums, and a consolidated `SHA256SUMS`. The DMG
filename and release body disclose its trust level. Verify the installed
artifacts on real Intel and Apple Silicon Macs and at least one supported
Android tablet.
