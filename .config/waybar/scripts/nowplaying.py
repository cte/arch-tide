#!/usr/bin/env python3
"""Waybar: what's playing on Spotify, left of the graphs.

    (music) Song title       playing: the title, cut to 24 letters; Tide draws the album art
                             over the icon (quickshell/tide/BarHover.qml), and a small spectrum
                             of the sound in a gap before the title (Spectrum.qml), if cava is
                             installed and reduce_motion (tide.toml) is off
    (music)                  paused: the icon (the art) alone, dimmer (class "paused"), so
                             Spotify left open doesn't take room all day
                             Spotify not running, or nothing loaded: hidden

Spotify only: other players (a video in a browser, say) never take the block over, as with
the music panel (quickshell/tide/Glance.qml). Event-driven through libplayerctl, so it
costs nothing while idle.

Click: the music panel (quickshell/tide/Glance.qml), with the cover and the controls; Tide
answers the pointer here (BarHover.qml), so this writes the block's width, measured as Waybar
lays it out (textwidth.py), to $XDG_RUNTIME_DIR/tide-nowplaying-label.txt (nothing: hidden), then
a tab and where the spectrum goes, if it does.

    nowplaying.py          run continuously as a custom module (return-type json)
    nowplaying.py open     bring Spotify forward (its workspace too), or start it
    nowplaying.py toggle   middle-click: play or pause the player shown
"""
import html
import json
import os
import shutil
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
PLAYER = "spotify"           # playerctl's name for it
RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
SHOWN = os.path.join(RUN, "tide-nowplaying.txt")
LABEL = os.path.join(RUN, "tide-nowplaying-label.txt")
PAD = {"playing": 8 + 10, "paused": 8 + 8}      # style.css: #custom-nowplaying's padding


# Room for the spectrum: its 18px and 6 more before the title. A space, widened (letter spacing
# is in 1024ths of a point; 0.75 pt = 1 px; not all of it lands ahead of the title), since a
# label can't hold an empty box.
GAP = f"<span letter_spacing='{29 * 768}'> </span>"


def has_spectrum():
    try:
        with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
            still = json.load(f)["accessibility"]["reduce_motion"]
    except (OSError, ValueError, KeyError):
        still = False
    return not still and shutil.which("cava") is not None and textwidth.Pango is not None


SPECTRUM = has_spectrum()


def show_width(text, cls, before=""):
    """The block's width in the bar, for BarHover.qml; nothing when hidden. `before` is the text
    ahead of the spectrum, if it shows: its width is where the spectrum starts."""
    w = textwidth.width(text) if text else None
    x = textwidth.width(before) if before else None
    with open(LABEL, "w", encoding="utf-8") as f:
        f.write((str(w + PAD[cls]) + (f"\t{x + 8}" if x else "")) if w else "")


def field(get):
    try:
        return (get() or "").strip()
    except GLib.Error:
        return ""


def pick(players):
    """Spotify, playing or paused, with a track loaded; else None."""
    for p in players:
        if p.props.player_name == PLAYER and field(p.get_title) and p.props.playback_status in (
                Playerctl.PlaybackStatus.PLAYING, Playerctl.PlaybackStatus.PAUSED):
            return p
    return None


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
    before = f"{icon}  " if playing and SPECTRUM else ""
    if playing:
        text, cls = f"{icon}  {GAP if before else ''}{html.escape(short)}", "playing"
    else:
        text, cls = icon, "paused"
    show_width(text, cls, before)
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
        if name.name != PLAYER:          # only Spotify's events wake this
            return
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
