#!/bin/sh
set -eu
cd "$(dirname "$0")"
export PATH="$PWD/.tools:$PATH"

command -v blood >/dev/null || { echo 'Run ./scripts/setup.sh to install Blood first.' >&2; exit 1; }
mkdir -p build
export MACOSX_DEPLOYMENT_TARGET=15.0
rm -f build/MXBlood.zip.sha256
out="$PWD/build/MXBlood.zip"
stage=$(mktemp -d "$PWD/build/.bundle.XXXXXX")
trap 'find "$stage" -depth -delete' EXIT
./scripts/build-inputs.sh > "$stage/MXBlood.inputs"
app="$stage/MXBlood.app"
helper="$app/Contents/Library/LoginItems/MXBlood Shortcuts.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$helper/Contents/MacOS"

# Keep the helper executable name stable across builds. Its signature is
# independent of the editor and is what macOS checks for shortcut access.
blood build mapper.main --frozen --opt s -o "$helper/Contents/MacOS/mxagent"
blood build editor.main --frozen --opt z -o "$app/Contents/MacOS/MXBlood"
cp mac/Info.plist "$app/Contents/"
cp mac/Mapper.plist "$helper/Contents/Info.plist"
for key in CFBundleVersion CFBundleShortVersionString; do
    value=$(plutil -extract "$key" raw mac/Info.plist)
    plutil -insert "$key" -string "$value" "$helper/Contents/Info.plist"
done
cp mac/artwork/*.png "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/en.lproj"
cp mac/InfoPlist.strings "$app/Contents/Resources/en.lproj/"

icons="$stage/MXBlood.iconset"
mkdir "$icons"
for size in 16 32 128 256 512; do
    sips -Z "$size" mac/MXBlood.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -Z "$((size * 2))" mac/MXBlood.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns -o "$app/Contents/Resources/MXBlood.icns" "$icons"

codesign --force --options runtime --sign - "$helper"
codesign --force --options runtime --sign - "$app"
codesign --verify --deep --strict "$app"
# A second unpacked app can be picked up by Finder and Launch Services.
# Keep only the signed archive after the temporary build directory closes.
for file in "$out" build/MXBlood.inputs; do
    test ! -L "$file" && test ! -d "$file" || exit 1
done
ditto -c -k --keepParent "$app" "$stage/MXBlood.zip"
unzip -tq "$stage/MXBlood.zip" >/dev/null
if ! ./scripts/build-inputs.sh | cmp -s - "$stage/MXBlood.inputs"; then
    echo "Build inputs changed during compilation. Run the build again." >&2
    exit 1
fi
mv -f "$stage/MXBlood.zip" "$out"
mv -f "$stage/MXBlood.inputs" build/MXBlood.inputs
printf 'Built %s\n' "$out"
