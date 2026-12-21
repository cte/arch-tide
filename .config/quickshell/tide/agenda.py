#!/usr/bin/env python3
"""Events for the glance panel's Today list and the bar's meeting countdown
(waybar/scripts/meeting.py): from Google Calendar's API (gcal.py, once set up) and from
iCal calendars.

iCal calendars are listed in ~/.local/share/tide/calendars, outside the repo, since a calendar's
iCal link is a secret. One per line: an https:// (or webcal://) link, or a path to an .ics
file; a name after the link is optional. Lines starting with # are skipped.

    # Google Calendar: Settings > your calendar > "Secret address in iCal format"
    https://calendar.google.com/calendar/ical/.../basic.ics  Work
    ~/Documents/holidays.ics

Links are fetched at most every 15 minutes (cached in ~/.cache/tide/calendars/); a failed
fetch keeps the last copy. Prints JSON, from the start of today through the next 35 days,
soonest first, events already over today included:
    { configured, google: "off" | "signin" | "ok", account (the Google address signed in),
      events: [{ title, start, end (ms), allDay, location, calendar,
                 video (a call's link), link (the event in Google Calendar),
                 tentative (not accepted yet), meeting (timed and busy) }],
      errors: [...] }
"""
import datetime as dt
import hashlib
import json
import os
import sys
import time
import urllib.request

import gcal

LIST = os.path.expanduser("~/.local/share/tide/calendars")
CACHE = os.path.expanduser("~/.cache/tide/calendars")
MAX_AGE = 15 * 60
DAYS = 35


def sources():
    try:
        with open(LIST, encoding="utf-8") as f:
            lines = [l.strip() for l in f]
    except FileNotFoundError:
        return None
    out = []
    for line in lines:
        if not line or line.startswith("#"):
            continue
        where, _, name = line.partition(" ")
        out.append((where, name.strip()))
    return out


def read(where):
    """The calendar's text: a local file, or a link through the cache."""
    if not where.startswith(("http://", "https://", "webcal://")):
        with open(os.path.expanduser(where), "rb") as f:
            return f.read()
    url = "https://" + where[len("webcal://"):] if where.startswith("webcal://") else where
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, hashlib.sha1(url.encode()).hexdigest() + ".ics")
    fresh = os.path.exists(path) and time.time() - os.path.getmtime(path) < MAX_AGE
    if not fresh:
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "tide-agenda"})
            with urllib.request.urlopen(req, timeout=20) as r:
                data = r.read()
            with open(path + ".part", "wb") as f:
                f.write(data)
            os.replace(path + ".part", path)
        except Exception:
            if not os.path.exists(path):
                raise
    with open(path, "rb") as f:
        return f.read()


def ms(value, end=False):
    """A DTSTART/DTEND value as epoch ms; a date (all-day) is local midnight."""
    if isinstance(value, dt.datetime):
        if value.tzinfo is None:
            value = value.astimezone()          # floating time: this machine's zone
        return int(value.timestamp() * 1000)
    return int(dt.datetime.combine(value, dt.time()).astimezone().timestamp() * 1000)


def main():
    src = sources() or []
    google = gcal.status()
    if not src and google == "off":
        print(json.dumps({"configured": False, "google": google, "events": [], "errors": []}))
        return

    # Whole days, so the Google cache covers the same range for every caller all day
    start = dt.datetime.combine(dt.date.today(), dt.time()).astimezone()
    stop = start + dt.timedelta(days=DAYS + 1)
    start_ms = int(start.timestamp() * 1000)
    events, errors = [], []
    if google != "off":
        try:
            got, err = gcal.events(start_ms, int(stop.timestamp() * 1000))
            events += got
            if err:
                errors.append(err)
        except gcal.SignIn:
            google = "signin"
    if src:
        import icalendar
        import recurring_ical_events
    for where, name in src:
        try:
            cal = icalendar.Calendar.from_ical(read(where))
            label = name or str(cal.get("X-WR-CALNAME", "")) or os.path.basename(where)
            for ev in recurring_ical_events.of(cal).between(start, stop):
                if str(ev.get("STATUS", "")).upper() == "CANCELLED":
                    continue
                s = ev.decoded("DTSTART")
                e = ev.decoded("DTEND") if "DTEND" in ev else None
                all_day = not isinstance(s, dt.datetime)
                s_ms = ms(s)
                e_ms = ms(e) if e is not None else s_ms + (86400000 if all_day else 0)
                if e_ms <= start_ms:
                    continue                    # over before today
                loc = str(ev.get("LOCATION", ""))
                events.append({"title": str(ev.get("SUMMARY", "")) or "Busy",
                               "start": s_ms, "end": e_ms, "allDay": all_day,
                               "location": loc, "calendar": label,
                               "video": gcal.video_link(loc, str(ev.get("DESCRIPTION", ""))),
                               "link": "", "tentative": False,
                               "meeting": not all_day and str(ev.get("TRANSP", "")).upper() != "TRANSPARENT"})
        except Exception as ex:
            errors.append("%s: %s" % (name or os.path.basename(where.split("?")[0]), ex))
    events.sort(key=lambda e: (e["start"], not e["allDay"]))
    who = gcal.account() if google == "ok" else ""
    print(json.dumps({"configured": True, "google": google, "account": who, "events": events[:400], "errors": errors}))


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        sys.exit(0)
