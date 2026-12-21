#!/usr/bin/env python3
"""Waybar clock: "Fri Dec 18  ·  1:51 AM", date dimmer than the time.

[clock] in tide.toml: hours = 24 gives "13:51", seconds = true adds ":07", weekday = false
drops "Fri".

Waybar's own clock always pads hours and days with a zero ("01:51", "Dec 05"), so this
script writes the text instead. Runs continuously as a custom module (return-type json).
Clicking the clock opens the glance panel (quickshell/tide/Glance.qml), which has the calendar.
It also writes the text, without markup, to $XDG_RUNTIME_DIR/tide-clock.txt ("date<TAB>time"):
quickshell/tide/BarHover.qml measures it to find the clock in the bar.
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
CLOCK = {"hours": 12, "seconds": False, "weekday": True, **TIDE.get("clock", {})}

DATE_ALPHA = f"{round(A['dim'] * 100)}%"
TIME_ALPHA = "85%"
SEP = "  ·  "
PLAIN = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "tide-clock.txt")


def parts(now):
    d = f"{now:%a %b} {now.day}" if CLOCK["weekday"] else f"{now:%b} {now.day}"
    sec = f":{now:%S}" if CLOCK["seconds"] else ""
    if int(CLOCK["hours"]) == 24:
        t = f"{now:%H:%M}{sec}"
    else:
        t = f"{now.hour % 12 or 12}:{now:%M}{sec} {now:%p}"
    return d + SEP, t


def text(now):
    d, t = parts(now)
    return (f"<span alpha='{DATE_ALPHA}'>{d}</span>"
            f"<span alpha='{TIME_ALPHA}' font_features='tnum'>{t}</span>")


def main():
    last = None
    while True:
        out = json.dumps({"text": text(datetime.now())})
        if out != last:
            print(out, flush=True)
            last = out
            with open(PLAIN, "w", encoding="utf-8") as f:
                f.write("\t".join(parts(datetime.now())))
        time.sleep(1.0 - (time.time() % 1.0) + 0.01)  # wake just after the next second


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
