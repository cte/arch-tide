#!/usr/bin/env bash
# Mic, camera and screen-share indicators (quickshell/tide/Privacy.qml), shown only while one
# is in use. Privacy.qml signals Waybar (SIGRTMIN+11) when they change.
qs -c tide ipc call privacy bar 2>/dev/null || printf '{"text": ""}\n'
