# packaging/macos

The macOS agent (Phase F contract section 17). Everything here is built on a Mac; nothing is installed on it.

```
packaging/macos/
  Info.plist.in                      the portable app's Info.plist (bundle id, the indiansassist:// URL type)
  launchd/com.indiansassist.agent.plist     unattended: the root LaunchDaemon (section 17.3)
  launchd/com.indiansassist.desktop.plist   unattended: the per-login LaunchAgent worker (Aqua only)
  indiansassist-macos-selfsigned.cer the public half of the self-signed signing identity
  IndiansAssist-PPPC.mobileconfig    MDM privacy-profile TEMPLATE (fill @TEAM_ID@ and two UUIDs)
agent/scripts/
  macos-bundle.sh [--dev] [--out d]  builds the agent, assembles and signs IndiansAssist.app
  macos-pkg.sh [--out d]             the unattended PKG, its manifest.json and (self-signed) its .sig
  macos-signing-identity.sh          makes the self-signed identity, once
  macos-zip.sh app out.zip [sidecar] the stored, deterministic zip (with a sidecar: a download stand-in)
```

## Building

```
agent/scripts/macos-bundle.sh                       # release bundle -> agent/target/macos/IndiansAssist.app
agent/scripts/macos-zip.sh agent/target/macos/IndiansAssist.app IndiansAssist-macos-arm64-0.3.0.app.zip
```

Requirements: Xcode (the scripts use `/Applications/Xcode.app` when `xcode-select` points at the Command Line
Tools; no `sudo xcode-select` is needed) and Rust for `aarch64-apple-darwin` (a user-level `rustup`; the scripts find
`~/.cargo/bin` when it is not on `PATH`). Intel Macs are a release item, not a gate (section 17.1).

## Signing

`macos-bundle.sh` (release bundles) and `macos-pkg.sh` sign with the first identity `macos-sign-lib.sh` finds:

| Identity | When | The programs | The PKG |
|---|---|---|---|
| Developer ID | `IA_MAC_APP_IDENTITY="Developer ID Application: ..."`, and `IA_MAC_INSTALLER_IDENTITY="Developer ID Installer: ..."` for the PKG | hardened runtime, timestamp | `productsign`, `signed: true` |
| the project's self-signed certificate | `~/.indiansassist/signing/` holds it | hardened runtime, timestamp | a detached `<pkg>.sig`, `signed: false` |
| ad hoc | neither, or `IA_MAC_APP_IDENTITY=-` | `codesign -s -` | not signed |

Gatekeeper warns about the last two: macOS trusts only a notarized Developer ID build. Notarizing is a manual step
(`xcrun notarytool submit`, then `xcrun stapler staple`; `docs/release.md` section 1.9). A `--dev` bundle is always ad hoc.

**The self-signed identity.** `agent/scripts/macos-signing-identity.sh` makes it once: `IndiansAssist (self-signed)`,
RSA 3072, three years, in a keychain of its own. It changes no other keychain, no trust setting and not the keychain
search list. Back up the folder offline and publish only `indiansassist-macos-selfsigned.cer`. macOS ties the Screen
Recording and Accessibility grants to the certificate, so they survive updates signed with it and end with a new one.

The current certificate is `indiansassist-macos-selfsigned.cer` in this folder, valid 24 Dec 2026 to 24 Dec 2029:

- SHA-256 `b0117d50398b0165222401ad7e05acb20bbc665e6157d67b115896ffaf9a0e89`
- SHA-1 `6a25625d108daec52413667aafcaa0441f6265c3` (the one `codesign` shows)

**Why the PKG has a detached signature.** `installer -pkg` refuses a package whose embedded certificate is not trusted
(it wants `-allowUntrusted`), and `productsign` will not use one. An unsigned package installs, so the self-signed key
signs the programs inside it and writes `<pkg>.sig` beside it.

**Checking a download.** Nothing needs to be installed or trusted. Compare the fingerprint with the published one first:

```sh
shasum -a 256 indiansassist-macos-selfsigned.cer
openssl x509 -inform DER -in indiansassist-macos-selfsigned.cer -pubkey -noout > ia-pub.pem

# the PKG
openssl dgst -sha256 -verify ia-pub.pem -signature IndiansAssist-Agent-<v>-macos-arm64.pkg.sig \
    IndiansAssist-Agent-<v>-macos-arm64.pkg          # Verified OK

# the app (and any program the PKG installed)
codesign --verify --strict --deep IndiansAssist.app  # no output: unchanged since it was signed
codesign -d -r- IndiansAssist.app                    # certificate root = H"<the certificate's SHA-1>"
```

`pkgutil --check-signature` reports `no signature` for such a PKG, which is expected. Do not add the certificate to a
keychain as trusted: a trusted certificate vouches for everything signed with its key.

## Things a developer on a Mac will meet

- **Screen Recording and Accessibility (TCC).** When either is missing, the app shows a permissions window
  **before it connects** (the support code is not used yet). It asks macOS once (which lists IndiansAssist in the
  pane), opens the exact System Settings pane, and shows a "How to allow" guide beside the Settings window (over
  its sidebar on a 960 x 600 point screen) with a picture of the switch. macOS applies a new Screen Recording grant
  only to a new process, so the arguments are kept in `$TMPDIR/indiansassist-restart-<uid>` (0600, hex lines, at
  most 10 minutes, removed when read): System Settings' "Quit & Reopen", or the window's "Restart IndiansAssist",
  comes back with the same code. Automated runs never touch TCC (A1, A2): they use `--synthetic-capture
  --no-self-delete`, which skips the window.
- **Grants and rebuilds.** Grants attach to the designated requirement. A `--dev` bundle's requirement names only
  the identifier (`identifier "com.indiansassist.agent"`), so grants survive a rebuild; so they do for a
  release bundle signed with a certificate, but an ad hoc one is known by its code hash. A grant made for an older build stays on in System Settings but does nothing
  for a new one: remove the row with "-" and let the app list itself again. Keep one copy of the app with this
  bundle identifier: System Settings records the one Launch Services knows.
- **The application firewall.** With the macOS firewall on, a freshly built unsigned binary that receives
  network traffic triggers "Do you want the application to accept incoming network connections?", and again after
  each rebuild. Dev and test runs set `IA_ICE_LOOPBACK=1` (dev builds only), which keeps WebRTC on 127.0.0.1, where
  the firewall does not filter, so no prompt is needed.
- **The deep link** arrives as a `GetURL` Apple Event, not as an argument; it works only for a bundle that Launch
  Services knows (opened once from Finder or with `open`).
- **Keep** copies the bundle to `~/Applications/IndiansAssist.app` (no administrator needed).
