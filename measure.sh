#!/bin/sh
# Neither mode opens a mouse or launches an editor.
set -eu
cd "$(dirname "$0")"
export PATH="$PWD/.tools:$PATH"
pid=
cleanup() {
    if [ -n "$pid" ]; then kill -TERM "$pid" 2>/dev/null || true; fi
    find "$tmp" -depth -delete
}
if [ "$#" = 1 ] && [ "$1" = --idle ]; then
    archive="$PWD/build/MXBlood.zip"
    test -f "$archive" || { echo "Run ./build.sh first." >&2; exit 1; }
    tmp=$(mktemp -d "$PWD/build/.measure.XXXXXX")
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    cd "$tmp"
    unzip -p "$archive" 'MXBlood.app/Contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/MacOS/mxagent' >mxagent
    chmod +x mxagent
    echo "Idle helper with default mappings and no open device"
    HOME="$tmp" ./mxagent --idle-test &
    pid=$!
    sleep 1
    grep -q 'Waiting for Bluetooth' session
    ps -p "$pid" -o pid,rss,%cpu,etime,time,comm
    vmmap -summary "$pid" | grep -i 'physical footprint'
    kill -TERM "$pid"
    wait "$pid"
    pid=
    test "$(cat session)" = Stopped
    exit 0
fi
if [ "$#" != 0 ]; then echo "Usage: ./measure.sh [--idle]" >&2; exit 64; fi

session="$HOME/Library/Application Support/MXMap/session"
for candidate in $(lsof -nP -t "$session" 2>/dev/null); do
    if lsof -nP -p "$candidate" -Fn 2>/dev/null | grep -Fxq 'n/Applications/MXBlood.app/Contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/MacOS/mxagent'; then
        pid=$candidate
        break
    fi
done
if [ -n "$pid" ]; then
    echo "MXBlood shortcut helper. RSS is in KiB. CPU is a point-in-time sample."
    ps -p "$pid" -o pid,rss,%cpu,etime,time,comm
    vmmap -summary "$pid" | grep -i 'physical footprint'
else
    echo "No running shortcut helper detected. Measuring report decoding only."
fi

echo "Synthetic input. One changing button report per iteration."
blood bench core --samples 9 --min-ms 100
