#!/bin/sh
set -eu
cd "$(dirname "$0")"
export PATH="$PWD/.tools:$PATH"
screenshots=
render=true
case "$#:${1:-}" in
    0:) set -- ;;
    1:--screenshots) screenshots="$PWD/docs/images"; set -- ;;
    1:--ci)
        set -- --release --guard
        # Hosted VMs can lack a Metal device. Keep all CPU layout and
        # event-routing tests, skipping only the actual GPU window.
        metal=$(swift -e 'import Metal; print(MTLCreateSystemDefaultDevice() != nil)')
        if [ "$metal" = false ]; then
            render=false
            set -- "$@" --skip-tag gpu
            echo "No Metal device. Skipping native rendering on this runner."
        fi
        ;;
    *) echo "Usage: ./test.sh [--screenshots | --ci]" >&2; exit 64 ;;
esac
command -v blood >/dev/null || { echo 'Run ./scripts/setup.sh to install Blood first.' >&2; exit 1; }
rm -f build/MXBlood.zip.sha256
blood check --frozen
blood test --frozen "$@"
blood lint --frozen
/bin/sh scripts/test-login-item.sh
./build.sh

installer="$PWD/install.sh"
tmp=$(mktemp -d "$PWD/build/.test.XXXXXX")
pid=
cleanup() {
    if [ -n "$pid" ]; then kill -TERM "$pid" 2>/dev/null || true; fi
    # AppKit registers the release even when the test window is hidden.
    # Retire only this test run's paths after removing its temporary files.
    find "$tmp" -depth -delete
    lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    if [ -x "$lsregister" ]; then
        bundle="$tmp/release/MXBlood.app"
        "$lsregister" -u "$bundle/Contents/Library/LoginItems/MXBlood Shortcuts.app" >/dev/null 2>&1 || true
        "$lsregister" -u "$bundle" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT
build="$PWD/build"
(cd "$build" && shasum -a 256 MXBlood.zip MXBlood.inputs) > "$tmp/tested.sha256"
ditto -x -k "$build/MXBlood.zip" "$tmp/release"
contents="$tmp/release/MXBlood.app/Contents"
editor="$contents/MacOS/MXBlood"
mapper="$contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/MacOS/mxagent"
plutil -lint "$contents/Info.plist" "$contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/Info.plist"
test "$(plutil -extract CFBundleDisplayName raw "$contents/Info.plist")" = MXBlood
test -s "$contents/Resources/MXBlood.icns"
test "$(plutil -extract CFBundleIdentifier raw "$contents/Info.plist")" = local.mxblood.editor
test "$(plutil -extract CFBundleIdentifier raw "$contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/Info.plist")" = local.mxblood.shortcuts
test "$(plutil -extract MXBloodProfileFormat raw "$contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/Info.plist")" = MXP2
test "$(plutil -extract LSBackgroundOnly raw "$contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/Info.plist")" = true
for model in master 2s 3 3s 4 anywhere-2 anywhere-2s anywhere-3 vertical ergo; do
    sips -g pixelHeight "$contents/Resources/$model-thumb.png" | grep -q 'pixelHeight: 168'
    sips -g pixelHeight "$contents/Resources/$model-front.png" | grep -q 'pixelHeight: 704'
    case "$model" in
        vertical) height=400 ;;
        ergo) height=432 ;;
        2s|anywhere-2s|anywhere-3) height=960 ;;
        *) height=1024 ;;
    esac
    sips -g pixelHeight "$contents/Resources/$model-side.png" | grep -q "pixelHeight: $height"
done
for exe in "$editor" "$mapper"; do
    test "$(lipo -archs "$exe")" = arm64
    test "$(vtool -show-build "$exe" | awk '/minos/ {print $2}')" = 15.0
    codesign --display --verbose=3 "$exe" 2>&1 | grep -q '^CodeDirectory .*flags=.*runtime'
    if otool -L "$exe" | tail -n +2 | grep -Ev '^[[:space:]]+(/usr/lib/|/System/Library/)'; then
        echo "Non-system runtime dependency in $exe" >&2
        exit 1
    fi
done
if otool -L "$mapper" | grep -Eq 'AppKit|Metal|WebKit|SwiftUI'; then
    echo "The background mapper linked a UI framework" >&2
    exit 1
fi

# Test the lock and signal handler on an isolated session. --idle-test never
# opens a mouse, registers the live control signals or posts a shortcut.
cd "$tmp"
"$mapper" --idle-test &
pid=$!
attempt=0
until grep -q 'Waiting for Bluetooth' session 2>/dev/null; do
    kill -0 "$pid"
    attempt=$((attempt + 1))
    test "$attempt" -lt 100
    sleep 0.05
