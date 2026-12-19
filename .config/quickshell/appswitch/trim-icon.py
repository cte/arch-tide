#!/usr/bin/env python3
"""Make app icons the same visual size for the app switcher.

App icons ship with very different built-in margins (Chrome fills its canvas,
Claude and Ghostty are padded), so at one nominal size some look far bigger.
This crops an icon to its visible pixels, then pads it to a square so that its
filled area matches a full-bleed circle: round icons fill the square, squarer
ones end up a little smaller, which is what reads as "the same size".

    trim-icon.py <icon file or icon-theme name> <output png>

Called by shell.qml the first time it shows an app; results are cached in
~/.cache/quickshell/appswitch-icons/. Delete that folder to rebuild them.
"""
import math
import os
import subprocess
import sys

OUT_PX = 96            # the switcher draws icons at 20pt (40px on a 2x screen); room to spare
CIRCLE = math.pi / 4   # how much of a square a full-bleed circle covers


def magick(*args):
    return subprocess.run(["magick", *args], capture_output=True, text=True, check=True).stdout.strip()


def resolve(icon):
    """An icon-theme name ("google-chrome") -> its largest file; a path is returned as is."""
    if icon.startswith("/"):
        return icon
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk
    theme = Gtk.IconTheme.get_default()
    for size in (512, 256, 128, 96, 64, 48):
        info = theme.lookup_icon(icon, size, 0)
        if info and info.get_filename():
            return info.get_filename()
    raise SystemExit(f"no icon file for {icon!r}")


def main(src, out):
    src = resolve(src)
    # Vector icons are rasterised large first, so the measurements are precise.
    inp = ["-background", "none"] + (["-density", "384"] if src.lower().endswith(".svg") else []) + [src]
    # Bounding box of the clearly visible pixels (ignores faint drop shadows).
    bbox = magick(*inp, "-alpha", "extract", "-threshold", "25%", "-format", "%@", "info:")
    size, x, y = bbox.replace("+", " ").split()[0], *bbox.split("+")[1:]
    w, h = (int(v) for v in size.split("x"))
    if w < 4 or h < 4:
        raise SystemExit("icon looks empty")
    crop = f"{w}x{h}+{x}+{y}"
    side = max(w, h)
    # Share of the square that the icon actually fills.
    filled = float(magick(*inp, "-crop", crop, "+repage", "-background", "none", "-gravity", "center",
                          "-extent", f"{side}x{side}", "-alpha", "extract", "-threshold", "25%",
                          "-format", "%[fx:mean]", "info:"))
    # Pad so the filled area matches a circle's; never shrink below 84%.
    scale = min(1 / 0.84, max(1.0, math.sqrt(filled / CIRCLE)))
    canvas = round(side * scale)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    tmp = out + ".tmp.png"
    magick(*inp, "-crop", crop, "+repage", "-background", "none", "-gravity", "center",
           "-extent", f"{canvas}x{canvas}", "-resize", f"{OUT_PX}x{OUT_PX}", tmp)
    os.replace(tmp, out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
