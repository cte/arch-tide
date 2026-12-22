#!/usr/bin/env python3
"""Waybar: what's playing (Spotify, or any MPRIS player with a track), left of the graphs.

    (music) Song title       playing: the title, cut to 24 letters; Tide draws the album art
                             over the icon (quickshell/tide/BarHover.qml)
    (music)                  paused: the icon alone, dimmer (class "paused"), so a paused
                             player left open doesn't take room all day; browsers only show
                             while they play (a paused video tab would otherwise stay all day)
                             nothing with a track: hidden

Players without a title are skipped: a browser tab that once played something lingers as an
untitled player. One that's playing wins, as on quick settings' now-playing card (quickshell/
tide/Glance.qml's music panel). Event-driven through libplayerctl, so it costs nothing
while idle.

Click: the music panel (quickshell/tide/Glance.qml), with the cover and the controls; Tide
answers the pointer here (BarHover.qml), so this writes the block's width, measured as Waybar
lays it out (textwidth.py), to $XDG_RUNTIME_DIR/tide-nowplaying-label.txt (nothing: hidden).

    nowplaying.py          run continuously as a custom module (return-type json)
    nowplaying.py open     bring Spotify forward (its workspace too), or start it
    nowplaying.py toggle   middle-click: play or pause the player shown
"""
import html
import json
import os
import signal
import subprocess
import sys

import textwidth

try:
    import gi
    gi.require_version("Playerctl", "2.0")
    from gi.repository import GLib, Playerctl
except (ImportError, ValueError):
    # No playerctl or python-gobject (packages/pacman.txt): stay hidden instead of failing and
    # being restarted every few seconds
    if sys.argv[1:] not in (["toggle"], ["open"]):
        print(json.dumps({"text": ""}), flush=True)
        signal.pause()
    if sys.argv[1:] != ["open"]:
        sys.exit(0)

ICON = ""                 # Lucide: music
TITLE_MAX = 24
BROWSERS = ("chromium", "chrome", "firefox", "brave", "vivaldi", "edge", "opera", "zen")
RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
SHOWN = os.path.join(RUN, "tide-nowplaying.txt")
LABEL = os.path.join(RUN, "tide-nowplaying-label.txt")
PAD = {"playing": 8 + 10, "paused": 8 + 8}      # style.css: #custom-nowplaying's padding


def show_width(text, cls):
    """The block's width in the bar, for BarHover.qml; nothing when hidden."""
    w = textwidth.width(text) if text else None
    with open(LABEL, "w", encoding="utf-8") as f:
        f.write(str(w + PAD[cls]) if w else "")


def field(get):
    try:
        return (get() or "").strip()
    except GLib.Error:
        return ""


def pick(players):
    titled = [p for p in players if field(p.get_title)]
    for p in titled:
        if p.props.playback_status == Playerctl.PlaybackStatus.PLAYING:
            return p
    paused = [p for p in titled if p.props.playback_status == Playerctl.PlaybackStatus.PAUSED
              and not p.props.player_name.lower().startswith(BROWSERS)]
    return paused[0] if paused else None


def render(players):
    p = pick(players)
    with open(SHOWN, "w", encoding="utf-8") as f:
        f.write(p.props.player_name if p else "")
    if not p:
        show_width("", "")
        return {"text": ""}
    playing = p.props.playback_status == Playerctl.PlaybackStatus.PLAYING
    title, artist, album = field(p.get_title), field(p.get_artist), field(p.get_album)
    short = title if len(title) <= TITLE_MAX else title[:TITLE_MAX - 1].rstrip() + "…"
    # Only the icon in Lucide: it has blank glyphs for some letters, so text can't fall back.
    # 12pt: 16px, the album art's size; Tide draws the art over it (quickshell/tide/BarHover.qml)
    icon = f"<span font_family='lucide' font_size='12pt'>{ICON}</span>"
    tip = "\n".join(x for x in [html.escape(title), html.escape("  ·  ".join(x for x in [artist, album] if x))] if x)
    tip += "\n" + ("Playing" if playing else "Paused") + f" in {html.escape(p.props.player_name.title())}"
    tip += "\nClick for the controls  ·  middle-click to " + ("pause" if playing else "play")
    text, cls = (f"{icon}  {html.escape(short)}", "playing") if playing else (icon, "paused")
    show_width(text, cls)
    return {"text": text, "class": cls, "tooltip": tip}


def main():
    manager = Playerctl.PlayerManager()
    last = None

    def update(*_):
        nonlocal last
        out = json.dumps(render(manager.props.players))
        if out != last:
            print(out, flush=True)
            last = out

    def manage(name):
        p = Playerctl.Player.new_from_name(name)
        for signal in ("playback-status", "metadata"):
            p.connect(signal, update)
        manager.manage_player(p)

    manager.connect("name-appeared", lambda _m, name: (manage(name), update()))
    manager.connect("player-vanished", update)
    for name in manager.props.player_names:
        manage(name)
    update()
    GLib.MainLoop().run()


def toggle():
    try:
        with open(SHOWN, encoding="utf-8") as f:
            name = f.read().strip()
    except OSError:
        name = ""
    subprocess.run(["playerctl", "-p", name, "play-pause"] if name else ["playerctl", "play-pause"])


def open_spotify():
    """Focus Spotify's window (Hyprland switches to its workspace), or start it."""
    try:
        clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True,
                                            text=True).stdout or "[]")
    except ValueError:
        clients = []
    if any(c.get("class", "").lower() == "spotify" for c in clients):
        subprocess.run(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "class:(?i)^spotify$" })'],
                       capture_output=True)
    else:
        subprocess.Popen(["spotify-launcher"], start_new_session=True, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["open"]:
            open_spotify()
        elif sys.argv[1:] == ["toggle"]:
            toggle()
        else:
            main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
