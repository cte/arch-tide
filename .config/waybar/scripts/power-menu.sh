#!/usr/bin/env bash
# Power menu, launched from Waybar's power button: opens the Tide glass menu
# (~/.config/quickshell/tide/PowerMenu.qml) by sending it a Hyprland custom event.
exec hyprctl dispatch 'hl.dsp.event("power\ttoggle")' >/dev/null
