#!/usr/bin/env bash
# Wallpaper shortcuts for Waypaper Engine.
# While a playlist is running, step through the playlist;
# otherwise pick from the whole gallery / wallpaper history.
#   wallpaper.sh random | next | prev

action=${1:-random}

if waypaper-daemon playlist active --json 2>/dev/null | grep -q '"playlist_id"'; then
    case "$action" in
        prev) waypaper-daemon playlist prev-all ;;
        *)    waypaper-daemon playlist next-all ;;   # random and next both advance the playlist
    esac
else
    case "$action" in
        next) waypaper-daemon next ;;
        prev) waypaper-daemon previous ;;
        *)    waypaper-daemon random ;;
    esac
fi
