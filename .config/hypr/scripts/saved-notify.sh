#!/usr/bin/env bash
# The "saved" notification for a screenshot or screen recording, with buttons, like the
# macOS thumbnail: Open, Annotate (screenshots, in satty), Show in Files (Yazi), Delete.
#   saved-notify.sh <file>        (hyprshot runs it with -- after saving and copying)
# Returns at once; the notification waits for a click in the background.
file=$1
[ -f "$file" ] || exit 0
name=$(basename "$file")
case "$file" in
*.png|*.jpg)
    title="Screenshot saved"; body="Copied to the clipboard · $name"; icon=$file
    actions=(-A open=Open -A edit=Annotate -A show="Show in Files" -A delete=Delete) ;;
*)
    title="Recording saved"; body=$name; icon=video-x-generic
    actions=(-A open=Open -A show="Show in Files" -A delete=Delete) ;;
esac
setsid -f bash -c '
    file=$1; shift
    choice=$(notify-send "$@" --wait)
    case $choice in
    open|default) xdg-open "$file" ;;
    edit)   satty --filename "$file" --output-filename "$file" --copy-command wl-copy --early-exit --disable-notifications ;;
    show)   ghostty -e yazi "$file" ;;
    delete) gio trash "$file" ;;
    esac
' _ "$file" -a "${title%% *}" -i "$icon" "${actions[@]}" -A default=Open "$title" "$body" >/dev/null 2>&1