done
"$mapper" --idle-test
kill -TERM "$pid"
wait "$pid"
pid=
test "$(cat session)" = Stopped

# The macOS Metal backend renders without opening a visible window. Keep any
# preferences, the isolated helper lock and the real user's profile separate.
mkdir home
if [ "$render" = true ]; then
    for page in devices list named long-profile all setup offline picker anywhere vertical classic settings add welcome access denied failed paused guide empty edited; do
        set -- "--$page"
        case "$page" in
            named) set -- --list --named ;;
            long-profile) set -- --long-profile --list ;;
            picker) set -- --setup --picker ;;
            offline) set -- --setup --offline ;;
            anywhere) set -- --setup --model=7 ;;
            vertical) set -- --setup --model=10 ;;
            classic) set -- --setup --model=1 ;;
            edited) set -- --setup --edited ;;
            welcome) set -- --guide --fresh --empty ;;
            access) set -- --guide --denied ;;
            denied) set -- --guide --denied --empty --alert ;;
            failed) set -- --guide --failed ;;
        esac
        BLOOD_UI_HEADLESS_SCRIPT=0 HOME="$tmp/home" "$editor" --headless-render "$tmp/$page.png" --frames 4 --compact "$@" >"$page.log" 2>&1 || {
            cat "$page.log" >&2
            exit 1
        }
        test -s "$page.png"
        grep -q 'viewport 970x620' "$page.log"
    done
    for screen in devices list long-profile; do grep -q '2 images' "$screen.log"; done
    for screen in all named; do grep -q '4 images' "$screen.log"; done
    grep -q '14 strokes, 1 images' setup.log
    grep -q '12 strokes, 1 images' classic.log
    grep -q '10 strokes, 1 images' anywhere.log
    grep -q '8 strokes, 2 images' vertical.log
    grep -q '12 strokes, 2 images' offline.log
    grep -q '0 images' settings.log
    grep -q '0 images' empty.log
    for screen in welcome access denied guide failed; do grep -q '1 images' "$screen.log"; done
fi

# Every installer invocation uses its own filesystem root, including the
# system Applications directory. No test registers or opens a login item.
install_test() {
    HOME="$tmp/home" DESTDIR="$tmp/system" PATH="${test_path:-$PATH}" "$installer" "$@"
}
apps="$tmp/system/Applications"
app="$apps/MXBlood.app"
personal="$tmp/home/Applications"
helper="$app/Contents/Library/LoginItems/MXBlood Shortcuts.app"
login="$helper/Contents/MacOS/mxagent"
binary="$app/Contents/MacOS/MXBlood"
install_test >first.log
grep -q "finish setup" first.log
test -x "$binary" && test -x "$login"
test ! -e "$personal/MXBlood.app"
test ! -e "$personal/MXMap.app"
diff -qr "$tmp/release/MXBlood.app" "$app"
# Signed updates only apply to an existing Developer ID installation.
if install_test --update-from "$tmp/release/MXBlood.app" >unsigned.log 2>&1; then exit 1; fi
grep -q 'requires a Developer ID installation' unsigned.log
diff -qr "$tmp/release/MXBlood.app" "$app"
before=$(stat -f %i "$login")
before_editor=$(stat -f %i "$binary")
install_test >repeat.log
grep -q 'up to date' repeat.log
test "$(stat -f %i "$login")" = "$before"
test "$(stat -f %i "$binary")" = "$before_editor"

# Even an explicit helper upgrade leaves identical helper files in place.
# An open descriptor would prevent a real replacement.
plutil -replace CFBundleShortVersionString -string old "$app/Contents/Info.plist"
codesign --force --sign - "$app"
install_test --replace-mapper 3<"$login" >same-helper.log
test "$(stat -f %i "$login")" = "$before"
diff -qr "$tmp/release/MXBlood.app" "$app"

# A distribution signature is never replaced by a development build.
mkdir "$tmp/signed"
cat >"$tmp/signed/codesign" <<'SHIM'
#!/bin/sh
if [ "$1" = --display ]; then echo 'Authority=Developer ID Application: Test' >&2; exit 0; fi
exec /usr/bin/codesign "$@"
SHIM
chmod +x "$tmp/signed/codesign"
if (test_path="$tmp/signed:$PATH"; install_test --replace-mapper) >signed.log 2>&1; then exit 1; fi
grep -q 'signed for distribution' signed.log
diff -qr "$tmp/release/MXBlood.app" "$app"

