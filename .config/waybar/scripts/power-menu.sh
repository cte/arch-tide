#!/usr/bin/env bash
# Power menu, launched from Waybar's power button: opens the Tide glass menu
# (~/.config/quickshell/tide/PowerMenu.qml) by sending it a Hyprland custom event.
# "bar" drops the menu from the button; Super+M and the power key centre it.
exec hyprctl dispatch 'hl.dsp.event("power\ttoggle\tbar")' >/dev/null
