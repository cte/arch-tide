#!/usr/bin/env python3
"""Glance's Activity list: what is using the CPU and memory, by app.

Glance runs this only while it is open. It prints one JSON line half a second after it
starts, then one every 2 seconds, and stops when Glance closes (or if it is orphaned).

Processes are grouped by app: each one counts toward its topmost ancestor below the
session (Hyprland, systemd, login), a terminal, or a shell in a terminal. So Firefox's
helper processes count as Firefox, while a build started in Ghostty counts on its own,
and so does an app another app opened (a browser started from Slack has its own windows).
Groups with the same name are merged (every Quickshell config counts as Quickshell).

  cpu   share of the whole machine (all cores) over the last interval, like Glance's CPU ring
  mem   resident memory that isn't shared (statm: resident - shared), so a library mapped by
        many processes isn't counted again for each
  hist  cpu for the last 30 samples (a minute), for the sparkline
  quit  whether Glance offers Quit: your own apps, not the session's parts or shells
"""
import json
import os
import subprocess
import sys
import time
from collections import deque

HZ = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
NCPU = os.cpu_count() or 1
ME = os.getuid()
SELF = os.getpid()

SESSION = {"systemd", "Hyprland", "login", "(sd-pam)", "sd-pam"}
TERMINALS = {"ghostty", "kitty", "foot", "alacritty", "wezterm-gui", "konsole", "xterm",
             "gnome-terminal-", "tmux: server", "zellij"}
SHELLS = {"zsh", "bash", "sh", "fish", "dash", "nu"}
INTERPRETERS = SHELLS | {"python", "python3", "node", "perl", "ruby", "lua", "deno", "bun"}
PRETTY = {"qs": "Quickshell"}
# Parts of the session: listed, but never offered Quit.
KEEP = {"Hyprland", "Quickshell", "Xwayland", "systemd", "login", "waybar", "hypridle",
        "hyprlock", "wl-paste", "awww-daemon", "hyprsunset", "ssh-agent"} | SHELLS


def read_procs():
    procs = {}
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            with open(f"/proc/{d}/stat") as f:
                s = f.read()
            with open(f"/proc/{d}/statm") as f:
                m = f.read().split()
            uid = os.stat(f"/proc/{d}").st_uid
        except OSError:
            continue                                   # gone meanwhile
        pid = int(d)
        comm = s[s.index("(") + 1:s.rindex(")")]
        f = s[s.rindex(")") + 2:].split()
        ppid = int(f[1])
        if pid == 2 or ppid == 2:
            continue                                   # kernel threads
        procs[pid] = {"comm": comm, "ppid": ppid, "uid": uid,
                      "ticks": int(f[11]) + int(f[12]),
                      "mem": max(0, int(m[1]) - int(m[2])) * PAGE}
    return procs


def program(arg0):
    """The program in argv[0]. Chromium apps rewrite their whole command line into argv[0]
    ("/opt/google/chrome/chrome https://…"), so cut it at the longest prefix that is a file
    (a path may itself contain spaces). Failing that, cut it before its first option."""
    cut = arg0
    while " " in cut and not os.path.exists(cut):
        cut = cut.rsplit(" ", 1)[0]
    return cut if os.path.exists(cut) else arg0.split(" --")[0]


def appimage(pid):
    """An AppImage's name from the file it was started from (WisprFlow.AppImage: WisprFlow)."""
    try:
        with open(f"/proc/{pid}/environ", "rb") as f:
            env = dict(e.split(b"=", 1) for e in f.read().split(b"\0") if b"=" in e)
    except OSError:
        return None
    path = env.get(b"APPIMAGE", b"").decode(errors="replace")
    name = os.path.basename(path)
    return name[:-len(".AppImage")] if name.lower().endswith(".appimage") else name or None


def proc_name(pid, comm):
    """The app's name: the program, or for an interpreter the script or module it runs."""
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            argv = [a.decode(errors="replace") for a in f.read().split(b"\0") if a]
    except OSError:
        argv = []
    if not argv:
        return PRETTY.get(comm, comm)
    exe = os.path.basename(program(argv[0]))
    base = exe.rstrip("0123456789.")
    if base in INTERPRETERS and len(argv) > 1:
        if "-m" in argv[1:-1]:
            return argv[argv.index("-m") + 1]
        for a in argv[1:]:
            if not a.startswith("-"):
                name = os.path.basename(a)
                if name == "AppRun":                   # an AppImage's launcher script
                    name = appimage(pid) or name
                return name
    return PRETTY.get(exe, exe or comm)


