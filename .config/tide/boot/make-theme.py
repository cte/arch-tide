#!/usr/bin/env python3
"""Draw the Tide boot splash's images from Tide's tokens (tide.toml) with ImageMagick.

    ~/.config/tide/boot/make-theme.py        (install.sh runs it for you)

Writes into ./plymouth/, next to the hand-written tide.plymouth and tide.script.
Everything is drawn at 2x for the 2880x1920 panel; tide.script scales it for other screens.
Text is drawn here, not by Plymouth: the boot image only carries one font, so this keeps
Noto Sans Light for the name and exact Tide colours everywhere.
"""
import os, socket, subprocess, tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "plymouth")
with open(os.path.join(HERE, "..", "tide.toml"), "rb") as f:
    T = tomllib.load(f)
C, A = T["color"], T["alpha"]
FONTS = "/usr/share/fonts/noto"
LIGHT, REGULAR = f"{FONTS}/NotoSans-Light.ttf", f"{FONTS}/NotoSans-Regular.ttf"

X = 2                                  # drawing scale (2x panel)
FIELD_W, FIELD_H = 440 * X, 62 * X     # the password field, as in mockup B
MARGIN = 100                           # room around the field for its shadow
NAME = socket.gethostname()


def rgba(hexcolor, a=1.0):
    h = hexcolor.lstrip("#")
    return f"rgba({int(h[0:2],16)},{int(h[2:4],16)},{int(h[4:6],16)},{a})"


def magick(*args):
    subprocess.run(["magick", *map(str, args)], check=True)


def out(name):
    return os.path.join(OUT, name)


def background():
    # The mockup's soft radial glow: base colour, a touch lighter just above centre.
    # Drawn at 1x and scaled up by Plymouth (a gradient this soft scales cleanly).
    w, h = 1440, 960
    inner = "#0a2430"
    fx = (f"rr=min(1,hypot((i-{w*0.5:g})/{w*0.7:g},(j-{h*0.45:g})/{h*0.6:g})/0.7);"
          f"u.p{{0,0}}*(1-rr)+v.p{{0,0}}*rr")
    magick("-size", f"{w}x{h}", f"xc:{inner}", f"xc:{C['base']}", "-fx", fx,
           "-attenuate", "0.25", "+noise", "Uniform", "-depth", "8", out("bg.png"))


def text(name, string, font, px, colour, kerning=0):
    magick("-background", "none", "-fill", colour, "-font", font, "-pointsize", px,
           "-kerning", kerning, f"label:{string}", out(name))


def field(name, edge):
    w, h, m, r = FIELD_W, FIELD_H, MARGIN, FIELD_H // 2
    size = f"{w + 2*m}x{h + 2*m}"
    box = f"roundrectangle {m},{m} {m+w-1},{m+h-1} {r},{r}"
    shadow_box = f"roundrectangle {m},{m+20} {m+w-1},{m+h-1+20} {r},{r}"
    magick(
        # soft drop shadow, kept outside the field like CSS box-shadow
        "(", "-size", size, "xc:none", "-fill", "rgba(0,0,0,0.25)", "-draw", shadow_box,
        "-blur", "0x40", ")",
        "(", "-size", size, "xc:none", "-fill", "white", "-draw", box, ")",
        "-compose", "DstOut", "-composite",
        # glass fill and hairline edge
        "-compose", "Over", "-fill", rgba(C["accent"], 0.08), "-stroke", edge,
        "-strokewidth", 2, "-draw", f"roundrectangle {m+1},{m+1} {m+w-2},{m+h-2} {r-1},{r-1}",
        out(name))


def dot():
    d = 10 * X
    magick("-size", f"{d+2}x{d+2}", "xc:none", "-fill", C["fg"],
           "-draw", f"circle {d/2+1},{d/2+1} {d/2+1},1", out("dot.png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    background()
    text("name.png", NAME, LIGHT, 64 * X, C["fg"], kerning=-1)
    text("placeholder.png", "Enter password", REGULAR, 18 * X, rgba(C["fg"], 0.42))
    text("wrong.png", "Wrong password. Try again.", REGULAR, 14 * X, rgba(C["crit"], 0.9))
    field("field.png", rgba(C["accent"], 0.22))
    field("field-wrong.png", rgba(C["crit"], 0.70))
    dot()
    print("drew", ", ".join(sorted(f for f in os.listdir(OUT) if not f.startswith("throbber"))))
