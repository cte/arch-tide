#!/usr/bin/env bash
# Text for hyprlock's labels (hyprlock.conf):
#   battery  "85%", "85% · Charging" or "100% · Plugged in"; nothing on a machine without one
#   caps     "Caps Lock is on" while any keyboard's Caps Lock LED is lit, else nothing
case "$1" in
battery)
    bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)
    [ -n "$bat" ] || exit 0
    pct=$(cat "$bat/capacity"); status=$(cat "$bat/status")
    case "$status" in
        Charging) echo "$pct% · Charging" ;;
        Full|"Not charging") echo "$pct% · Plugged in" ;;
        *) echo "$pct%" ;;
    esac ;;
caps)
    cat /sys/class/leds/*::capslock/brightness 2>/dev/null | grep -q '[1-9]' && echo "Caps Lock is on" ;;
esac
exit 0
