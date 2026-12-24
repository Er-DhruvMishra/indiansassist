#!/bin/sh
# Make the project's interim macOS code-signing identity: "IndiansAssist (self-signed)" (packaging/macos/README.md).
#
#   agent/scripts/macos-signing-identity.sh
#
# Writes to ~/.indiansassist/signing/ (IA_MAC_SIGNING_DIR overrides it, for tests), readable by this user only:
#   indiansassist-macos-selfsigned.keychain-db   the key and certificate, in a keychain of their own
#   indiansassist-macos-selfsigned.p12           the same pair, for the offline backup and the detached signature
#   macos-keychain-password.txt                  the password of both
#   indiansassist-macos-selfsigned.cer           the public certificate (DER): the only file to publish
#
# The login and System keychains, the keychain search list and every trust setting are left alone. It refuses to run
# again over an existing identity: a new certificate ends every macOS permission granted to the old one.
set -eu
umask 077
[ "$(uname -s)" = Darwin ] || { echo "macos-signing-identity.sh runs on macOS only" >&2; exit 1; }

dir="${IA_MAC_SIGNING_DIR:-$HOME/.indiansassist/signing}"
base="$dir/indiansassist-macos-selfsigned"
pwfile="$dir/macos-keychain-password.txt"
for f in "$base.keychain-db" "$base.p12" "$base.cer" "$pwfile"; do
    [ ! -e "$f" ] || { echo "$f exists; not replacing a signing identity" >&2; exit 1; }
done
mkdir -p "$dir"
chmod 0700 "$dir"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/Library/Preferences"
ssl=/usr/bin/openssl
name="IndiansAssist (self-signed)"
cat >"$tmp/req.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $name
O = IndiansAssist Project
[v3]
basicConstraints = critical,CA:FALSE
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
subjectKeyIdentifier = hash
CNF

$ssl rand -hex 32 >"$pwfile"
# 1096 days: three years.
$ssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 1096 -config "$tmp/req.cnf" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
$ssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$name" -out "$base.p12" -passout "file:$pwfile"
$ssl x509 -in "$tmp/cert.pem" -outform DER -out "$base.cer"

# `security` reads its password from its arguments only, so for a moment this user's own processes could see it.
pw=$(cat "$pwfile")
export HOME="$tmp/home"
security create-keychain -p "$pw" "$base.keychain-db"
security set-keychain-settings "$base.keychain-db"
security unlock-keychain -p "$pw" "$base.keychain-db"
security import "$base.p12" -k "$base.keychain-db" -P "$pw" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$pw" "$base.keychain-db" >/dev/null 2>&1
security lock-keychain "$base.keychain-db"

echo "The identity is in $dir. Back that folder up offline; publish only the .cer."
$ssl x509 -inform DER -in "$base.cer" -noout -subject -dates
echo "certificate SHA-256 $(shasum -a 256 "$base.cer" | awk '{print $1}')"
echo "certificate SHA-1   $(shasum -a 1 "$base.cer" | awk '{print $1}')"
