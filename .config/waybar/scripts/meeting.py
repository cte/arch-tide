#!/usr/bin/env python3
"""Waybar: your next meeting and how long until it starts, beside the clock.

    Design review  ·  in 12m        the next meeting today, or within 3 hours
    Design review  ·  in 4m         5 minutes or less: in the accent colour (class "soon")
    Design review  ·  20m left      while it's on (class "on"), unless the next starts within 5

Hidden when nothing is coming up. Meetings are timed events you haven't declined, marked busy,
that aren't focus time or out of office; all-day events don't count. The events come from
quickshell/tide/agenda.py (Google Calendar through gcal.py, and iCal calendars), read once a
minute; it caches Google for a minute, so this and the glance panel share one fetch.

Click: join the call (Google Meet, Zoom, Teams...) or, without one, open the glance panel
and its Today list. Right-click: the glance panel.
    meeting.py          run continuously as a custom module (return-type json)
    meeting.py join     the click
"""
import html
import json
import math
import os
import subprocess
import sys
import time
from datetime import datetime, timedelta

AGENDA = os.path.expanduser("~/.config/quickshell/tide/agenda.py")
GLANCE = os.path.expanduser("~/.config/waybar/scripts/glance.sh")
LOOKAHEAD = 3 * 3600_000
SOON = 5 * 60_000
REFRESH = 60

with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
    TIDE = json.load(f)
H24 = int(TIDE.get("clock", {}).get("hours", 12)) == 24
DIM = f"{round(TIDE['alpha']['dim'] * 100)}%"
ICON = {"video": "", "calendar": ""}     # Lucide: video, calendar-clock


def load():
    try:
        out = subprocess.run([AGENDA], capture_output=True, text=True, timeout=90).stdout
        return json.loads(out).get("events", [])
    except Exception:
        return None


def pick(events, now):
    """(event, "next" | "soon" | "on"), or (None, "")."""
    meetings = sorted((e for e in events if e.get("meeting")), key=lambda e: e["start"])
    on = [e for e in meetings if e["start"] <= now < e["end"]]
    nxt = next((e for e in meetings if e["start"] > now), None)
    midnight = datetime.combine(datetime.now().date() + timedelta(days=1), datetime.min.time())
    if nxt and (nxt["start"] - now <= SOON or not on) and \
            (nxt["start"] < midnight.timestamp() * 1000 or nxt["start"] - now <= LOOKAHEAD):
        return nxt, "soon" if nxt["start"] - now <= SOON else "next"
    if on:
        return on[-1], "on"
    return None, ""


def dur(ms):
    m = max(1, math.ceil(ms / 60_000))
    if m < 60:
        return f"{m}m"
    h, m = divmod(m, 60)
    return f"{h}h {m}m" if m else f"{h}h"


def clock(ms):
    d = datetime.fromtimestamp(ms / 1000)
    return f"{d:%H:%M}" if H24 else f"{d.hour % 12 or 12}:{d:%M} {d:%p}"


def call_name(url):
    for key, name in (("meet.google", "Google Meet"), ("zoom.us", "Zoom"), ("teams.", "Teams"),
                      ("webex", "Webex")):
        if key in url:
            return name
    return "the call"


def render(events, now):
    e, mode = pick(events, now)
    if not e:
        return {"text": ""}
    title = e["title"] if len(e["title"]) <= 28 else e["title"][:27].rstrip() + "…"
    when = f"{dur(e['end'] - now)} left" if mode == "on" else f"in {dur(e['start'] - now)}"
    icon = ICON["video" if e.get("video") else "calendar"]
    # Only the icon in Lucide: it has blank glyphs for some letters, so text can't fall back
    text = (f"<span font_family='lucide'>{icon}</span>  {html.escape(title)}"
            f"<span alpha='{DIM}' font_features='tnum'>  ·  {when}</span>")
    tip = f"{e['title']}\n{clock(e['start'])} – {clock(e['end'])}"
    if e.get("location") and not e["location"].startswith("http"):
        tip += f"\n{e['location']}"
    tip += f"\nClick to join on {call_name(e['video'])}" if e.get("video") else "\nClick to see your day"
    return {"text": text, "tooltip": html.escape(tip), "class": mode}


def join():
    events = load() or []
    e, _ = pick(events, time.time() * 1000)
    if e and e.get("video"):
        subprocess.Popen(["xdg-open", e["video"]], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.Popen([GLANCE], start_new_session=True)


def main():
    events, loaded, last = [], 0.0, None
    while True:
        if time.time() - loaded >= REFRESH:
            got = load()
            if got is not None:
                events = got
            loaded = time.time()
        out = json.dumps(render(events, time.time() * 1000))
        if out != last:
            print(out, flush=True)
            last = out
        time.sleep(5)


if __name__ == "__main__":
    try:
        join() if sys.argv[1:] == ["join"] else main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
