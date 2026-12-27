#!/bin/sh
# Exercise the installer's real state transitions without using the user's
# service manager, shortcut helper, or login settings.
set -eu
cd "$(dirname "$0")/.."
. ./scripts/login-item.sh
fixture=$(mktemp -d)
trap 'find "$fixture" -depth -delete' EXIT
export HOME="$fixture"
mkdir -p "$HOME/Library/Application Support/MXMap"
session="$HOME/Library/Application Support/MXMap/session"

sleep() { :; }
register_bundles() {
    case "$1" in
        -u)
            [ -z "$job" ] && [ "$login_registered" = false ] || exit 1
            [ "$2" = "$fixture/MXBlood Shortcuts.app" ] && [ "$3" = "$fixture" ] || exit 1
            events="$events forget"
            if [ "$outcome" = stale ]; then outcome=ok; fi ;;
        -f)
            [ "$2" = "$fixture" ] && [ "$3" = "$fixture/MXBlood Shortcuts.app" ] || exit 1
            events="$events refresh" ;;
        *) exit 1 ;;
    esac
}
launchctl() { echo "$job local.mxblood.shortcuts"; }
lsof() {
    if [ "$running" = true ]; then echo 42; else return 1; fi
}
notifyutil() {
    test "$*" = "-p local.mxmap.stop"
    events="$events pause"
    running=false
    job="- 0"
    echo Stopped > "$session"
}
open() {
    test "$1" = -gj && test "$2" = "$fixture/MXBlood Shortcuts.app"
    events="$events resume"
    running=true
}
login_command() {
    case "$1" in
        --login-status)
            echo "Login item: $status" >&2
            test "$status" = 1 ;;
        --login-off)
            events="$events off"
            if [ "$outcome" = refused ]; then return 1; fi
            job= ;;
        --login-on)
            events="$events on"
            case "$outcome" in
                stale) job="- 78" ;;
                mismatch) job="43 0"; running=true; outcome=ok ;;
                broken) job="- 78" ;;
                pending) return 2 ;;
                denied) echo "Grant permission" > "$session"; job="- 0" ;;
                ok) running=true; job="42 0" ;;
            esac ;;
        *) exit 1 ;;
    esac
}
prepare() {
    status=$1
    running=$2
    outcome=$3
    events=
    job=
    echo "${4:-Waiting for Bluetooth mouse}" > "$session"
    read_login_state "$fixture" "$fixture/MXBlood Shortcuts.app"
    suspend_login
}
expect() {
    if [ "$events" != "$1" ] || [ "$running" != "$2" ]; then
        echo "Expected '$1' (running $2), got '$events' (running $running)" >&2
        exit 1
    fi
}

if prepare 1 true refused; then exit 1; fi
restore_login
expect " pause off resume" true

prepare 1 true stale
restore_login > "$fixture/stale.log" 2>&1
expect " pause off refresh on off forget refresh on" true

# A PID for another executable or session is not a successful start.
prepare 1 true mismatch
restore_login > "$fixture/mismatch.log" 2>&1
expect " pause off refresh on pause off forget refresh on" true

prepare 1 false ok Stopped
restore_login
expect " off refresh on pause" false

for status in 0 2; do
    prepare "$status" false ok
    restore_login
    expect " refresh" false
done
prepare 0 true ok
restore_login
expect " pause refresh resume" true

# An approval prompt is not an execution failure. Do not retry or request access.
for outcome in pending denied; do
    prepare 1 true "$outcome"
    restore_login > "$fixture/$outcome.log" 2>&1
    expect " pause off refresh on" false
done

grep -q 'Login Items' "$fixture/pending.log"
grep -q 'Setup Guide' "$fixture/denied.log"

# Never leave a failed replacement relaunching. The previous bundle can then
# be restored and its login registration started again.
prepare 1 true broken
if restore_login > "$fixture/broken.log" 2>&1; then exit 1; fi
expect " pause off refresh on off forget refresh on off" false
outcome=ok
restore_login
expect " pause off refresh on off forget refresh on off refresh on" true
echo "Passed login item replacement tests."
