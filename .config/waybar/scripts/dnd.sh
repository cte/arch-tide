#!/usr/bin/env bash
# Do not disturb in the bar: a bell-off, shown only while it's on (like airplane mode).
# Notifications.qml signals Waybar (SIGRTMIN+10) when it turns on or off. "sharing" means it
# turned itself on while the screen is shared.
case "$(qs -c tide ipc call notifications dndReason 2>/dev/null)" in
on)
    until=$(qs -c tide ipc call notifications dndUntil 2>/dev/null)
    printf '{"text": "\xee\x81\x9a", "class": "on", "tooltip": "Do not disturb%s: notifications go quietly to quick settings\\nCalls, calendar and alarms still show. Click to open quick settings"}\n' "${until:+ until $until}" ;;
sharing)
    printf '{"text": "\xee\x81\x9a", "class": "on", "tooltip": "Do not disturb, while your screen is shared\\nNotifications go quietly to quick settings; critical ones still show"}\n' ;;
*)
    printf '{"text": ""}\n' ;;
esac
