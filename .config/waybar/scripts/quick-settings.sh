#!/usr/bin/env bash
# Quick settings, opened from the bar's system icons: toggles the
# Tide panel (~/.config/quickshell/tide/QuickSettings.qml) with a Hyprland custom event.
exec hyprctl dispatch 'hl.dsp.event("quick\ttoggle")' >/dev/null
