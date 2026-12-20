#!/bin/sh
# hypridle's dim step: down to an eighth of the current backlight (about 60% as bright to
# the eye, since the brightness keys use brightnessctl's -e4 curve), but not below 200 of
# 65535 unless it already was. "idle-dim.sh restore" puts the saved level back.
[ "$1" = restore ] && exec brightnessctl -q -c backlight -r
b=$(brightnessctl -c backlight g) || exit 0
t=$((b / 8))
[ "$t" -lt 200 ] && t=$((b < 200 ? b : 200))
exec brightnessctl -q -c backlight -s set "$t"
