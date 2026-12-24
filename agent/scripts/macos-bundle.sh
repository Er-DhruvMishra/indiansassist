#!/bin/sh
# Phase F section 17.2: build the portable macOS agent and assemble IndiansAssist.app.
#
#   agent/scripts/macos-bundle.sh [--dev] [--out <dir>]
#
# --dev   adds the `dev` feature (the local-testing switches: --api-origin, --synthetic-capture, ...);
#         a release bundle never has it.
# --out   where IndiansAssist.app is written (default agent/target/macos).
#
# A release bundle is signed with the identity macos-sign-lib.sh finds: a Developer ID in
# IA_MAC_APP_IDENTITY, else the project's self-signed certificate, else ad hoc (section 17.1). TCC
# grants attach to the signing identity. An ad hoc one changes with every build, so a person
# re-grants Screen Recording and Accessibility after each; a certificate keeps the grants.
# Nothing is installed: the bundle is only written under --out.
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
repo=$(cd "$here/.." && pwd)
. "$here/scripts/macos-sign-lib.sh"
features="media,macos,gui"
out="$here/target/macos"
dev=0
while [ $# -gt 0 ]; do
    case "$1" in
        --dev) features="$features,dev"; dev=1 ;;
        --out) out="$2"; shift ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

[ "$(uname -s)" = Darwin ] || { echo "macos-bundle.sh runs on macOS only" >&2; exit 1; }
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# A user-level rustup install that is not on PATH (the shell profile was not edited).
command -v cargo >/dev/null 2>&1 || PATH="$HOME/.cargo/bin:$PATH"

version=$(sed -n 's/^version = "\(.*\)"/\1/p' "$here/Cargo.toml" | head -n 1)
[ -n "$version" ] || { echo "no workspace version in agent/Cargo.toml" >&2; exit 1; }

cargo build --manifest-path "$here/Cargo.toml" --locked --release -p ia-agent --bin IndiansAssist \
    --no-default-features --features "$features"

app="$out/IndiansAssist.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$here/target/release/IndiansAssist" "$app/Contents/MacOS/IndiansAssist"
chmod 0755 "$app/Contents/MacOS/IndiansAssist"
sed "s/@VERSION@/$version/g" "$repo/packaging/macos/Info.plist.in" > "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"

plutil -lint "$app/Contents/Info.plist" >/dev/null
# A dev bundle's designated requirement names only the identifier, so the Screen Recording and
# Accessibility grants a developer gave survive a rebuild (an ad hoc default names the code
# hash, which every build changes, and System Settings then shows a switch that is on but does
# nothing). Never for a release bundle: anything signed with that identifier would match.
if [ "$dev" = 1 ]; then
    codesign --force --sign - --timestamp=none --identifier com.indiansassist.agent \
        --requirements '=designated => identifier "com.indiansassist.agent"' "$app"
    codesign --verify --strict "$app"
    note="signed ad hoc: not signed for distribution"
else
    ia_sign_init
    ia_codesign com.indiansassist.agent "$app"
    note=$(ia_sign_note)
fi

echo "$app ($version, features $features, $note)"
