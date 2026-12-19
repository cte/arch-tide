#!/usr/bin/env python3
"""Waybar clock: "Fri Dec 18  ·  1:51 AM", date dimmer than the time, with a calendar tooltip.

Waybar's own clock always pads hours and days with a zero ("01:51", "Dec 05"), so this
script writes the text instead. Runs continuously as a custom module (return-type json).

Signals (sent by the module's scroll actions):
  SIGRTMIN+1   calendar: previous month
  SIGRTMIN+2   calendar: next month
The calendar returns to this month after a minute without scrolling.
"""
import calendar
import json
import os
import signal
import sys
import threading
import time
from datetime import date, datetime

# Colours and fonts from Tide's tokens (~/.config/tide/tide.toml -> gen/tide.json)
with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
    TIDE = json.load(f)
C, A = TIDE["color"], TIDE["alpha"]
pct = lambda a: f"{round(a * 100)}%"

DATE_ALPHA = pct(A["dim"])
TIME_ALPHA = "85%"
SEP = "  ·  "

# Calendar tooltip
CAL_FONT = f"font_family='{TIDE['font']['mono']}' size='11pt'"
MONTH = f"<span color='{C['accent']}'><b>{{}}</b></span>"
WEEKDAY = f"<span color='{C['muted']}' alpha='{pct(A['dim'])}'>{{}}</span>"
DAY = f"<span color='{C['fg']}' alpha='85%'>{{}}</span>"
TODAY = f"<span color='{C['accent']}'><b>{{}}</b></span>"
RESET_AFTER = 60  # seconds without scrolling before the calendar returns to this month

month_shift = 0
last_scroll = 0.0
wake = threading.Event()


def on_signal(signum, _frame):
    global month_shift, last_scroll
    month_shift += -1 if signum == signal.SIGRTMIN + 1 else 1
    last_scroll = time.monotonic()
    wake.set()


def text(now):
    d = f"{now:%a %b} {now.day}"
    t = f"{now.hour % 12 or 12}:{now:%M %p}"
    return (f"<span alpha='{DATE_ALPHA}'>{d}{SEP}</span>"
            f"<span alpha='{TIME_ALPHA}' font_features='tnum'>{t}</span>")


def month_calendar(today, shift):
    m = today.month - 1 + shift
    year, month = today.year + m // 12, m % 12 + 1
    cal = calendar.Calendar(firstweekday=6)  # weeks start on Sunday (en_US)
    width = 20
    lines = [MONTH.format(f"{calendar.month_name[month]} {year}".center(width).rstrip())]
    lines.append(WEEKDAY.format(" ".join(calendar.day_abbr[(6 + i) % 7][:2] for i in range(7))))
    for week in cal.monthdatescalendar(year, month):
        cells = []
        for d in week:
            if d.month != month:
                cells.append("  ")
            elif d == today:
                cells.append(TODAY.format(f"{d.day:2}"))
            else:
                cells.append(DAY.format(f"{d.day:2}"))
        lines.append(" ".join(cells).rstrip())
    return f"<span {CAL_FONT}>" + "\n".join(lines) + "</span>"


def main():
    global month_shift
    signal.signal(signal.SIGRTMIN + 1, on_signal)
    signal.signal(signal.SIGRTMIN + 2, on_signal)
    last = None
    while True:
        if month_shift and time.monotonic() - last_scroll > RESET_AFTER:
            month_shift = 0
        now = datetime.now()
        out = json.dumps({
            "text": text(now),
            "tooltip": month_calendar(now.date(), month_shift),
        })
        if out != last:
            print(out, flush=True)
            last = out
        wake.wait(1.0 - (time.time() % 1.0) + 0.01)  # wake just after the next second
        wake.clear()


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
