#!/bin/sh
# Sourced by install.sh only for a changed helper in the real Applications folder.
# The editor's CLI invokes SMAppService without opening a window.

login_command() {
    "$login_editor" "$1"
}

register_bundles() {
    registrar=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    [ -x "$registrar" ] || return 0
    "$registrar" "$@"
}

refresh_bundles() {
    # A forced refresh alone can retain the old helper's launch constraint.
    # Only forget the two paths after the failed job has been removed.
    if [ "${1:-}" = retry ]; then
        register_bundles -u "$login_bundle" "$login_app" || echo "Could not clear the old MXBlood registrations." >&2
    fi
    # Limit the refresh to this installation, including its embedded login item.
    if ! register_bundles -f "$login_app" "$login_bundle"; then
        # ServiceManagement can still start a correctly registered bundle.
        echo "Launch Services could not refresh MXBlood. Checking the helper directly." >&2
    fi
}

login_job() {
    launchctl list | awk '$3 == "local.mxblood.shortcuts" { print $1, $2 }'
}

# A session marker can outlive the process. Require the same PID to own
# the session file and run the installed executable before sending a stop.
shortcut_pid() {
    owner=$(lsof -nP -t "$login_session" 2>/dev/null) || return 1
    case "$owner" in ''|*[!0-9]*) return 1 ;; esac
    lsof -nP -a -p "$owner" -d txt -t "$login_exe" 2>/dev/null
}

session_report() {
    if [ -f "$login_session" ] && [ ! -L "$login_session" ]; then
        head -c 64 "$login_session" 2>/dev/null
    fi
}

read_login_state() {
    login_app=$1
    login_bundle=$2
    login_editor="$login_app/Contents/MacOS/MXBlood"
    login_exe="$login_bundle/Contents/MacOS/mxagent"
    login_session="$HOME/Library/Application Support/MXMap/session"
    # --login-status exits nonzero for disabled and approval-pending items.
    status=$(login_command --login-status 2>&1) || :
    case "$status" in
        'Login item: 1') login_mode=enabled; login_registered=true ;;
        'Login item: 0'|'Login item: 2'|'Login item: 3') login_mode=off; login_registered=false ;;
        *) echo "Could not read Start at login. $status" >&2; return 1 ;;
    esac
    previous_owner=$(shortcut_pid) || previous_owner=
    if [ -n "$previous_owner" ]; then
        if [ "$login_mode" = off ]; then login_mode=manual; fi
    elif lsof -nP -t "$login_exe" >/dev/null 2>&1; then
        echo "Pause shortcuts and close any process using MXBlood Shortcuts before updating." >&2
        return 1
    elif [ "$login_mode" = enabled ] && [ "$(session_report)" = Stopped ]; then
        login_mode=paused
    fi
}

pause_shortcuts() {
    if ! shortcut_pid >/dev/null; then return 0; fi
    notifyutil -p local.mxmap.stop || return 1
    remaining=30
    while lsof -nP -t "$login_exe" >/dev/null 2>&1; do
        [ "$remaining" -gt 0 ] || return 1
        remaining=$((remaining - 1))
        sleep 0.1
    done
}

suspend_login() {
    if [ "$login_mode" = off ]; then return 0; fi
    pause_shortcuts || return 1
    if [ "$login_registered" = false ]; then return 0; fi
    login_command --login-off >/dev/null 2>&1 || return 1
    login_registered=false
    # SMAppService can return before launchd has removed the old job.
    remaining=30
    while [ -n "$(login_job)" ]; do
        [ "$remaining" -gt 0 ] || return 1
        remaining=$((remaining - 1))
        sleep 0.1
    done
}

wait_for_shortcuts() {
    remaining=30
    while [ "$remaining" -gt 0 ]; do
        if [ "$login_mode" != manual ]; then
            job=$(login_job)
            case "$job" in
                '- 0'|'') ;;
                '- '*) return 1 ;;
                *) if [ "$(shortcut_pid)" = "${job%% *}" ]; then return 0; fi ;;
            esac
        elif shortcut_pid >/dev/null; then
            return 0
        fi
        # A new signature can require fresh user consent. The helper records
        # this and exits successfully. Never try to grant access here.
        if [ "$login_mode" = manual ] || [ "$job" = '- 0' ]; then
            if [ "$(session_report)" = 'Grant permission' ]; then
                echo "Shortcut access is pending. Open MXBlood → Setup Guide to approve MXBlood Shortcuts."
                return 0
            fi
        fi
        remaining=$((remaining - 1))
        sleep 0.1
    done
    return 1
}

restore_login() {
    # If unregistering was refused, the old job is still enabled. Registering
    # it again would do nothing, so resume only the helper we actually paused.
    if [ "$login_registered" = true ]; then
        if [ -n "$previous_owner" ] && ! shortcut_pid >/dev/null; then
            open -gj "$login_bundle" || return 1
        fi
        return 0
    fi
    refresh_bundles
    case "$login_mode" in
        off) return 0 ;;
        manual)
            open -gj "$login_bundle" || return 1
            wait_for_shortcuts
            return $?
            ;;
    esac
    for attempt in first retry; do
        rc=0
        login_registered=true
        login_command --login-on >/dev/null 2>&1 || rc=$?
        if [ "$rc" = 2 ]; then
            echo "macOS needs your approval for Start at login. Review Login Items in System Settings."
            return 0
        fi
        if [ "$rc" != 0 ]; then
            login_registered=false
        elif wait_for_shortcuts; then
            if [ "$login_mode" = paused ]; then pause_shortcuts || return 1; fi
            return 0
        fi
        # An enabled item can still have a stale launchd job (EX_CONFIG).
        # Remove the failed job even if the retry also failed.
        suspend_login || return 1
        if [ "$attempt" = first ]; then
            echo "Refreshing the MXBlood login item after a failed start." >&2
            refresh_bundles retry
        fi
    done
    return 1
}
