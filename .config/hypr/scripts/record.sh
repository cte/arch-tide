#!/usr/bin/env bash
# Screen recording, Super+Shift+R: drag a region, or click a screen to take all of it (Esc
# cancels). Super+Shift+R again, or a click on the red dot in the bar, stops and saves it to
# ~/Videos/Recordings. gpu-screen-recorder encodes on the GPU (VA-API), so it barely loads
# the machine; its KMS helper has the capability it needs, so it asks for no password.
#   record.sh                         start (drag or click), or stop if recording
#   record.sh region|screen [secs]    from the capture bar: that target, after a countdown
#   record.sh status                  the bar's custom/recording module (JSON; Waybar signal 12)
pidfile=${XDG_RUNTIME_DIR:-/tmp}/tide-record.pid
bar() { pkill -RTMIN+12 -x waybar; }
pid=$(cat "$pidfile" 2>/dev/null)
running() { [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; }

if [ "$1" = status ]; then
    if running; then
        since=$(stat -c %Y "$pidfile")
        printf '{"text": "\xee\x8d\x85", "class": "on", "tooltip": "Recording the screen since %s\\nClick to stop and save"}\n' "$(date -d "@$since" '+%-I:%M %p')"
    else
        printf '{"text": ""}\n'
    fi
    exit 0
fi

if running; then
    kill -INT "$pid"          # gpu-screen-recorder finishes the file and exits
    exit 0
fi

target=${1:-pick} delay=${2:-0}
sleep 0.15                                  # let the capture bar get off the screen
if [ "$target" = screen ]; then
    what=(-w "$(hyprctl -j monitors | jq -r '.[] | select(.focused) | .name')")
else
    geom=$(slurp $([ "$target" = pick ] && echo -o) -f '%wx%h+%x+%y') || exit 0
    what=(-w region -region "$geom")
fi
if [ "$delay" -gt 0 ] 2>/dev/null; then
    qs -c tide ipc call capture countdown "$delay"
    sleep "$delay"; sleep 0.25
fi
dir=~/Videos/Recordings
mkdir -p "$dir"
out="$dir/Recording $(date '+%Y-%m-%d at %H.%M.%S').mp4"
gpu-screen-recorder "${what[@]}" -f 60 -c mp4 -cursor yes -o "$out" &
echo $! > "$pidfile"
bar
wait
rm -f "$pidfile"
bar
[ -s "$out" ] && exec ~/.config/hypr/scripts/saved-notify.sh "$out"
