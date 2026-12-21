"""The width Waybar gives a label's text, in pixels: measured with Pango, as GTK lays the
label out, in the bar's font (Tide's tokens, as gen/waybar.css sets it).

clock.py and meeting.py pass it on to quickshell/tide/BarHover.qml, which lights the bar's
blocks over Waybar and so has to know exactly where they are. Qt measures the same text a
pixel or so differently. None without PyGObject; BarHover then estimates the width itself.
"""
import json
import math
import os

try:
    import gi
    gi.require_version("Pango", "1.0")
    gi.require_version("PangoCairo", "1.0")
    from gi.repository import Pango, PangoCairo
except (ImportError, ValueError):
    Pango = None

_layout = None


def _make():
    with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
        font = json.load(f)["font"]
    layout = Pango.Layout.new(PangoCairo.FontMap.get_default().create_context())
    desc = Pango.FontDescription.from_string(
        f"{font['ui_icons']},{font['ui']},sans-serif {font['size']}px")
    desc.set_weight(Pango.Weight.MEDIUM)          # style.css: font-weight 500
    layout.set_font_description(desc)
    return layout


def width(markup):
    """The label's width for this Pango markup, or None if it can't be measured."""
    global _layout
    if Pango is None:
        return None
    try:
        if _layout is None:
            _layout = _make()
        _layout.set_markup(markup, -1)
        return math.ceil(_layout.get_extents()[1].width / Pango.SCALE)
    except Exception:       # a font or markup problem: let BarHover estimate instead
        return None
