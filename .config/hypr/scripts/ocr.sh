#!/usr/bin/env bash
# Copy the text in a part of the screen (like macOS Live Text / Windows Text Extractor),
# Super+Shift+T: drag over it, and the text is on the clipboard. Tesseract, English.
geom=$(slurp) || exit 0
text=$(grim -g "$geom" -t png - | tesseract stdin stdout -l eng 2>/dev/null | sed -e 's/[[:space:]]*$//' | cat -s)
if [ -z "${text//[[:space:]]/}" ]; then
    notify-send -a "Copy text" -i edit-copy "No text found" "Try a larger area, or zoom in first"
    exit 0
fi
printf '%s' "$text" | wl-copy
notify-send -a "Copy text" -i edit-copy "Text copied" "$(printf '%s' "$text" | head -c 160)"
