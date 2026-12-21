#!/usr/bin/env python3
"""Google Calendar for Tide's agenda (agenda.py), through Google's Calendar API.

Once (README, "Google Calendar", has the steps):
  1. In Google Cloud Console: a project with the Google Calendar API turned on, and an
     OAuth client of type "Desktop app". Save its JSON as ~/.local/share/tide/google/client.json.
  2. Sign in:  ~/.config/quickshell/tide/gcal.py login   (or "Sign in" in the glance panel)

Read-only (calendar.readonly). The client and the sign-in (token.json) stay in
~/.local/share/tide/google/, outside the repo and readable by you only. Events come from
every calendar ticked in Google Calendar's sidebar, fetched at most once a minute and kept in
~/.cache/tide/google.json. Left out: events you declined, cancelled ones, and working-location
entries ("Home", "Office").

    gcal.py login      sign in, or switch accounts (Google asks which); --no-browser prints
                       the link instead of opening it
    gcal.py logout     sign out: revoke Tide's access at Google and forget the sign-in
    gcal.py account    print the signed-in account
    gcal.py            print the next two days' events, to check it works
"""
import base64
import datetime as dt
import hashlib
import http.server
import json
import os
import re
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

DIR = os.path.expanduser("~/.local/share/tide/google")
CLIENT = os.path.join(DIR, "client.json")
TOKEN = os.path.join(DIR, "token.json")
CACHE = os.path.expanduser("~/.cache/tide/google.json")
MAX_AGE = 60
SCOPE = "https://www.googleapis.com/auth/calendar.readonly"
AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"
REVOKE_URL = "https://oauth2.googleapis.com/revoke"
API = "https://www.googleapis.com/calendar/v3"

# Video calls found in a location or description, when the event has no conference attached
VIDEO = re.compile(r"https://(?:[\w-]+\.)*(?:meet\.google\.com|zoom\.us|teams\.microsoft\.com|"
                   r"teams\.live\.com|webex\.com|whereby\.com|around\.co|meet\.jit\.si)/[^\s<>\"')]+")


class SignIn(Exception):
    """The sign-in is missing, expired or revoked: run gcal.py login."""


def video_link(*texts):
    for t in texts:
        m = VIDEO.search(t or "")
        if m:
            return m.group(0).rstrip(".,;")
    return ""


def status():
    """"off" (no client.json: Google isn't set up), "signin" or "ok"."""
    if not os.path.exists(CLIENT):
        return "off"
    if not os.path.exists(TOKEN):
        return "signin"
    return "ok"


def account():
    """The signed-in account's address (its primary calendar's id), kept in token.json;
    looked up once for a sign-in made before Tide recorded it. "" if unknown."""
    try:
        with open(TOKEN, encoding="utf-8") as f:
            tok = json.load(f)
    except (FileNotFoundError, ValueError):
        return ""
    if tok.get("account"):
        return tok["account"]
    try:
        got = api("/calendars/primary", {"fields": "id"}, access_token())
        with open(TOKEN, encoding="utf-8") as f:
            tok = json.load(f)              # access_token() may have rewritten it
        tok["account"] = got.get("id", "")
        write_private(TOKEN, tok)
        return tok["account"]
    except Exception:
        return ""


def client():
    with open(CLIENT, encoding="utf-8") as f:
        c = json.load(f)
    c = c.get("installed") or c.get("web") or c
    return c["client_id"], c.get("client_secret", "")


def write_private(path, obj):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    if os.path.dirname(path) == DIR:
        os.chmod(DIR, 0o700)                # made by hand to hold client.json, perhaps open
    tmp = path + ".part"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(obj, f)
    os.replace(tmp, path)


