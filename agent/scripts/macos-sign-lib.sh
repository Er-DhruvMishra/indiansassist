# shellcheck shell=sh
# Code signing for macos-bundle.sh and macos-pkg.sh (sourced, not run; packaging/macos/README.md).
#
# ia_sign_init picks the identity, in this order, and sets ia_sign_kind:
#   IA_MAC_APP_IDENTITY=-        adhoc        no identity, even when one exists
#   IA_MAC_APP_IDENTITY=<name>   identity     a Developer ID Application identity in this user's own keychains
#   the project's keychain       self-signed  ~/.indiansassist/signing/ (macos-signing-identity.sh; IA_MAC_SIGNING_DIR)
#   otherwise                    adhoc
# Only `adhoc` signs without the hardened runtime and a timestamp.
#
# The self-signed certificate is trusted nowhere. codesign finds an identity only through the keychain search list,
# so it runs with a HOME of its own, whose list names that one keychain; this user's list is never edited.

ia_sign_init() {
    ia_sign_dir="${IA_MAC_SIGNING_DIR:-$HOME/.indiansassist/signing}"
    ia_sign_base="$ia_sign_dir/indiansassist-macos-selfsigned"
    ia_sign_id=-
    ia_sign_kind=adhoc
    if [ -n "${IA_MAC_APP_IDENTITY:-}" ]; then
        if [ "$IA_MAC_APP_IDENTITY" != - ]; then
            ia_sign_id="$IA_MAC_APP_IDENTITY"
            ia_sign_kind=identity
        fi
    elif [ -f "$ia_sign_base.keychain-db" ]; then
        ia_sign_kind=self-signed
        ia_sign_id=$(shasum -a 1 "$ia_sign_base.cer" | awk '{print toupper($1)}')
        ia_sign_home=$(mktemp -d)
        trap 'rm -rf "$ia_sign_home"; security lock-keychain "$ia_sign_base.keychain-db" 2>/dev/null || true' EXIT
        mkdir -p "$ia_sign_home/Library/Preferences"
        HOME="$ia_sign_home" security list-keychains -d user -s "$ia_sign_base.keychain-db"
        security unlock-keychain -p "$(cat "$ia_sign_dir/macos-keychain-password.txt")" "$ia_sign_base.keychain-db"
    fi
}

# ia_codesign <identifier> <path>
ia_codesign() {
    case "$ia_sign_kind" in
        adhoc) codesign --force --sign - --timestamp=none --identifier "$1" "$2" ;;
        identity) codesign --force --sign "$ia_sign_id" --options runtime --timestamp --identifier "$1" "$2" ;;
        self-signed)
            HOME="$ia_sign_home" codesign --force --sign "$ia_sign_id" --options runtime --timestamp \
                --identifier "$1" "$2"
            ;;
    esac
    codesign --verify --strict --deep "$2"
}

# ia_sign_detached <file>: with the self-signed identity, write <file>.sig (RSA over SHA-256) and check it against the
# public certificate. Nothing otherwise.
ia_sign_detached() {
    [ "$ia_sign_kind" = self-signed ] || return 0
    /usr/bin/openssl pkcs12 -in "$ia_sign_base.p12" -nodes -nocerts \
        -passin "file:$ia_sign_dir/macos-keychain-password.txt" 2>/dev/null |
        /usr/bin/openssl dgst -sha256 -sign /dev/stdin -out "$1.sig" "$1"
    /usr/bin/openssl x509 -inform DER -in "$ia_sign_base.cer" -pubkey -noout >"$ia_sign_home/pub.pem"
    /usr/bin/openssl dgst -sha256 -verify "$ia_sign_home/pub.pem" -signature "$1.sig" "$1" >&2
}

ia_sign_note() {
    case "$ia_sign_kind" in
        adhoc) echo "signed ad hoc: not signed for distribution" ;;
        self-signed) echo "signed with the project's self-signed certificate: macOS still warns" ;;
        identity) echo "signed as $ia_sign_id; notarize it before release (docs/release.md section 1.9)" ;;
    esac
}
