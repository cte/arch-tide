#!/usr/bin/env python3
"""Waybar clock: "Fri Dec 18  ·  1:51 AM", date dimmer than the time.

Waybar's own clock always pads hours and days with a zero ("01:51", "Dec 05"), so this
script writes the text instead. Runs continuously as a custom module (return-type json).
Clicking the clock opens the glance panel (quickshell/tide/Glance.qml), which has the calendar.
"""
import json
import os
import sys
import time
from datetime import datetime

# Colours from Tide's tokens (~/.config/tide/tide.toml -> gen/tide.json)
with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
    TIDE = json.load(f)
A = TIDE["alpha"]

DATE_ALPHA = f"{round(A['dim'] * 100)}%"
TIME_ALPHA = "85%"
SEP = "  ·  "


def text(now):
    d = f"{now:%a %b} {now.day}"
    t = f"{now.hour % 12 or 12}:{now:%M %p}"
    return (f"<span alpha='{DATE_ALPHA}'>{d}{SEP}</span>"
            f"<span alpha='{TIME_ALPHA}' font_features='tnum'>{t}</span>")


def main():
    last = None
    while True:
        out = json.dumps({"text": text(datetime.now())})
        if out != last:
            print(out, flush=True)
            last = out
        time.sleep(1.0 - (time.time() % 1.0) + 0.01)  # wake just after the next second


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
