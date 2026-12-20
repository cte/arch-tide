#!/usr/bin/env python3
"""Taildrop: send files to your other Tailscale devices, and receive theirs.

  taildrop.py send <device>   pick files (the desktop's file chooser), send them to the
                              device (an IP or name from `tailscale file cp --targets`)
  taildrop.py receive         runs from autostart: files sent here land in ~/Downloads,
                              with a notification for each batch

Quick settings' Tailscale page runs `send` for the device you click.
"""
import os, subprocess, sys, time, urllib.parse


def notify(title, body="", icon="network-workgroup"):
    subprocess.run(["notify-send", "-a", "Taildrop", "-i", icon, title, body])


def pick_files(title):
    """The XDG portal's file chooser (the same one apps use); returns local paths."""
    from gi.repository import Gio, GLib
    bus = Gio.bus_get_sync(Gio.BusType.SESSION)
    token = "tide_taildrop_%d" % os.getpid()
    sender = bus.get_unique_name()[1:].replace(".", "_")
    handle = "/org/freedesktop/portal/desktop/request/%s/%s" % (sender, token)
    loop, uris = GLib.MainLoop(), []

    def on_response(_conn, _sender, _path, _iface, _signal, params):
        code, results = params.unpack()
        if code == 0:
            uris.extend(results.get("uris", []))
        loop.quit()

    bus.signal_subscribe("org.freedesktop.portal.Desktop", "org.freedesktop.portal.Request",
                         "Response", handle, None, Gio.DBusSignalFlags.NONE, on_response)
    opts = {"handle_token": GLib.Variant("s", token), "multiple": GLib.Variant("b", True),
            "accept_label": GLib.Variant("s", "Send")}
    bus.call_sync("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                  "org.freedesktop.portal.FileChooser", "OpenFile",
                  GLib.Variant("(ssa{sv})", ("", title, opts)), None, Gio.DBusCallFlags.NONE, -1, None)
    loop.run()
    return [urllib.parse.unquote(urllib.parse.urlparse(u).path) for u in uris if u.startswith("file://")]


def send(target, name):
    files = pick_files("Send to " + name)
    if not files:
        return
    what = os.path.basename(files[0]) if len(files) == 1 else "%d files" % len(files)
    r = subprocess.run(["tailscale", "file", "cp", *files, target + ":"], capture_output=True, text=True)
    if r.returncode == 0:
        notify("Sent to " + name, what, "document-send")
    else:
        notify("Couldn't send to " + name, (r.stderr.strip().splitlines() or ["Tailscale gave no reason"])[-1], "dialog-error")


def receive():
    dest = os.path.expanduser("~/Downloads")
    os.makedirs(dest, exist_ok=True)
    while True:
        before = set(os.listdir(dest))
        r = subprocess.run(["tailscale", "file", "get", "--wait", "--conflict=rename", dest],
                           capture_output=True, text=True)
        if r.returncode != 0:          # Tailscale off or not logged in: try again later
            time.sleep(60)
            continue
        new = sorted(set(os.listdir(dest)) - before)
        if new:
            notify("Received " + (new[0] if len(new) == 1 else "%d files" % len(new)),
                   "In Downloads", "folder-download")


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "send":
        send(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else sys.argv[2])
    elif len(sys.argv) == 2 and sys.argv[1] == "receive":
        receive()
    else:
        sys.exit(__doc__)
