#!/usr/bin/env bash
# "Stay awake" in the bar: lit while quick settings holds its idle inhibitor (a logind lock,
# which hypridle honours). The panel signals Waybar (SIGRTMIN+9) when it turns it on or off.
# The tooltip gives the panel's reason: "Staying awake until 3:45 PM" or "... until turned off".
why=$(busctl --json=short call org.freedesktop.login1 /org/freedesktop/login1 \
        org.freedesktop.login1.Manager ListInhibitors 2>/dev/null |
      python3 -c 'import json,sys
for what, who, why, *_ in json.load(sys.stdin)["data"][0]:
    if who == "Tide": print(why); break' 2>/dev/null)
if [ -n "$why" ]; then
    printf '{"text": "", "class": "on", "tooltip": "%s: the screen won'"'"'t lock or sleep on its own"}\n' "$why"
else
    printf '{"text": "", "class": "off", "tooltip": "Stay awake is off"}\n'
fi
