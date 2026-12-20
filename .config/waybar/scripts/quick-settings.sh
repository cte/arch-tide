#!/usr/bin/env bash
# Quick settings, opened from the bar's system icons and its now-playing chip: toggles the
# Tide panel (~/.config/quickshell/tide/QuickSettings.qml) with a Hyprland custom event.
exec hyprctl dispatch 'hl.dsp.event("quick\ttoggle")' >/dev/null
