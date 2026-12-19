#!/usr/bin/env bash
# Run by swaync when a notification is clicked: focus the window of the app
# that sent it. Many apps (Ghostty, Slack, Chrome) don't reliably raise
# themselves on Wayland, so we ask Hyprland directly.
# swaync provides SWAYNC_DESKTOP_ENTRY and SWAYNC_APP_NAME.

addr=$(hyprctl clients -j | python3 -I -c '
import json, os, sys
keys = {k.lower().removesuffix(".desktop")
        for k in (os.environ.get("SWAYNC_DESKTOP_ENTRY", ""), os.environ.get("SWAYNC_APP_NAME", ""))
        if k}
if not keys:
    sys.exit()
def matches(c):
    names = {c.get("class", "").lower(), c.get("initialClass", "").lower()}
    # also match "slack" against "Slack", "google-chrome" against "Google-chrome", etc.
    return bool(keys & names) or any(k.split(".")[-1] in names for k in keys)
wins = [c for c in json.load(sys.stdin) if c.get("mapped") and matches(c)]
if wins:
    print(min(wins, key=lambda c: c.get("focusHistoryID", 1 << 30))["address"])
')

[ -n "$addr" ] && hyprctl dispatch "hl.dsp.focus({ window = \"address:$addr\" })" >/dev/null
exit 0
