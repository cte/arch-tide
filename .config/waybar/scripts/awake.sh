#!/usr/bin/env bash
# "Stay awake" in the bar: lit while quick settings holds its idle inhibitor (a logind lock,
# which hypridle honours). The panel signals Waybar (SIGRTMIN+9) when it turns it on or off.
if systemd-inhibit --list --no-legend 2>/dev/null | grep -q '^ *Tide '; then
    printf '{"text": "", "class": "on", "tooltip": "Staying awake: the screen won'"'"'t lock or sleep on its own"}\n'
else
    printf '{"text": "", "class": "off", "tooltip": "Stay awake is off"}\n'
fi
