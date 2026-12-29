#!/bin/sh
# Install one canonical copy. Only a helper replacement can interrupt shortcuts.
set -eu
cd "$(dirname "$0")"
update_from=
case "$#:${1:-}" in
    0:|1:--replace-mapper) ;;
    2:--update-from)
        case "$2" in
            /*) update_from=$2 ;;
            *) echo "Use an absolute path to the signed MXBlood.app." >&2; exit 64 ;;
        esac
        set -- --replace-mapper ;;
    1:--help)
        echo 'Usage: ./install.sh [--replace-mapper]'
        echo '       ./install.sh --update-from /Volumes/MXBlood/MXBlood.app'
        echo 'Update a Developer ID installation from a signed app, including its helper.'
        echo 'Build and install MXBlood in Applications. Keep an approved helper by default.'
        echo 'Quit the editor before updating. --replace-mapper preserves Start at login and pauses shortcuts during the swap.'
        exit 0 ;;
    *) echo "Run ./install.sh --help for available options." >&2; exit 64 ;;
esac
case "${DESTDIR:-}" in
    ""|/*) ;;
    *) echo "DESTDIR must be an absolute path" >&2; exit 64 ;;
esac

archive="$PWD/build/MXBlood.zip"
apps="${DESTDIR:-}/Applications"
dest="$apps/MXBlood.app"
helper="Contents/Library/LoginItems/MXBlood Shortcuts.app"

die() { echo "$1" >&2; exit 1; }
identifier() { plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null; }
validate() {
    if [ -L "$1" ] || [ -L "$1/Contents" ] || [ -L "$1/Contents/Library" ] ||
        [ -L "$1/Contents/Library/LoginItems" ] || [ -L "$1/$helper" ]; then
        die "Refusing to follow a bundle symlink at $1"
    fi
    test "$(identifier "$1")" = local.mxblood.editor || die "Unexpected app at $1"
    test "$(identifier "$1/$helper")" = local.mxblood.shortcuts || die "Unexpected helper at $1"
    codesign --verify --deep --strict "$1"
}

# Never silently revive MXMap or leave a second personal installation.
for other in "$HOME/Applications/MXBlood.app" "$HOME/Applications/MXMap.app" "$apps/MXMap.app"; do
    if [ "$other" = "$dest" ] || [ ! -d "$other" ]; then continue; fi
    case "$(identifier "$other" || true)" in
        local.mxblood.editor|local.mxmap.editor)
            die "Found another installation at $other. Move or remove it before installing $dest." ;;
    esac
done
test ! -L "$dest" || die "Refusing to replace a symlink at $dest"
mkdir -p "$apps"
[ -w "$apps" ] || die "The current account needs write access to $apps."
check_installed() {
    validate "$dest"
    if [ -n "$update_from" ]; then
        # Require both incoming executables to satisfy the installed
        # Developer ID identities before stopping the current helper.
        for part in . "$helper"; do
            codesign --display --verbose=3 "$dest/$part" 2>&1 | grep -q '^Authority=Developer ID Application:' ||
                die "This update requires a Developer ID installation."
            requirement=$(codesign -dr - "$dest/$part" 2>&1 | sed -n 's/^designated => //p')
            if [ -z "$requirement" ] || ! codesign --verify --strict -R="$requirement" "$src/$part"; then
                die "The update does not match the installed signing identity."
            fi
        done
        return 0
    fi
    for bundle in "$dest" "$dest/$helper"; do
        if ! codesign --display --verbose=3 "$bundle" 2>&1 | grep -qx 'Signature=adhoc'; then
            die "This copy is signed for distribution. Update it using the release DMG."
        fi
    done
}

if [ -z "$update_from" ]; then
    if [ -e "$dest" ]; then check_installed; fi
    if [ ! -f "$archive" ] || ! ./scripts/build-inputs.sh | cmp -s - build/MXBlood.inputs; then
        ./scripts/setup.sh
        ./build.sh
    fi
fi
stage=$(mktemp -d "$apps/.mxblood.XXXXXX")
src="$stage/MXBlood.app"
saved="$stage/saved"
parts="MacOS Info.plist Resources _CodeSignature"
updating=false
replace_helper=false
manage_login=false
activating=false
next=
cleanup() {
    trap '' HUP INT TERM
    if [ "$activating" = true ]; then
        suspend_login || die "Could not stop the replacement helper. Previous files are in $saved"
    fi
    if [ "$updating" = true ]; then
        # Roll back only the parts moved by this invocation. Keep the backup
        # directory if recovery itself fails.
        for part in $parts; do
            if [ ! -e "$saved/$part" ]; then continue; fi
            if [ -e "$dest/Contents/$part" ]; then
                mv "$dest/Contents/$part" "$stage/rejected-$part" ||
                    die "Recovery interrupted. Previous files are in $saved"
            fi
            mv "$saved/$part" "$dest/Contents/$part" ||
                die "Recovery interrupted. Previous files are in $saved"
        done
    fi
    if [ "$manage_login" = true ]; then
        restore_login || echo "Could not restore the previous login item. Review Start at login in MXBlood." >&2
    fi
    find "$stage" -depth -delete
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ -n "$update_from" ]; then
    validate "$update_from"
    ditto "$update_from" "$src"
else
    ditto -x -k "$archive" "$stage"
fi
validate "$src"
# A first build can take time. Recheck the destination before making changes.
test ! -L "$dest" || die "Refusing to replace a symlink at $dest"
if [ ! -e "$dest" ]; then
    test -z "$update_from" || die "No installed MXBlood to update."
    mv "$src" "$dest"
    next="Open MXBlood in Applications to finish setup."
else
    check_installed
    if [ "${1:-}" = --replace-mapper ]; then
        if ! diff -qr "$src/$helper" "$dest/$helper" >/dev/null; then
            replace_helper=true
            parts="Library $parts"
            next="The shortcut helper changed."
        fi
    else
        format=$(plutil -extract MXBloodProfileFormat raw "$dest/$helper/Contents/Info.plist" 2>/dev/null || true)
        test "$format" = MXP2 || die "Profiles require a helper update. Quit MXBlood and run ./install.sh --replace-mapper."
        # Prepare the editor signature against the exact current helper.
        # The installed Library directory stays in place throughout the update.
        if ! diff -qr "$src/$helper" "$dest/$helper" >/dev/null; then
            mv "$src/$helper" "$stage/built-helper"
            ditto "$dest/$helper" "$src/$helper"
            codesign --force --options runtime --sign - "$src"
            validate "$src"
            echo "Keeping the installed shortcut helper. Use --replace-mapper to update it separately." >&2
        fi
    fi
    if diff -qr "$src" "$dest" >/dev/null; then
        printf 'MXBlood is up to date at %s\n' "$dest"
        exit 0
    fi
    if lsof -t "$dest/Contents/MacOS/MXBlood" >/dev/null 2>&1; then
        die "Quit the MXBlood window before updating. Your shortcut helper can keep running for an editor update."
    fi
    mkdir "$saved"
    if [ "$replace_helper" = true ]; then
        if [ -z "${DESTDIR:-}" ]; then
            # shellcheck source=scripts/login-item.sh
            . ./scripts/login-item.sh
            read_login_state "$dest" "$dest/$helper"
            manage_login=true
            suspend_login || die "Could not pause the current shortcut helper."
        fi
        if lsof -t "$dest/$helper/Contents/MacOS/mxagent" >/dev/null 2>&1; then
            die "Pause shortcuts and close any process using MXBlood Shortcuts before updating."
        fi
    fi
    updating=true
    for part in $parts; do
        mv "$dest/Contents/$part" "$saved/$part"
        mv "$src/Contents/$part" "$dest/Contents/$part"
    done
    validate "$dest"
    touch "$dest"
    if [ "$manage_login" = true ]; then
        activating=true
        restore_login || die "Could not start the updated helper. Rolling back MXBlood."
    fi
    # Commit the files and the restored login state together.
    activating=false manage_login=false updating=false
fi
printf 'Installed MXBlood at %s\n' "$dest"
if [ -n "$next" ]; then printf '%s\n' "$next"; fi
