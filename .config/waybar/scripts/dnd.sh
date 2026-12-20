#!/usr/bin/env bash
# Do not disturb in the bar: a bell-off, shown only while it's on (like airplane mode).
# Notifications.qml signals Waybar (SIGRTMIN+10) when it turns it on or off.
if [ "$(qs -c tide ipc call notifications isDnd 2>/dev/null)" = true ]; then
    printf '{"text": "\xee\x81\x9a", "class": "on", "tooltip": "Do not disturb: notifications go quietly to quick settings\\nCritical ones still show. Click to open quick settings"}\n'
else
    printf '{"text": ""}\n'
fi
