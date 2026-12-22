#!/usr/bin/env python3
"""Waybar: your next meeting, a ring showing how close it is, and how long until it starts.

    (ring) Design rev…  in 1h 28m  the next meeting today, or within 3 hours; the ring fills
                                   over the last hour before it
    (ring) Design rev…  in 4m      5 minutes or less: in the accent colour (class "soon")
    (ring) Design rev…  20m left   while it's on (class "on"), the ring draining as it runs,
                                   unless the next starts within 5 minutes
    (ring) Standup  tomorrow 9:30 AM   once today's are over: tomorrow's first (class
                                   "tomorrow"), dim, the ring empty

The title is cut to 12 letters; hover for the whole title and the time. The ring is a small
PNG ($XDG_RUNTIME_DIR/tide-meeting.png), shown by Waybar's image#meeting beside this text:
this script writes it and tide-meeting.txt (the image's path, or nothing to hide it).
It also writes the text, without markup, to tide-meeting-label.txt ("title<TAB>countdown", or
nothing): quickshell/tide/BarHover.qml measures it to find the clock beside it.

Hidden when nothing is coming up today or tomorrow. Meetings are timed events you haven't declined, marked busy,
that aren't focus time or out of office; all-day events don't count. The events come from
quickshell/tide/agenda.py (Google Calendar through gcal.py, and iCal calendars), read once a
minute; it caches Google for a minute, so this and the glance panel share one fetch.

Click: the agenda panel (glance.sh meeting), with a Join button while the call is on or about to
start (quickshell/tide/Glance.qml), which opens it through this script.

Two alerts before each meeting (quickshell/tide/Notifications.qml), both with a Join button
when there's a call, and opening the calendar panel when clicked; both come through Do not
disturb (Calendar is one of its allowed apps):
    5 minutes before   a heads-up: a soft chime, and the card leaves after 20 s
    1 minute before    critical, so it stays until dismissed, with the warning sound. Waking
                       from sleep up to 5 minutes late still alerts ("Started 2 min ago").
Each alert comes once per meeting, even with a bar (and so this script) on each monitor:
tide-meeting-alerted.json, under a lock.
    meeting.py              run continuously as a custom module (return-type json)
    meeting.py open URL     open a link and bring it into view (Zoom links in the Zoom app)
"""
import fcntl
import html
import json
import math
import os
import struct
import subprocess
import sys
import threading
import time
import zlib
from datetime import datetime, timedelta
from urllib.parse import parse_qs, urlsplit

import textwidth

AGENDA = os.path.expanduser("~/.config/quickshell/tide/agenda.py")
LOOKAHEAD = 3 * 3600_000
SOON = 5 * 60_000
REFRESH = 60

with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
    TIDE = json.load(f)
H24 = int(TIDE.get("clock", {}).get("hours", 12)) == 24
DIM = f"{round(TIDE['alpha']['dim'] * 100)}%"
COLOR = TIDE["color"]
RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
RING_PNG = os.path.join(RUN, "tide-meeting.png")
RING_TXT = os.path.join(RUN, "tide-meeting.txt")
LABEL_TXT = os.path.join(RUN, "tide-meeting-label.txt")
RING_PX = 32                    # drawn at 2x: Waybar shows it 16 px wide ("size": 16)
FILL_OVER = 60 * 60_000         # the ring fills over the last hour before a meeting
TITLE_MAX = 12
HEADS_UP = 5 * 60_000           # the heads-up, 5 minutes before the start
ALERT_BEFORE = 60_000           # the alert, a minute before the start
ALERT_LATE = 5 * 60_000         # ...or this late, after a sleep
ALERTED = os.path.join(RUN, "tide-meeting-alerted.json")
GLANCE = os.path.expanduser("~/.config/waybar/scripts/glance.sh")


def load():
    try:
        out = subprocess.run([AGENDA], capture_output=True, text=True, timeout=90).stdout
        return json.loads(out).get("events", [])
    except Exception:
        return None


def pick(events, now):
    """(event, "next" | "soon" | "on" | "tomorrow"), or (None, "")."""
    meetings = sorted((e for e in events if e.get("meeting")), key=lambda e: e["start"])
    on = [e for e in meetings if e["start"] <= now < e["end"]]
    nxt = next((e for e in meetings if e["start"] > now), None)
    midnight = datetime.combine(datetime.now().date() + timedelta(days=1), datetime.min.time())
    if nxt and (nxt["start"] - now <= SOON or not on) and \
            (nxt["start"] < midnight.timestamp() * 1000 or nxt["start"] - now <= LOOKAHEAD):
        return nxt, "soon" if nxt["start"] - now <= SOON else "next"
    if on:
        return on[-1], "on"
    if nxt and nxt["start"] < (midnight + timedelta(days=1)).timestamp() * 1000:
        return nxt, "tomorrow"     # nothing left today, so this is tomorrow's first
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


