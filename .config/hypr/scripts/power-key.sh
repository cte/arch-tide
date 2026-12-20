#!/usr/bin/env bash
# The power key's short press (logind leaves it to Hyprland; see tide/system/logind-tide.conf):
# the Tide power menu, or, on the lock screen where the menu can't show, sleep.
if pidof -q hyprlock; then
    exec systemctl suspend
fi
exec hyprctl dispatch 'hl.dsp.event("power\ttoggle")' >/dev/null
