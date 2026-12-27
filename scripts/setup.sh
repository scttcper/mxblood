#!/bin/sh
# Normal setup uses only the checked-in release. Upgrades are explicit.
set -eu
cd "$(dirname "$0")/.."
die() { echo "$1" >&2; exit 1; }
case "$#:${1:-}" in
    0:) mode=setup ;;
    1:--check|1:--update) mode=$1 ;;
    *) echo "Usage: ./scripts/setup.sh [--check | --update]" >&2; exit 64 ;;
esac

current=$(awk -F '"' '/^[[:space:]]*toolchain:/ { print $2 }' workspace.blood)
pin=scripts/blood.sha256
read -r sha256 asset < "$pin"
[ "$asset" = "blood-$current-macos-arm64.tar.gz" ] || die "Blood checksum and workspace pins disagree."
printf '%s\n' "$current $sha256" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+ [0-9a-f]{64}$' ||
    die "Invalid Blood pin."
version=$current
if [ "$mode" != setup ]; then
    command -v gh >/dev/null || die "Checking Blood releases requires the GitHub CLI (gh)."
    # shellcheck disable=SC2016 # $tag belongs to the jq filter.
    release=$(gh api repos/anomalyco/blood/releases/latest --jq '
        select(.draft == false and .prerelease == false) |
        .tag_name as $tag | .assets[] |
        select(.name == "blood-\($tag[1:])-macos-arm64.tar.gz") |
        "\($tag) \(.digest)"')
    printf '%s\n' "$release" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+ sha256:[0-9a-f]{64}$' ||
        die "Missing Blood release or Apple silicon checksum."
    version=${release%% *}
    version=${version#v}
    if [ "$version" = "$current" ]; then
        [ "$sha256" = "${release##*:}" ] || die "Published checksum changed for Blood $current."
    else
        [ "$(printf '%s\n' "$current" "$version" | sort -V | tail -1)" = "$version" ] ||
            die "Latest release $version is older than the pinned Blood $current."
        echo "Blood $current → $version"
        [ "$mode" != --check ] || exit 1
        sha256=${release##*:}
        asset="blood-$version-macos-arm64.tar.gz"
    fi
fi

[ "$(uname -sm)" = "Darwin arm64" ] || die "MXBlood requires an Apple silicon Mac."
major=$(sw_vers -productVersion)
[ "${major%%.*}" -ge 15 ] || die "MXBlood requires macOS 15 or later."
xcrun --find clang >/dev/null || die "Install Apple's Command Line Tools first."

# Don't let Blood switch versions or download a global toolchain behind us.
export PATH="$PWD/.tools:$PATH" BLOOD_TOOLCHAIN=local
has_toolchain() {
    case "$(blood --version 2>/dev/null)" in
        "blood $version"|"blood $version "*) return 0 ;;
        *) return 1 ;;
    esac
}
if [ "$mode" = --check ]; then
    has_toolchain || die "Run ./scripts/setup.sh before checking packages."
    report=$(blood pkg update --dry-run --json) || die "Blood could not resolve packages. $report"
    [ "$(printf '%s\n' "$report" | plutil -extract changed raw -o - -)" = false ] ||
        die "The package lock needs updating. Run ./scripts/setup.sh --update."
    echo "Blood $current and its packages are current."
    exit 0
fi

tmp=$(mktemp -d "$PWD/.tools.XXXXXX")
trap 'find "$tmp" -depth -delete' EXIT
trap 'exit 1' HUP INT TERM
# Recheck before publishing in case the checkout changed during a download.
shasum -a 256 workspace.blood package.lock "$pin" > "$tmp/before"
if ! has_toolchain; then
    if [ -e .tools ] || [ -L .tools ]; then
        # Preserve a previous Blood install. Leave shared tool directories alone.
        extra=$(find .tools -mindepth 1 -maxdepth 1 ! -name blood ! -name std-store \
            ! -name share ! -name SHA256SUMS.txt ! -name .DS_Store -print)
        if [ -L .tools ] || [ ! -x .tools/blood ] || [ ! -d .tools/std-store ] || [ -n "$extra" ]; then
            die "Move the existing .tools aside before installing Blood."
        fi
    fi
    if ! command -v gh >/dev/null || ! gh release download "v$version" --repo anomalyco/blood --pattern "$asset" --dir "$tmp"; then
        curl -fLsS --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/$asset" -o "$tmp/$asset"
    fi
    (cd "$tmp" && printf '%s  %s\n' "$sha256" "$asset" | shasum -a 256 -c -)
    mkdir "$tmp/toolchain"
    tar -xzf "$tmp/$asset" -C "$tmp/toolchain" blood std-store share/migrations
    export PATH="$tmp/toolchain:$PATH"
    has_toolchain || die "Expected Blood $version in $asset."
fi

if [ "$mode" = --update ]; then
    # Resolve and test in a copy so failed migrations leave this checkout intact.
    project="$tmp/project"
    mkdir "$project"
    cp workspace.blood package.lock "$project"
    for manifest in */package.blood; do cp -R "${manifest%/*}" "$project/"; done
    (
        cd "$project"
        if [ "$version" != "$current" ]; then blood toolchain use "$version"; fi
        blood pkg update
        if [ "$version" != "$current" ]; then blood rewrite --from "$current" --to "$version"; fi
        blood check --frozen
        blood test --frozen
    )
    printf '%s  %s\n' "$sha256" "$asset" > "$tmp/blood.sha256"
else
    blood pkg fetch
    blood check --frozen
fi

shasum -a 256 -c --quiet "$tmp/before" || die "Blood pins changed during setup. Run setup again."
if [ -d "$tmp/toolchain" ]; then
    if [ -d .tools ]; then
        backup=$(mktemp -d "$PWD/.tools.previous.XXXXXX")
        mv .tools "$backup/toolchain"
        echo "Saved previous compiler in $backup/toolchain"
    fi
    mv "$tmp/toolchain" .tools
fi
if [ "$mode" = --update ]; then
    for file in workspace.blood package.lock; do
        cmp -s "$project/$file" "$file" || mv "$project/$file" "$file"
    done
    cmp -s "$tmp/blood.sha256" "$pin" || mv "$tmp/blood.sha256" "$pin"
    echo "Verified Blood $version and its packages. Run ./test.sh --ci to test the app."
fi
