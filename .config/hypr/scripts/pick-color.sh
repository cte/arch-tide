#!/usr/bin/env bash
# Colour picker (Super+Shift+X, or "pick a colour" in the launcher): click anywhere on the
# screen (Esc cancels). The hex value is copied, and the notification shows a swatch with its
# rgb() too.
hex=$(hyprpicker -f hex -b -q 2>/dev/null | tail -n 1)
[[ $hex =~ ^#[0-9A-Fa-f]{6}$ ]] || exit 0
printf '%s' "$hex" | wl-copy
swatch="${XDG_RUNTIME_DIR:-/tmp}/tide-swatch-${hex#\#}.png"   # one file per colour: images are cached
[ -s "$swatch" ] || magick -size 96x96 "xc:$hex" "$swatch"
rgb=$(printf 'rgb(%d, %d, %d)' "0x${hex:1:2}" "0x${hex:3:2}" "0x${hex:5:2}")
notify-send -a "Colour picker" -i "$swatch" -h string:x-canonical-private-synchronous:colour "$hex copied" "$rgb"