def rgb(hexcolor):
    h = hexcolor.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def png(path, w, h, rows):
    """Write RGBA rows (bytes per row) as a PNG, atomically."""
    raw = b"".join(b"\x00" + row for row in rows)
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    with open(path + ".part", "wb") as f:
        f.write(data)
    os.replace(path + ".part", path)


def ring(frac, color, alpha):
    """A ring filled clockwise from the top to frac, over a faint track of the same colour."""
    n, r, half, ss = RING_PX, RING_PX * 0.36, RING_PX * 0.055, 4
    c = n / 2
    rows = []
    for y in range(n):
        row = bytearray()
        for x in range(n):
            track = arc = 0
            for sy in range(ss):
                for sx in range(ss):
                    dx, dy = x + (sx + 0.5) / ss - c, y + (sy + 0.5) / ss - c
                    if abs(math.hypot(dx, dy) - r) <= half:
                        if math.atan2(dx, -dy) % (2 * math.pi) <= frac * 2 * math.pi:
                            arc += 1
                        else:
                            track += 1
            cover = (arc + track * 0.28) * alpha / (ss * ss)
            row += bytes(color) + bytes([round(255 * min(1, cover))])
        rows.append(bytes(row))
    png(RING_PNG, n, n, rows)


shown = ()
labelled = None


def show_label(label):
    """Write the plain text ("title<TAB>when<TAB>width", the width from textwidth.py) for
    BarHover.qml, only when it changes."""
    global labelled
    if label != labelled:
        labelled = label
        with open(LABEL_TXT, "w", encoding="utf-8") as f:
            f.write(label)


def show_ring(state):
    """Draw the ring for (frac, mode), or hide it with None; only when that changes."""
    global shown
    if state == shown:
        return
    shown = state
    if state:
        frac, mode = state
        color = rgb(COLOR["accent"] if mode == "soon" else COLOR["fg"] if mode == "on" else COLOR["muted"])
        ring(frac, color, 1.0 if mode != "next" else TIDE["alpha"]["dim"])
    with open(RING_TXT + ".part", "w") as f:
        f.write(RING_PNG if state else "")
    os.replace(RING_TXT + ".part", RING_TXT)


def render(events, now):
    e, mode = pick(events, now)
    if not e:
        show_ring(None)
        show_label("")
        return {"text": ""}
    if mode == "on":
        frac = (e["end"] - now) / max(1, e["end"] - e["start"])
    else:
        frac = 1 - (e["start"] - now) / FILL_OVER
    show_ring((round(max(0.0, min(1.0, frac)) * 48) / 48, "next" if mode == "tomorrow" else mode))
    t = e["title"].strip()
    title = t if len(t) <= TITLE_MAX else t[:TITLE_MAX - 1].rstrip() + "…"
    when = (f"{dur(e['end'] - now)} left" if mode == "on" else
            f"tomorrow {clock(e['start'])}" if mode == "tomorrow" else f"in {dur(e['start'] - now)}")
    text = f"{html.escape(title)}<span alpha='{DIM}' font_features='tnum'>  {when}</span>"
    w = textwidth.width(text)
    show_label(f"{title}\t{when}" + (f"\t{w}" if w else ""))
    tip = f"{e['title']}\n{'Tomorrow, ' if mode == 'tomorrow' else ''}{clock(e['start'])} – {clock(e['end'])}"
    if e.get("location") and not e["location"].startswith("http"):
        tip += f"\n{e['location']}"
    tip += f"\nClick to see your day and join on {call_name(e['video'])}" if e.get("video") else "\nClick to see your day"
    return {"text": text, "tooltip": html.escape(tip), "class": mode}


def zoom_app(url):
    """A Zoom meeting link as zoommtg://, for the Zoom app, if it's installed; else None."""
    u = urlsplit(url)
    parts = u.path.strip("/").split("/")
    if not u.hostname or not u.hostname.endswith("zoom.us") or len(parts) != 2 or parts[0] != "j":
        return None
    if not handler("x-scheme-handler/zoommtg"):
        return None
    q = f"action=join&confno={parts[1]}"
    pwd = parse_qs(u.query).get("pwd")
    return f"zoommtg://zoom.us/join?{q}&pwd={pwd[0]}" if pwd else f"zoommtg://zoom.us/join?{q}"


def handler(mime):
    r = subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True)
    return r.stdout.strip()


def browser_class():
    """The window class of the default browser (StartupWMClass, else the .desktop name)."""
    desktop = handler("x-scheme-handler/https")
    for d in (os.path.expanduser("~/.local/share/applications"), "/usr/share/applications"):
        path = os.path.join(d, desktop)
        if desktop and os.path.exists(path):
            with open(path, encoding="utf-8", errors="replace") as f:
                for line in f:
                    if line.startswith("StartupWMClass="):
                        return line.split("=", 1)[1].strip().lower()
            break
    return desktop.removesuffix(".desktop").lower()