def post(url, fields):
    req = urllib.request.Request(url, data=urllib.parse.urlencode(fields).encode(),
                                 headers={"Content-Type": "application/x-www-form-urlencoded"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        try:
            err = json.load(e)
        except Exception:
            err = {}
        if err.get("error") in ("invalid_grant", "unauthorized_client", "invalid_client"):
            raise SignIn(err.get("error_description") or err["error"])
        raise


def access_token():
    try:
        with open(TOKEN, encoding="utf-8") as f:
            tok = json.load(f)
    except FileNotFoundError:
        raise SignIn("not signed in")
    if tok.get("access_token") and tok.get("expires_at", 0) > time.time() + 60:
        return tok["access_token"]
    if not tok.get("refresh_token"):
        raise SignIn("no refresh token")
    cid, secret = client()
    got = post(TOKEN_URL, {"client_id": cid, "client_secret": secret,
                           "refresh_token": tok["refresh_token"], "grant_type": "refresh_token"})
    tok["access_token"] = got["access_token"]
    tok["expires_at"] = time.time() + int(got.get("expires_in", 3600))
    write_private(TOKEN, tok)
    return tok["access_token"]


def api(path, params, token):
    url = API + path + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code == 401:
            raise SignIn("access was revoked")
        raise


def when(v, local_midnight):
    """An event's start or end as epoch ms; a date (all-day) is local midnight."""
    if "dateTime" in v:
        return int(dt.datetime.fromisoformat(v["dateTime"]).timestamp() * 1000)
    return local_midnight(dt.date.fromisoformat(v["date"]))


def convert(item, calendar):
    """One API event as agenda.py's event, or None if it's left out."""
    if item.get("status") == "cancelled" or item.get("eventType") == "workingLocation":
        return None
    me = next((a for a in item.get("attendees", []) if a.get("self")), {})
    if me.get("responseStatus") == "declined":
        return None
    midnight = lambda d: int(dt.datetime.combine(d, dt.time()).astimezone().timestamp() * 1000)
    all_day = "date" in item.get("start", {})
    s = when(item["start"], midnight)
    e = when(item["end"], midnight) if "end" in item else s
    video = item.get("hangoutLink", "")
    for p in item.get("conferenceData", {}).get("entryPoints", []):
        if p.get("entryPointType") == "video" and p.get("uri"):
            video = video or p["uri"]
    video = video or video_link(item.get("location"), item.get("description"))
    kind = item.get("eventType", "default")
    return {"title": item.get("summary") or "Busy", "start": s, "end": e, "allDay": all_day,
            "location": item.get("location", ""), "calendar": calendar,
            "video": video, "link": item.get("htmlLink", ""),
            "tentative": me.get("responseStatus") in ("tentative", "needsAction"),
            # Something to be at: timed, marked busy, and not focus time or out of office
            "meeting": not all_day and kind == "default" and item.get("transparency") != "transparent"}


def fetch(start_ms, stop_ms):
    token = access_token()
    cals = api("/users/me/calendarList", {"minAccessRole": "reader", "maxResults": 250,
               "fields": "items(id,summary,summaryOverride,primary,selected,hidden)"}, token)
    iso = lambda ms: dt.datetime.fromtimestamp(ms / 1000, dt.timezone.utc).isoformat()
    out = []
    for c in cals.get("items", []):
        if not c.get("selected") or c.get("hidden"):
            continue
        name = "" if c.get("primary") else (c.get("summaryOverride") or c.get("summary", ""))
        page = None
        while True:
            params = {"timeMin": iso(start_ms), "timeMax": iso(stop_ms), "singleEvents": "true",
                      "orderBy": "startTime", "maxResults": 250,
                      "fields": "nextPageToken,items(status,eventType,summary,start,end,location,"
                                "description,hangoutLink,conferenceData/entryPoints,htmlLink,"
                                "transparency,attendees(self,responseStatus))"}
            if page:
                params["pageToken"] = page
            got = api("/calendars/" + urllib.parse.quote(c["id"], safe="") + "/events", params, token)
            for item in got.get("items", []):
                ev = convert(item, name)
                if ev:
                    out.append(ev)
            page = got.get("nextPageToken")
            if not page:
                break
    return out


def events(start_ms, stop_ms):
    """(events, error): from the cache when it's under a minute old and covers the range.
    A failed fetch falls back to the last copy. Raises SignIn when there's no usable sign-in."""
    try:
        with open(CACHE, encoding="utf-8") as f:
            cache = json.load(f)
    except (FileNotFoundError, ValueError):
        cache = None
    covers = cache and cache["start"] <= start_ms and cache["stop"] >= stop_ms
    if covers and time.time() - cache["fetched"] < MAX_AGE:
        return cache["events"], None
    try:
        got = fetch(start_ms, stop_ms)
    except SignIn:
        raise
    except Exception as ex:
        if covers:
            return cache["events"], None
        return [], "Google Calendar: %s" % ex
    write_private(CACHE, {"fetched": time.time(), "start": start_ms, "stop": stop_ms, "events": got})
    return got, None


# ---- sign-in -----------------------------------------------------------------------------
PAGE = """<!doctype html><meta charset=utf-8><title>Tide</title>
<body style="font:16px system-ui;background:#04161e;color:#e8f6fa;display:grid;place-items:center;height:90vh">
<p>%s</p>"""


def login(open_browser=True):
    if not os.path.exists(CLIENT):
        sys.exit("No OAuth client: save it as %s (README, \"Google Calendar\")." % CLIENT)
    cid, secret = client()
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    state = secrets.token_urlsafe(16)
    got = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            if q.get("state", [""])[0] != state:
                self.send_response(400)
                self.end_headers()
                return
            got["code"] = q.get("code", [""])[0]
            got["error"] = q.get("error", [""])[0]
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.end_headers()
            msg = "Google Calendar is connected to Tide. You can close this tab." if got["code"] \
                else "Sign-in was cancelled. You can close this tab."
            self.wfile.write((PAGE % msg).encode())

        def log_message(self, *a):
            pass

    server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    server.timeout = 300
    redirect = "http://127.0.0.1:%d" % server.server_port
    url = AUTH_URL + "?" + urllib.parse.urlencode({
        "client_id": cid, "redirect_uri": redirect, "response_type": "code", "scope": SCOPE,
        "access_type": "offline", "prompt": "select_account consent", "state": state,
        "code_challenge": challenge, "code_challenge_method": "S256"})
    print("Sign in to Google in your browser:\n  " + url, flush=True)
    if open_browser:
        subprocess.Popen(["xdg-open", url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    deadline = time.time() + 300
    while "code" not in got and time.time() < deadline:
        server.handle_request()
    server.server_close()
    if not got.get("code"):
        notify("Google Calendar wasn't connected", got.get("error") or "Sign-in timed out")
        sys.exit("Not signed in: %s" % (got.get("error") or "timed out"))
    tok = post(TOKEN_URL, {"client_id": cid, "client_secret": secret, "code": got["code"],
                           "code_verifier": verifier, "redirect_uri": redirect,
                           "grant_type": "authorization_code"})
    write_private(TOKEN, {"refresh_token": tok.get("refresh_token", ""),
                          "access_token": tok["access_token"],
                          "expires_at": time.time() + int(tok.get("expires_in", 3600))})
    who = account()
    try:
        os.remove(CACHE)
    except FileNotFoundError:
        pass
    notify("Google Calendar connected", (who + ": y" if who else "Y") + "our events show in the calendar panel and the bar.")
    print("Signed in.")


def logout():
    """Revoke Tide's access at Google (best effort: offline, it's only forgotten here), then
    delete the sign-in and the cached events."""
    try:
        with open(TOKEN, encoding="utf-8") as f:
            tok = json.load(f)
        who = tok.get("account", "")
        token = tok.get("refresh_token") or tok.get("access_token")
        if token:
            try:
                post(REVOKE_URL, {"token": token})
            except Exception:
                pass
    except (FileNotFoundError, ValueError):
        who = ""
    for p in (TOKEN, CACHE):
        try:
            os.remove(p)
        except FileNotFoundError:
            pass
    notify("Signed out of Google Calendar", who or "Tide no longer reads your calendar.")


def notify(title, body):
    subprocess.run(["notify-send", "-a", "Google Calendar", title, body],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "login":
        login(open_browser="--no-browser" not in sys.argv)
    elif cmd == "logout":
        logout()
        print("Signed out.")
    elif cmd == "account":
        print(account())
    else:
        now = int(time.time() * 1000)
        evs, err = events(now - 86400000, now + 2 * 86400000)
        for e in sorted(evs, key=lambda e: e["start"]):
            print(dt.datetime.fromtimestamp(e["start"] / 1000).strftime("%a %H:%M"), e["title"],
                  "(video)" if e["video"] else "")
        if err:
            print(err, file=sys.stderr)


if __name__ == "__main__":
    try:
        main()
    except SignIn as ex:
        sys.exit("Google Calendar isn't signed in (%s): run gcal.py login" % ex)
