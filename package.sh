#!/bin/sh
# Package the exact ZIP that passed test.sh. Signing never mutates that ZIP.
set -eu
cd "$(dirname "$0")"
die() { echo "$1" >&2; exit 1; }
case "$#:${1:-}" in
    0:) mode=preview ;;
    1:--release) mode=release ;;
    *) echo "Usage: ./package.sh [--release]" >&2; exit 64 ;;
esac
archive="$PWD/build/MXBlood.zip"
if [ ! -f "$archive" ] || [ ! -f "$archive.sha256" ] || [ ! -f build/MXBlood.inputs ]; then
    die "Run ./test.sh to build and test MXBlood first."
fi
(cd build && shasum -a 256 MXBlood.zip MXBlood.inputs) | cmp -s - "$archive.sha256" ||
    die "The archive changed after testing. Run ./test.sh again."
./scripts/build-inputs.sh | cmp -s - build/MXBlood.inputs ||
    die "Build inputs changed after testing. Run ./test.sh again."
if [ "$mode" = release ]; then
    : "${MXBLOOD_SIGN_IDENTITY:?Set a Developer ID Application identity}"
    if [ -z "${MXBLOOD_NOTARY_PROFILE:-}" ]; then
        : "${ASC_KEY_FILE:?Provide an App Store Connect key or set MXBLOOD_NOTARY_PROFILE}"
        : "${ASC_KEY_ID:?Missing App Store Connect key ID}"
        : "${ASC_ISSUER_ID:?Missing App Store Connect team issuer ID}"
    fi
fi

work=$(mktemp -d "$PWD/build/.package.XXXXXX")
mount="$work/mount"
mounted=false
detach() {
    # Spotlight and code validation can briefly retain the read-only mount.
    attempts=0
    until hdiutil detach -quiet "$mount"; do
        attempts=$((attempts + 1))
        [ "$attempts" -lt 5 ] || die "Eject $mount before removing $work"
        sleep 1
    done
    mounted=false
}
cleanup() {
    if [ "$mounted" = true ]; then detach; fi
    find "$work" -depth -delete
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

root="$work/root"
app="$root/MXBlood.app"
helper="Contents/Library/LoginItems/MXBlood Shortcuts.app"
ditto -x -k "$archive" "$root"
codesign --verify --deep --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
printf '%s\n' "$version" | grep -Eq '^[0-9]+(\.[0-9]+){1,2}$' || die "Invalid application version"
[ "$version" = "$(plutil -extract CFBundleShortVersionString raw "$app/$helper/Contents/Info.plist")" ] ||
    die "The editor and helper have different versions."
[ "$version" = "$(plutil -extract CFBundleShortVersionString raw mac/Info.plist)" ] ||
    die "The archive is stale. Run ./test.sh again."

sign() {
    if [ -n "${MXBLOOD_KEYCHAIN:-}" ]; then set -- --keychain "$MXBLOOD_KEYCHAIN" "$@"; fi
    codesign --force --timestamp --sign "$MXBLOOD_SIGN_IDENTITY" "$@"
}
notarize() {
    if [ -n "${MXBLOOD_NOTARY_PROFILE:-}" ]; then
        set -- --keychain-profile "$MXBLOOD_NOTARY_PROFILE"
    else
        set -- --key "$ASC_KEY_FILE" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID"
    fi
    result="$work/result.plist"
    rc=0
    xcrun notarytool submit "$image" "$@" --wait --timeout 20m --output-format plist >"$result" || rc=$?
    if [ -s "$result" ]; then plutil -p "$result" || cat "$result"; fi
    if [ "$rc" != 0 ] || [ "$(plutil -extract status raw "$result")" != Accepted ]; then
        id=$(plutil -extract id raw "$result" 2>/dev/null || true)
        if [ -n "$id" ]; then xcrun notarytool log "$id" "$@" || true; fi
        die "Notarization did not complete successfully."
    fi
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    spctl --assess --type open --context context:primary-signature --verbose "$image"
}

name="MXBlood-$version-arm64"
if [ "$mode" = release ]; then
    if [ -n "${GITHUB_REF_NAME:-}" ] && [ "$GITHUB_REF_NAME" != "v$version" ]; then
        die "Release tag must be v$version."
    fi
    for bundle in "$app/$helper" "$app"; do
        sign --options runtime "$bundle"
        codesign --display --verbose=4 "$bundle" 2>&1 | grep -q '^Authority=Developer ID Application:' ||
            die "Expected a Developer ID Application signature."
    done
    codesign --verify --deep --strict "$app"
else
    name="$name-preview"
fi

# Keep Finder's install target next to the app. Nothing runs on mount.
ln -s /Applications "$root/Applications"
image="$work/$name.dmg"
hdiutil create -quiet -volname MXBlood -fs HFS+ -srcfolder "$root" -format UDZO "$image"
if [ "$mode" = release ]; then
    sign --identifier local.mxblood.editor.dmg "$image"
    notarize
    codesign --verify --strict "$image"
fi
hdiutil verify -quiet "$image"
mkdir "$mount"
hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$mount" "$image"
mounted=true
[ "$(readlink "$mount/Applications")" = /Applications ] || die "Missing Applications link."
codesign --verify --deep --strict "$mount/MXBlood.app"
diff -qr "$app" "$mount/MXBlood.app"
detach

out="$PWD/build/$mode"
mkdir -p "$out"
(cd "$work" && shasum -a 256 "$name.dmg" > "$name.dmg.sha256")
mv -f "$image" "$image.sha256" "$out/"
printf 'Verified %s/%s.dmg\n' "$out" "$name"
