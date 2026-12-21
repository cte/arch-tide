#!/usr/bin/env bash
# Runs a Quickshell config (qs-keep.sh tide) and starts it again if it stops on its own, so
# a crash or a stray kill doesn't leave the bar's panels dead. Each stop is logged with how
# it ended:  journalctl -t qs-keep
#
# Not restarted: a config quit on purpose (qs -c NAME kill exits 0), one another instance has
# replaced (a manual restart), or one that dies within 10 s of starting 5 times in a row (a
# broken config). It also stops once Hyprland is gone.
cfg=${1:?usage: qs-keep.sh CONFIG}
quick=0
while :; do
    started=$SECONDS
    qs -c "$cfg"
    status=$?
    if (( status > 128 )); then how="killed by SIG$(kill -l $((status - 128)) 2>/dev/null || echo $((status - 128)))"
    else how="exit status $status"; fi
    ran=$((SECONDS - started))

    if (( status == 0 )); then
        logger -t qs-keep "$cfg quit ($how) after ${ran}s; not restarting"; exit 0
    fi
    if ! hyprctl -j version >/dev/null 2>&1; then
        logger -t qs-keep "$cfg stopped ($how) and Hyprland is gone; not restarting"; exit 0
    fi
    if qs list -c "$cfg" -j 2>/dev/null | grep -q '"pid"'; then
        logger -t qs-keep "$cfg stopped ($how) and another instance is running; leaving it to that one"; exit 0
    fi
    if (( ran < 10 )); then quick=$((quick + 1)); else quick=0; fi
    if (( quick >= 5 )); then
        logger -t qs-keep "$cfg stopped ($how) within 10 s of starting 5 times in a row; giving up"
        notify-send -a Tide -u critical "Panels keep stopping" "$cfg won't stay running ($how). See journalctl -t qs-keep" 2>/dev/null
        exit 1
    fi
    logger -t qs-keep "$cfg stopped ($how) after ${ran}s; restarting"
    sleep $((quick + 1))
done
