#!/usr/bin/env bash
# A screenshot with an optional delay, from the capture bar (quickshell/tide/Capture.qml):
#   capture.sh region|window|screen [seconds]
# A region or window is chosen first, then the countdown runs, then the picture is taken
# (like macOS). Saved to ~/Pictures/Screenshots, copied, announced by saved-notify.sh.
mode=$1 delay=${2:-0}
sleep 0.15                                 # let the capture bar get off the screen
mon=$(hyprctl -j monitors | jq -c '[.[] | select(.focused)][0]')
case $mode in
region) geom=$(slurp -d) || exit 0 ;;
window)                                    # click one of the windows on this workspace
    geom=$(hyprctl -j clients | jq -r --argjson ws "$(jq '.activeWorkspace.id' <<<"$mon")" \
        '.[] | select(.workspace.id == $ws and (.hidden | not) and (.pinned | not)) | "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"' | slurp -r) || exit 0 ;;
screen) ;;
*) echo "usage: capture.sh region|window|screen [seconds]" >&2; exit 2 ;;
esac
if [ "$delay" -gt 0 ] 2>/dev/null; then
    qs -c tide ipc call capture countdown "$delay"
    sleep "$delay"; sleep 0.25             # the countdown has gone by now
fi
dir=~/Pictures/Screenshots
mkdir -p "$dir"
file="$dir/Screenshot $(date '+%Y-%m-%d at %H.%M.%S').png"
if [ "$mode" = screen ]; then grim -o "$(jq -r '.name' <<<"$mon")" "$file"; else grim -g "$geom" "$file"; fi || exit 1
wl-copy --type image/png < "$file"
exec ~/.config/hypr/scripts/saved-notify.sh "$file"
