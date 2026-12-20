#!/usr/bin/env bash
# Airplane mode, for Waybar: shows a plane in the bar while every radio (Wi-Fi and Bluetooth)
# is switched off, and sends a notification each time that turns on or off.
#
# The airplane key (F10, or Fn+F10 with Fn-lock on) is handled by the kernel itself, which
# switches every radio off or back on with nothing on screen; this makes it visible.
# Runs continuously as a custom module (return-type json), woken by rfkill's events.
#
# For testing: RFKILL_DIR, a fake /sys/class/rfkill; RFKILL_EVENTS, a file to follow for events.

dir=${RFKILL_DIR:-/sys/class/rfkill}
here=$(dirname "$(readlink -f "$0")")
icon_on=$here/airplane.png          # the bar's paper plane (Lucide's send), in white
icon_off=$here/airplane-off.png     # the same, crossed out
events() { if [ -n "$RFKILL_EVENTS" ]; then tail -n0 -f "$RFKILL_EVENTS"; else stdbuf -oL rfkill event; fi; }

# "on" when there is at least one radio and none of them is on
mode() {
    local any=0 d
    for d in "$dir"/rfkill*; do
        [ -e "$d/soft" ] || continue
        any=1
        [ "$(cat "$d/soft")" = 0 ] && [ "$(cat "$d/hard")" = 0 ] && { echo off; return; }
    done
    [ $any = 1 ] && echo on || echo off
}

# names of the radios that are switched off, e.g. "Bluetooth"
blocked() {
    local d t out=()
    for d in "$dir"/rfkill*; do
        [ -e "$d/soft" ] || continue
        [ "$(cat "$d/soft")" = 0 ] && [ "$(cat "$d/hard")" = 0 ] && continue
        t=$(cat "$d/type")
        case $t in wlan) t="Wi-Fi" ;; bluetooth) t="Bluetooth" ;; wwan) t="Mobile data" ;; esac
        out+=("$t")
    done
    local IFS=,; echo "${out[*]}" | sed 's/,/ and /g'
}

show() {
    if [ "$1" = on ]; then
        printf '%s\n' '{"text": "", "class": "on", "tooltip": "Airplane mode: Wi-Fi and Bluetooth are off\nClick (or press F10) to turn them back on"}'
    else
        printf '%s\n' '{"text": "", "class": "off"}'
    fi
}

notify() {
    local body
    if [ "$1" = on ]; then
        body="Wi-Fi and Bluetooth are off. Press F10 again, or click the plane in the bar, to turn them back on."
        notify-send -a "Airplane mode" -i "$icon_on" \
            -h string:x-canonical-private-synchronous:airplane "Airplane mode on" "$body"
    else
        # Turning Wi-Fi back on from its menu leaves Bluetooth off: say so
        local still; still=$(blocked)
        body="Wi-Fi and Bluetooth are back on."
        [ -n "$still" ] && body="$still is still off. To turn it on too, run: rfkill unblock all"
        notify-send -a "Airplane mode" -i "$icon_off" \
            -h string:x-canonical-private-synchronous:airplane "Airplane mode off" "$body"
    fi
}

last=$(mode)
show "$last"

# Waybar runs this script in its own process group: when it stops the script, take the
# whole group down, or the loop's subshells and rfkill would outlive it. (The loop runs in
# the background so the trap can fire while we wait.)
trap 'trap - EXIT TERM; kill 0' EXIT TERM INT HUP

# rfkill prints a line per radio as it changes; the key switches them one at a time, so
# wait for the burst to settle before looking.
events | while read -r _; do
    while read -r -t 0.3 _; do :; done
    now=$(mode)
    [ "$now" = "$last" ] && continue
    last=$now
    show "$now"
    notify "$now"
done &
wait
