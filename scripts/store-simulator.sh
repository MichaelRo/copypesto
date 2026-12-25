#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Sourced by store-set.sh and store-film.sh: a disposable "$kind" simulator in "$device" and a "$work" folder.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
case "$kind" in
    iphone) model='^iPhone [0-9]+ Pro Max$' ;;
    ipad) model='^iPad Pro 13-inch' ;;
    *) echo "iphone or ipad, not $kind" >&2; exit 2 ;;
esac
work="$(mktemp -d "$PWD/.build/${0##*/}.XXXXXXXX")"
device=""
helper=""
cleanup() {
    [[ -z "$helper" ]] || kill "$helper" 2>/dev/null || true
    [[ -n "$device" ]] || return 0
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
    xcrun simctl delete "$device"
}
trap cleanup EXIT
# An iPad shows the date, so the day is always the same.
clock="9:41"
[[ "$kind" == iphone ]] || clock="2026-09-15T09:41:00.000$(date -j -f %Y-%m-%d 2026-09-15 +%z | sed -E 's/([0-9]{2})$/:\1/')"
runtime="$(scripts/pick-ios-simulator.sh --runtime)"
type="$(scripts/pick-ios-simulator.sh --device-type "$model" --runtime-id "$runtime")"
device="$(xcrun simctl create "Pesto Store Set $(uuidgen)" "$type" "$runtime")"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >"$work/boot.log"
xcrun simctl spawn "$device" defaults write -g AppleLocale en_US
xcrun simctl spawn "$device" defaults write -g AppleLanguages -array en-US
# An iPad hides its on-screen keyboard once it thinks a real one is attached, as it does after a test types a text.
for domain in com.apple.Preferences com.apple.keyboard.preferences; do
    xcrun simctl spawn "$device" defaults write "$domain" AutomaticMinimizationEnabled -bool false
done
xcrun simctl shutdown "$device"
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >>"$work/boot.log"
xcrun simctl status_bar "$device" override --batteryLevel 100 --batteryState discharging \
    --cellularMode active --cellularBars 4 --wifiBars 3
# A call of its own, last: with any other argument the simulator (iOS 27.2) shows the wrong weekday for a date.
xcrun simctl status_bar "$device" override --time "$clock"
[[ "${PESTO_STORE_APPEARANCE:-light}" == light ]] || xcrun simctl ui "$device" appearance dark
