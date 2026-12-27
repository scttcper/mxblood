#!/bin/sh
# Run only in the protected job on an ephemeral GitHub-hosted Mac.
set -eu
cd "$(dirname "$0")/.."
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ] ||
    [ "${GITHUB_EVENT_NAME:-}" != workflow_dispatch ] || [ "${GITHUB_REF_TYPE:-}" != tag ]; then
    echo 'Use ./package.sh --release for local signing.' >&2
    exit 1
fi
: "${DEVELOPER_ID_P12_BASE64:?Missing Developer ID Application certificate}"
: "${DEVELOPER_ID_PASSWORD:?Missing certificate password}"
: "${ASC_KEY_BASE64:?Missing App Store Connect team key}"
: "${ASC_KEY_ID:?Missing App Store Connect key ID}"
: "${ASC_ISSUER_ID:?Missing App Store Connect issuer ID}"

umask 077
secrets=$(mktemp -d "${RUNNER_TEMP:?}/mxblood.XXXXXX")
keychain="$secrets/signing.keychain-db"
cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    find "$secrets" -depth -delete
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export ASC_KEY_FILE="$secrets/AuthKey.p8"
printf '%s' "$ASC_KEY_BASE64" | base64 -D > "$ASC_KEY_FILE"
printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 -D > "$secrets/cert.p12"
unset DEVELOPER_ID_P12_BASE64 ASC_KEY_BASE64
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
# This job runs on a fresh hosted runner. Scope identity lookup to this keychain.
security list-keychains -d user -s "$keychain"
security import "$secrets/cert.p12" -k "$keychain" -P "$DEVELOPER_ID_PASSWORD" -T /usr/bin/codesign
unset DEVELOPER_ID_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null
unset password
umask 022
identity=$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application:/ {print $2}')
if [ "${#identity}" -ne 40 ] || ! printf '%s' "$identity" | grep -Eq '^[0-9A-Fa-f]{40}$'; then
    echo "Expected one valid Developer ID Application identity." >&2
    exit 1
fi

MXBLOOD_SIGN_IDENTITY="$identity" MXBLOOD_KEYCHAIN="$keychain" ./package.sh --release