# An editor upgrade must leave the approved helper in place even when a
# different compatible helper was built.
plutil -replace CFBundleVersion -string 77 "$helper/Contents/Info.plist"
codesign --force --sign - "$helper"
plutil -replace CFBundleShortVersionString -string old "$app/Contents/Info.plist"
codesign --force --sign - "$app"
before=$(stat -f %i "$login")
before_editor=$(stat -f %i "$binary")
cp "$login" "$tmp/approved"
if install_test 3<"$binary" >open.log 2>&1; then exit 1; fi
grep -q 'Quit the MXBlood' open.log
test "$(stat -f %i "$binary")" = "$before_editor"
install_test >editor.log 2>&1
grep -q "Keeping the installed" editor.log
if grep -q "helper changed" editor.log; then exit 1; fi
test "$(stat -f %i "$login")" = "$before"
cmp "$tmp/approved" "$login"
test "$(plutil -extract CFBundleVersion raw "$helper/Contents/Info.plist")" = 77
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")"
codesign --verify --deep --strict "$app"

# A two-model helper needs an explicit upgrade before saving MXP2.
plutil -replace MXBloodProfileFormat -string MXP1 "$helper/Contents/Info.plist"
codesign --force --sign - "$helper"
codesign --force --sign - "$app"
before=$(stat -f %i "$login")
before_editor=$(stat -f %i "$binary")
if install_test >upgrade.log 2>&1; then exit 1; fi
grep -q 'Profiles require a helper update' upgrade.log
test "$(stat -f %i "$login")" = "$before"
test "$(stat -f %i "$binary")" = "$before_editor"
# Refuse to replace a helper that is in use. An open descriptor is
# sufficient to exercise the guard without launching the installed app.
if install_test --replace-mapper 3<"$login" >busy.log 2>&1; then exit 1; fi
grep -q 'Pause shortcuts' busy.log

# Interrupt the swap after the old Library and editor have been moved.
# Let cleanup use the real mv so we can verify every byte was restored.
ditto "$app" "$tmp/original"
mkdir "$tmp/shims"
cat >"$tmp/shims/mv" <<'SHIM'
#!/bin/sh
case "$1" in
    */.mxblood.*/MXBlood.app/Contents/MacOS) exit 73 ;;
esac
exec /bin/mv "$@"
SHIM
chmod +x "$tmp/shims/mv"
rc=0
(test_path="$tmp/shims:$PATH"; install_test --replace-mapper) >rollback.log 2>&1 || rc=$?
test "$rc" = 73
diff -qr "$tmp/original" "$app"
test "$(stat -f %i "$login")" = "$before"
codesign --verify --deep --strict "$app"
install_test --replace-mapper >replace.log
grep -q "helper changed" replace.log
if grep -q "helper changed" rollback.log; then exit 1; fi
test "$(stat -f %i "$login")" != "$before"
diff -qr "$tmp/release/MXBlood.app" "$app"
codesign --verify --deep --strict "$app"

# Never resurrect a legacy personal copy or put a new app beside one.
mkdir -p "$personal"
for alt in "$personal/MXBlood.app" "$personal/MXMap.app" "$apps/MXMap.app"; do
    mv "$app" "$alt"
    if install_test >conflict.log 2>&1; then exit 1; fi
    grep -q 'another installation' conflict.log
    test ! -e "$app"
    diff -qr "$tmp/release/MXBlood.app" "$alt"
    mv "$alt" "$app"
done
mv "$app" "$tmp/elsewhere"
ln -s "$tmp/elsewhere" "$app"
if install_test >symlink.log 2>&1; then exit 1; fi
grep -q 'symlink' symlink.log
diff -qr "$tmp/release/MXBlood.app" "$tmp/elsewhere"
if [ -n "$screenshots" ]; then
    mkdir -p "$screenshots"
    cp devices.png "$screenshots/overview.png"
    cp named.png "$screenshots/list.png"
    cp setup.png "$screenshots/mouse-details.png"
    cp access.png "$screenshots/allow-shortcuts.png"
fi
# Record the tested ZIP and all build inputs together. Refuse a concurrent edit.
"$(dirname "$installer")/scripts/build-inputs.sh" | cmp -s - "$build/MXBlood.inputs" || {
    echo "Build inputs changed during testing. Run ./test.sh again." >&2
    exit 1
}
(cd "$build" && shasum -a 256 -c "$tmp/tested.sha256")
mv "$tmp/tested.sha256" "$build/MXBlood.zip.sha256"
echo "Passed helper lifecycle, package and installation tests."