def show_browser(cls, before):
    """The browser opens the link in its last window, maybe on another workspace: go there,
    as macOS does. Waits up to 4 s for that window's title to change (the call's page)."""
    for _ in range(20):
        time.sleep(0.2)
        try:
            wins = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True).stdout)
        except ValueError:
            return
        ours = sorted((w for w in wins if w.get("class", "").lower() == cls), key=lambda w: w["focusHistoryID"])
        changed = [w for w in ours if before.get(w["address"]) != w["title"]]
        if changed or (ours and _ == 19):
            w = (changed or ours)[0]
            subprocess.run(["hyprctl", "dispatch", f'hl.dsp.focus({{ window = "address:{w["address"]}" }})'],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return


def open_link(url):
    """Open a link and bring it into view: Zoom meetings in the Zoom app when it's installed,
    anything else in the browser, switching to the browser's window if it was elsewhere.
    This is `meeting.py open URL`, which the calendar panel uses for its links."""
    app = zoom_app(url)
    if app:
        subprocess.Popen(["xdg-open", app], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return
    cls = browser_class()
    try:
        wins = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True).stdout)
    except ValueError:
        wins = []
    before = {w["address"]: w["title"] for w in wins if w.get("class", "").lower() == cls}
    subprocess.Popen(["xdg-open", url], start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if before:                      # a new browser window opens where you are anyway
        show_browser(cls, before)


def first_alert(e, stage):
    """True once per meeting and stage across this script's copies (one per bar): it claims
    them in tide-meeting-alerted.json under a lock."""
    key = f"{e['start']}|{e['title']}"
    if stage == "soon":
        key = "soon|" + key
    with open(ALERTED, "a+", encoding="utf-8") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        f.seek(0)
        try:
            seen = json.loads(f.read() or "{}")
        except ValueError:
            seen = {}
        if key in seen:
            return False
        cutoff = time.time() * 1000 - 86_400_000
        seen = {k: v for k, v in seen.items() if v > cutoff}
        seen[key] = e["start"]
        f.seek(0); f.truncate(); f.write(json.dumps(seen))
        return True


def alert_text(e, now):
    left = e["start"] - now
    if left > 30_000:
        when = f"Starts in {math.ceil(left / 60_000)} min"
    elif left > -60_000:
        when = "Starting now"
    else:
        when = f"Started {math.floor(-left / 60_000)} min ago"
    body = f"{when}  ·  {clock(e['start'])} – {clock(e['end'])}"
    # one line: the card shows the body on one
    if e.get("video") and call_name(e["video"]) != "the call":
        body += f"  ·  {call_name(e['video'])}"
    elif not e.get("video") and e.get("location"):
        body += f"  ·  {e['location']}"
    return body


def alert(e, now, stage):
    """Show the alert, and act on its buttons. notify-send waits for the answer, so this runs
    on a thread of its own."""
    cmd = ["notify-send", "--app-name=Calendar", "--icon=x-office-calendar",
           "--wait", "--action=default=Open"]
    if stage == "soon":
        cmd += ["--urgency=normal", "--expire-time=20000",
                "--hint=string:sound-name:message-new-instant"]
    else:
        cmd += ["--urgency=critical"]
    if e.get("video"):
        name = call_name(e["video"])
        cmd.append("--action=join=" + ("Join" if name == "the call" else f"Join on {name}"))
    cmd += [e["title"].strip() or "Meeting", alert_text(e, now)]
    try:
        out = subprocess.run(cmd, capture_output=True, text=True).stdout.strip()
    except OSError:
        return
    if out == "join":
        open_link(e["video"])
    elif out == "default":
        subprocess.Popen([GLANCE, "meeting"], start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def alert_stage(e, now):
    """Which alert is due for this meeting now, if any. Past the minute mark only the main
    alert is due, so waking from sleep late doesn't show both."""
    if not e.get("meeting"):
        return None
    if e["start"] - ALERT_BEFORE <= now < e["start"] + ALERT_LATE:
        return "start"
    if e["start"] - HEADS_UP <= now < e["start"] - ALERT_BEFORE:
        return "soon"
    return None


def check_alerts(events, now):
    for e in events:
        stage = alert_stage(e, now)
        if stage and first_alert(e, stage):
            threading.Thread(target=alert, args=(e, now, stage), daemon=True).start()


def main():
    events, loaded, last = [], 0.0, None
    while True:
        if time.time() - loaded >= REFRESH:
            got = load()
            if got is not None:
                events = got
            loaded = time.time()
        now = time.time() * 1000
        check_alerts(events, now)
        out = json.dumps(render(events, now))
        if out != last:
            print(out, flush=True)
            last = out
        time.sleep(5)


if __name__ == "__main__":
    try:
        if sys.argv[1:2] == ["open"] and len(sys.argv) == 3:
            open_link(sys.argv[2])
        else:
            main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
