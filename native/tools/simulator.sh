#!/bin/bash
# Installs and drives the app on the simulator of the slot held. Called by the Makefile, inside the simulator lock.
# Adapted from the cocktail repo's tools/simulator.sh.
#
#     tools/simulator.sh prepare                        boot, tidy the status bar, install
#     tools/simulator.sh shot out.png [argument ...]    launch, wait until the app says it is ready, screenshot
#
# SIM is the simulator's UDID, from the lock (never "booted": others are running), APP the built bundle.
set -eu
: "${SIM:?}" "${APP:?}"
ID=com.mglerner.gobattlekit.dev
# The simulator lock of the whole machine, which belongs to the cocktail repo. Always this path, never a copy.
LOCK=/Users/mglerner/coding/cocktail/tools/xc-lock.sh
[ "${XC_LOCK_HELD:-}" = 1 ] || { echo "simulator.sh: run through the simulator lock" >&2; exit 64; }

case "${1:-}" in
prepare)
    xcrun simctl bootstatus "$SIM" -b >/dev/null
    xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
    # Always: another worktree may have installed its own build since.
    # A new simulator covers the first keyboard with an introduction to swipe typing.
    xcrun simctl spawn "$SIM" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
    # A build with another id could replace another app, such as the live one.
    found=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")
    [ "$found" = "$ID" ] || { echo "simulator.sh: refusing to install $found" >&2; exit 65; }
    # Not while a build is writing the bundle.
    "$LOCK" --build xcrun simctl install "$SIM" "$APP"
    ;;
shot)
    out=$2
    shift 2
    mkdir -p "$(dirname "$out")"
    token=$$-$RANDOM
    signal=$(xcrun simctl get_app_container "$SIM" "$ID" data)/tmp/ready-$token
    # The previous picture must not pass for this one if anything below fails.
    timings=$(dirname "$signal")/timings.txt
    rm -f "$out" "$timings"
    xcrun simctl launch --terminate-running-process "$SIM" "$ID" -ready "$token" "$@" >/dev/null
    for _ in $(seq 1 "$(( ${READY_TIMEOUT:-60} * 5 ))"); do
        if [ -e "$signal" ]; then
            message=$(cat "$signal")
            rm -f "$signal"
            xcrun simctl io "$SIM" screenshot --type=png "$out" >/dev/null 2>&1
            # Of `-timings`.
            [ ! -e "$timings" ] || cp "$timings" "${out%.png}.timings.txt"
            if [ -n "$message" ]; then echo "simulator.sh: $message (see $out)" >&2; exit 1; fi
            echo "$out"
            exit 0
        fi
        sleep 0.2
    done
    xcrun simctl io "$SIM" screenshot --type=png "$out" >/dev/null 2>&1 || true
    echo "simulator.sh: the app did not report ready within ${READY_TIMEOUT:-60} s: $* (see $out)" >&2
    exit 1
    ;;
*)
    sed -n 2,8p "$0" >&2
    exit 64
    ;;
esac
