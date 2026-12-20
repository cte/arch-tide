#!/usr/bin/env python3
"""Glance's Activity list: the processes using the most CPU and memory, measured like btop.

Glance runs this only while it is open. It prints one JSON line half a second after it
starts, then one every 2 seconds (btop's default), and stops when Glance closes (or if it is
orphaned).

Each row is one process, measured as btop measures it by default:
  name  the process's own name (/proc/pid/comm), as btop's Program column
  cpu   share of the whole machine: its CPU time against the time every core had
        (/proc/stat), so 100 % is all cores busy (btop's proc_per_core off). Averaged over
        the last SMOOTH samples, so the order holds still unless usage really changes
  mem   resident memory, libraries shared with other processes included (btop's Mem)
  avg   average CPU since the process started (share of one core), to order the idle ones
  hist  cpu for each of the last 30 samples (a minute, not averaged), for the sparkline
  quit  whether Glance offers Quit: your own processes, not the session's parts or shells

Each row also says which app the process belongs to (app, cls, addr: its window), for the
icon and for switching to the app. A process belongs to its topmost ancestor below the
session (Hyprland, systemd, login), a terminal, or a shell in a terminal, so Chrome's
helpers belong to Chrome and a build started in Ghostty belongs to itself; an app another
app opened (a browser started from Slack) belongs to itself too, since it has its own windows.
"""
import json
import os
import subprocess
import sys
import time
from collections import deque

HZ = os.sysconf("SC_CLK_TCK")
PAGE = os.sysconf("SC_PAGE_SIZE")
ME = os.getuid()
SELF = os.getpid()
SHOW = 12                                              # rows sent for each sort
SMOOTH = 3                                             # samples the cpu column averages (6 s)

SESSION = {"systemd", "Hyprland", "login", "(sd-pam)", "sd-pam", "kthreadd"}
TERMINALS = {"ghostty", "kitty", "foot", "alacritty", "wezterm-gui", "konsole", "xterm",
             "gnome-terminal-", "tmux: server", "zellij"}
SHELLS = {"zsh", "bash", "sh", "fish", "dash", "nu"}
INTERPRETERS = SHELLS | {"python", "python3", "node", "perl", "ruby", "lua", "deno", "bun"}
PRETTY = {"qs": "Quickshell"}
# Parts of the session: listed, but never offered Quit (app names and process names).
KEEP = {"Hyprland", "Quickshell", "qs", "Xwayland", "systemd", "login", "waybar", "hypridle",
        "hyprlock", "wl-paste", "awww-daemon", "hyprsunset", "ssh-agent"} | SHELLS


def cpu_total():
    """Jiffies every core has had since boot: the first 8 fields of /proc/stat's cpu line."""
    with open("/proc/stat") as f:
        return sum(int(x) for x in f.readline().split()[1:9])


def read_procs():
    procs = {}
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            with open(f"/proc/{d}/stat") as f:
                s = f.read()
            uid = os.stat(f"/proc/{d}").st_uid
        except OSError:
            continue                                   # gone meanwhile
        comm = s[s.index("(") + 1:s.rindex(")")]
        f = s[s.rindex(")") + 2:].split()              # f[0] is field 3 of stat(5)
        procs[int(d)] = {"comm": comm, "ppid": int(f[1]), "uid": uid,
                         "ticks": int(f[11]) + int(f[12]),         # utime + stime
                         "start": int(f[19]),                      # starttime
                         "mem": int(f[21]) * PAGE}                 # rss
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



def apps(procs, wins):
    """pid -> its app: {name, cls, addr, quit}, by ancestry (see the top of this file)."""
    def boundary(pid):
        p = procs.get(pid)
        if p is None or pid in (1, 2) or p["comm"] in SESSION or p["comm"] in TERMINALS:
            return True
        if p["comm"] in SHELLS:                        # an interactive shell, not a script
            parent = procs.get(p["ppid"])
            return bool(parent) and (parent["comm"] in TERMINALS or parent["comm"].startswith("sshd"))
        return False

    # A process with a window of a different class from one above it starts its own app.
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

    found = {}                                         # root -> app
    of = {}
    for pid in procs:
        r = root_of(pid)
        a = found.get(r)
        if a is None:
            rp = procs[r]
            name = proc_name(r, rp["comm"])
            parent = procs.get(rp["ppid"])
            service = bool(parent) and parent["comm"] == "systemd" and rp["ppid"] != 1
            a = found[r] = {"name": name, "cls": "", "addr": "", "focus": 1e9,
                            "service": service, "quit": rp["uid"] == ME and name not in KEEP}
        of[pid] = a
        w = wins.get(pid)
        if w and w[2] < a["focus"]:
            a["cls"], a["addr"], a["focus"] = w
    for a in found.values():
        if a["service"] and not a["addr"]:
            a["quit"] = False                          # a user service: systemd restarts it
    return of


def main():
    hist = {}                                          # (pid, start) -> deque of cpu
    prev, prev_total = None, 0
    delay = 0.5
    while True:
        procs = read_procs()
        total = cpu_total()
        if prev is not None:
            with open("/proc/uptime") as f:
                age = float(f.read().split()[0]) * HZ
            span = max(1, total - prev_total)
            app = apps(procs, windows())
            rows = []
            for pid, p in procs.items():
                if pid == SELF:
                    continue
                key = f"{pid}:{p['start']}"
                before = prev.get(key, 0)                  # started since: all of its time
                cpu = round(1000 * max(0, p["ticks"] - before) / span) / 10
                a = app[pid]
                h = hist.setdefault(key, deque(maxlen=30))
                h.append(cpu)
                recent = list(h)[-SMOOTH:]
                rows.append({"key": key, "pid": pid, "name": p["comm"],
                             "cpu": round(sum(recent) / len(recent), 1), "mem": p["mem"],
                             "avg": round(p["ticks"] / max(1.0, age - p["start"]), 4),
                             "app": a["name"], "cls": a["cls"], "addr": a["addr"],
                             "quit": a["quit"] and p["uid"] == ME and p["comm"] not in KEEP,
                             "hist": h})
            live = {r["key"] for r in rows}
            for k in [k for k in hist if k not in live]:
                del hist[k]
            by_cpu = sorted(rows, key=lambda r: (-r["cpu"], -r["avg"]))[:SHOW]
            by_mem = sorted(rows, key=lambda r: -r["mem"])[:SHOW]
            out = [dict(r, hist=list(r["hist"])) for r in {r["key"]: r for r in by_cpu + by_mem}.values()]
            try:
                print(json.dumps({"procs": len(procs) - 1, "rows": out}), flush=True)
            except BrokenPipeError:
                return
        prev = {f"{pid}:{p['start']}": p["ticks"] for pid, p in procs.items()}
        prev_total = total
        time.sleep(delay)
        delay = 2.0
        if os.getppid() == 1:
            return                                     # Glance went away


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