def windows():
    """pid -> (class, address, focus order) of its most recently focused window."""
    try:
        out = subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=2).stdout
        clients = json.loads(out)
    except (OSError, ValueError, subprocess.SubprocessError):
        return {}
    wins = {}
    for c in clients:
        w = (c.get("class") or c.get("initialClass") or "", c.get("address", ""), c.get("focusHistoryID", 1e9))
        if c.get("pid", -1) not in wins or w[2] < wins[c["pid"]][2]:
            wins[c["pid"]] = w
    return wins


def main():
    names = {}                                         # pid -> (comm, name), for app roots
    hist = {}                                          # group key -> deque of cpu
    prev, prev_at = None, None
    delay = 0.5
    while True:
        procs = read_procs()
        now = time.monotonic()
        if prev is not None:
            wins = windows()

            def boundary(pid):
                p = procs.get(pid)
                if p is None or pid == 1 or p["comm"] in SESSION or p["comm"] in TERMINALS:
                    return True
                if p["comm"] in SHELLS:                # an interactive shell, not a script
                    parent = procs.get(p["ppid"])
                    return bool(parent) and (parent["comm"] in TERMINALS or parent["comm"].startswith("sshd"))
                return False

            # An app another app started (a browser opened from Slack) is its own group: a
            # process with a window of a different class from one above it starts a group.
            own = set()
            for pid, w in wins.items():
                a = procs.get(pid, {}).get("ppid")
                while a in procs and not boundary(a):
                    if a in wins and wins[a][0] != w[0]:
                        own.add(pid)
                        break
                    a = procs[a]["ppid"]

            roots = {}

            def root_of(pid):
                chain, g = [], pid
                while g not in roots:
                    parent = procs[g]["ppid"]
                    if g in own or parent not in procs or boundary(parent):
                        roots[g] = g
                        break
                    chain.append(g)
                    g = parent
                for c in chain:
                    roots[c] = roots[g]
                return roots[g]

            span = max(1e-3, (now - prev_at) * HZ * NCPU)
            groups = {}
            for pid, p in procs.items():
                if pid == SELF:
                    continue
                r = root_of(pid)
                rp = procs[r]
                cached = names.get(r)
                if not cached or cached[0] != rp["comm"]:
                    cached = names[r] = (rp["comm"], proc_name(r, rp["comm"]))
                name = cached[1]
                mine = rp["uid"] == ME
                key = name if mine else name + "\0" + str(rp["uid"])
                g = groups.get(key)
                if g is None:
                    g = groups[key] = {"key": key, "name": name, "cls": "", "addr": "", "focus": 1e9,
                                       "count": 0, "cpu": 0.0, "mem": 0, "roots": [], "pids": [],
                                       "quit": mine and name not in KEEP, "service": False}
                g["count"] += 1
                g["cpu"] += max(0, p["ticks"] - prev.get(pid, 0)) / span * 100   # new since: all of it
                g["mem"] += p["mem"]
                g["pids"].append(pid)
                if r == pid:
                    g["roots"].append(pid)
                    parent = procs.get(p["ppid"])
                    if parent and parent["comm"] == "systemd" and p["ppid"] != 1:
                        g["service"] = True               # a user service: systemd restarts it
                w = wins.get(pid)
                if w and w[2] < g["focus"]:
                    g["cls"], g["addr"], g["focus"] = w
            for k in list(hist):
                if k not in groups:
                    del hist[k]
            for k, g in groups.items():
                h = hist.setdefault(k, deque(maxlen=30))
                h.append(round(g["cpu"], 2))
                g["hist"] = list(h)
                g["cpu"] = round(g["cpu"], 2)
                if g["service"] and not g["addr"]:
                    g["quit"] = False
                del g["focus"], g["service"]
            ordered = list(groups.values())
            shown = {g["key"]: g for g in sorted(ordered, key=lambda g: -g["cpu"])[:12]}
            shown.update({g["key"]: g for g in sorted(ordered, key=lambda g: -g["mem"])[:12]})
            for g in shown.values():
                if not g["quit"]:
                    g["pids"] = g["roots"] = []         # nothing to send signals to
            try:
                print(json.dumps({"procs": len(procs) - 1, "groups": list(shown.values())}), flush=True)
            except BrokenPipeError:
                return
            for pid in list(names):
                if pid not in procs:
                    del names[pid]
        prev = {pid: p["ticks"] for pid, p in procs.items()}
        prev_at = now
        time.sleep(delay)
        delay = 2.0
        if os.getppid() == 1:
            return                                     # Glance went away


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
