#!/bin/sh
# vega: create the virtual display and start Sunshine on it. Run by hosts/vega.lua at start.
set -eu
if ! hyprctl -j monitors all | python -c 'import json,sys; sys.exit(0 if any(m["name"] == "HEADLESS-0" for m in json.load(sys.stdin)) else 1)'; then
    hyprctl output create headless HEADLESS-0
fi
systemctl --user import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
dbus-update-activation-environment --systemd WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
systemctl --user start sunshine-headless.service
