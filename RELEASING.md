# Releasing

Pull requests build an unsigned Release app through `make ci`. No signing credentials are available to pull request jobs. Maintainers can also run `make dmg` to create an ad hoc signed DMG for local testing. Neither path publishes an update.

Pushing a `v<version>` tag starts `.github/workflows/release.yml`. The workflow builds the tagged commit from scratch, verifies the bundled resources, creates `OpenDictation.dmg`, signs it for Sparkle, and stages a draft GitHub release. It then publishes the draft. For a stable version, it also checks that the DMG can be downloaded, checks out the latest `main` in a separate worktree, and adds the release to the existing `appcast.xml`. Installed apps are offered the update once that commit reaches `main`, so the download is always public first.

## Required Sparkle secret

The repository already contains the Sparkle public key in `OpenDictation/App/Info.plist`. Store its matching private key as the `SPARKLE_PRIVATE_KEY` GitHub Actions secret. The secret must not begin with a space or an empty line, or signing fails. The tag workflow stops before building if this secret is absent. A published update without a Sparkle signature would be unusable and must not enter the appcast.

Generate a new key pair only when deliberately rotating the update key:

```bash
make build
"$(find build/SourcePackages/artifacts -type f -name generate_keys -print -quit)"
```

Changing the public key requires a migration plan for installed copies of the app. Do not replace it as part of a routine release.

## Optional Developer ID signing and notarization

Configure all of these GitHub Actions secrets to ship a Developer ID signed and notarized DMG:

- `DEVELOPER_ID_CERTIFICATE_P12`: base64-encoded Developer ID Application certificate and private key
- `DEVELOPER_ID_CERTIFICATE_PASSWORD`: password for the exported P12 file
- `DEVELOPER_ID_APPLICATION`: full signing identity, such as `Developer ID Application: Example, Inc. (TEAMID)`
- `APPLE_ID`: Apple account used by `notarytool`
- `APPLE_APP_SPECIFIC_PASSWORD`: app-specific password for that account
- `APPLE_TEAM_ID`: Apple Developer team ID

Encode the P12 file without line breaks:

```bash
base64 < DeveloperIDApplication.p12 | tr -d '\n'
```

The workflow treats this set as all or nothing and fails if only some values are configured. When none are configured, it signs with the self-signed certificate below, skips notarization, and labels the GitHub release accordingly.

## Self-signed identity

Without an Apple Developer account, a self-signed certificate still gives the app a
stable identity. macOS ties permissions such as Accessibility and the microphone to
that identity, so with it an update keeps the permissions the user already granted
instead of asking for them again. It is not notarized, so Gatekeeper still warns the
first time the app is opened.

On a Mac, generate the certificate into a new directory outside the repository, then store
it as two repository secrets:

```bash
scripts/make-signing-certificate.sh ~/OpenDictation-signing
base64 < ~/OpenDictation-signing/certificate.p12 | gh secret set SELF_SIGNED_CERTIFICATE_P12
gh secret set SELF_SIGNED_CERTIFICATE_PASSWORD < ~/OpenDictation-signing/password
```

Put its SHA-1 fingerprint into `SELF_SIGNED_CERTIFICATE_SHA1` in the release workflow:

```bash
/usr/bin/openssl pkcs12 -in ~/OpenDictation-signing/certificate.p12 \
  -passin file:$HOME/OpenDictation-signing/password -nokeys |
  /usr/bin/openssl x509 -noout -fingerprint -sha1 | sed 's/.*=//; s/://g'
```

The workflow uses this identity when no Developer ID is configured. It fails before anything
is published if a secret is missing or the certificate is not the one with that fingerprint,
because an update with another identity takes the permissions away from every user.

Keep the directory somewhere only the maintainer controls. GitHub never shows a secret
again, so it is the only copy that can be moved elsewhere. Whoever holds it can sign an app
that inherits the app's permissions on every user's Mac. If it is lost the identity cannot be
recreated, and every user grants permissions once more at the next update.

## Publish a version

Run the full local check, tag the commit on `main`, and push the tag:

```bash
make ci
git tag v1.2.0
git push origin v1.2.0
```

After the workflow finishes, verify the GitHub release asset, its signing note, and, for a stable version, the new `appcast.xml` entry.

The tagged commit must be in the current `main` history. If `main` advances while the release runs, the workflow reapplies the appcast update to the latest feed and tries the normal fast-forward push up to three times. It never force-pushes.

### Prereleases

Use a SemVer prerelease suffix such as `v1.2.0-beta.1` when appropriate. The workflow publishes it as a GitHub prerelease and leaves `appcast.xml` unchanged, because every installed app reads that feed. Testers must download a prerelease from GitHub themselves until the app has a separate beta channel.

### If a release fails

- **Before the release is published:** nothing is public. At most, a draft release is left behind. Fix the cause and rerun the failed job, which reuses that draft.
- **After the release is published, but before `appcast.xml` is updated:** the DMG is public on GitHub, but installed apps are not offered it. Fix the cause, such as a branch rule that blocks the push, and rerun the failed job. It rebuilds the same tag with the same build number, replaces the DMG on the release, and adds the new signature to the feed. Do not add the entry by hand while a rerun is possible, because the signature must match the DMG that is on the release.
- **After `appcast.xml` is updated:** the update is live. The workflow refuses to run again for a version that is in the feed, because replacing its DMG would break the update for installed apps. Release a new version instead.

A rerun always builds the commit that was tagged. If the fix needs a new commit, or GitHub no longer offers the rerun, release a new version.
