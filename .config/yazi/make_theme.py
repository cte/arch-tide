#!/usr/bin/env python3
"""Build a Tide theme.toml for Yazi from its default dark theme.

Keeps every Nerd Font icon glyph from the preset but recolours them into the Tide
palette (folders teal, everything else one calm tone), and restyles the UI parts.
Usage: make_theme.py PRESET.toml OUT.toml
Colours come from ~/.config/tide/gen/tide.json (tide/apply.py writes it from tide.toml).
"""
import json, os, re, sys

preset, out = sys.argv[1], sys.argv[2]
src = open(preset, encoding="utf-8").read()

with open(os.path.expanduser("~/.config/tide/gen/tide.json"), encoding="utf-8") as f:
    tide = json.load(f)
c, sh = tide["color"], tide["shade"]
ACCENT, FG, DIM, FAINT = c["accent"], c["fg"], sh["dim"], sh["faint"]
EDGE, HOVER, HOVER_DIM, BAR = sh["line"], sh["hover"], sh["hover_dim"], sh["bar"]
WARN, CRIT, MINT, BASE = c["warn"], c["crit"], c["ok"], c["base"]

# --- icons: take the preset [icon] section verbatim, recolour every fg ---
icon = src[src.index("[icon]"):]
icon = icon[: icon.index("# : }}}")] if "# : }}}" in icon else icon
def recolour(block, colour):
    return re.sub(r'fg = "#[0-9a-fA-F]{6}"', f'fg = "{colour}"', block)
parts = re.split(r"(?m)^(globs|dirs|files|exts|conds)\s*=", icon)
rebuilt = parts[0]
for key, body in zip(parts[1::2], parts[2::2]):
    rebuilt += f"{key} =" + recolour(body, ACCENT if key == "dirs" else DIM)
icon = rebuilt
# folders that only match through conds (the generic "dir" condition) -> teal too
icon = re.sub(r'(\{ if = "dir",[^}]*fg = )"#[0-9a-fA-F]{6}"', rf'\1"{ACCENT}"', icon)

theme = f'''# Tide theme for Yazi: same palette as Hyprland, Waybar, the app menu and Ghostty.
# Generated from Yazi 26.9.1's default theme: icons keep their glyphs, recoloured.

[mgr]
cwd = {{ fg = "{ACCENT}", bold = true }}
find_keyword  = {{ fg = "{WARN}", bold = true }}
find_position = {{ fg = "{ACCENT}", bg = "reset", italic = true }}
symlink_target = {{ fg = "{DIM}", italic = true }}
marker_copied   = {{ fg = "{MINT}",   bg = "{MINT}" }}
marker_cut      = {{ fg = "{CRIT}",   bg = "{CRIT}" }}
marker_marked   = {{ fg = "{ACCENT}", bg = "{ACCENT}" }}
marker_selected = {{ fg = "{WARN}",   bg = "{WARN}" }}
marker_symbol   = "▎"
count_copied   = {{ fg = "{BASE}", bg = "{MINT}" }}
count_cut      = {{ fg = "{BASE}", bg = "{CRIT}" }}
count_selected = {{ fg = "{BASE}", bg = "{WARN}" }}
border_symbol = "│"
border_style  = {{ fg = "{EDGE}" }}

[tabs]
active   = {{ fg = "{BASE}", bg = "{ACCENT}", bold = true }}
inactive = {{ fg = "{DIM}", bg = "{BAR}" }}
sep_inner = {{ open = "", close = "" }}
sep_outer = {{ open = "", close = "" }}

[mode]
normal_main = {{ fg = "{BASE}", bg = "{ACCENT}", bold = true }}
normal_alt  = {{ fg = "{ACCENT}", bg = "{BAR}" }}
select_main = {{ fg = "{BASE}", bg = "{WARN}", bold = true }}
select_alt  = {{ fg = "{WARN}", bg = "{BAR}" }}
unset_main  = {{ fg = "{BASE}", bg = "{CRIT}", bold = true }}
unset_alt   = {{ fg = "{CRIT}", bg = "{BAR}" }}

[indicator]
parent  = {{ bg = "{HOVER_DIM}" }}
current = {{ bg = "{HOVER}", bold = true }}
preview = {{ bg = "{HOVER_DIM}" }}
padding = {{ open = "", close = "" }}

[status]
overall   = {{}}
sep_left  = {{ open = "", close = "" }}
sep_right = {{ open = "", close = "" }}
perm_sep   = {{ fg = "{FAINT}" }}
perm_type  = {{ fg = "{ACCENT}" }}
perm_read  = {{ fg = "{DIM}" }}
perm_write = {{ fg = "{DIM}" }}
perm_exec  = {{ fg = "{MINT}" }}
progress_label  = {{ fg = "{FG}", bold = true }}
progress_normal = {{ fg = "{ACCENT}", bg = "{BAR}" }}
progress_error  = {{ fg = "{CRIT}", bg = "{BAR}" }}

[which]
border          = {{ fg = "{EDGE}" }}
mask            = {{ bg = "#0b1a20" }}
cand            = {{ fg = "{ACCENT}" }}
rest            = {{ fg = "{FAINT}" }}
desc            = {{ fg = "{FG}" }}
separator       = "  "
separator_style = {{ fg = "{FAINT}" }}

[confirm]
border  = {{ fg = "{EDGE}" }}
title   = {{ fg = "{ACCENT}" }}
btn_yes = {{ fg = "{BASE}", bg = "{ACCENT}" }}
btn_no  = {{ fg = "{DIM}" }}

[spot]
border   = {{ fg = "{EDGE}" }}
title    = {{ fg = "{ACCENT}" }}
tbl_col  = {{ fg = "{ACCENT}" }}
tbl_cell = {{ fg = "{FG}", bg = "{HOVER}" }}

[notify]
title_info  = {{ fg = "{ACCENT}" }}
title_warn  = {{ fg = "{WARN}" }}
title_error = {{ fg = "{CRIT}" }}

[pick]
border   = {{ fg = "{EDGE}" }}
active   = {{ fg = "{ACCENT}", bold = true }}
inactive = {{ fg = "{DIM}" }}

[input]
border   = {{ fg = "{EDGE}" }}
title    = {{ fg = "{ACCENT}" }}
value    = {{ fg = "{FG}" }}
selected = {{ bg = "{HOVER}" }}

[cmp]
border   = {{ fg = "{EDGE}" }}
active   = {{ fg = "{FG}", bg = "{HOVER}" }}
inactive = {{ fg = "{DIM}" }}

[tasks]
border  = {{ fg = "{EDGE}" }}
title   = {{ fg = "{ACCENT}" }}
hovered = {{ fg = "{ACCENT}", bold = true }}

[help]
border  = {{ fg = "{EDGE}" }}
chord   = {{ fg = "{ACCENT}" }}
action  = {{ fg = "{FG}" }}
hovered = {{ bg = "{HOVER}", bold = true }}

[filetype]
rules = [
	{{ mime = "**/image/*", fg = "#b9dbe5" }},
	{{ mime = "**/{{audio,video}}/*", fg = "#b9dbe5" }},
	{{ mime = "**/application/{{zip,rar,7z*,tar,gzip,xz,zstd,bzip*,lzma,compress,archive,cpio,arj,xar,ms-cab*}}", fg = "{WARN}" }},
	{{ mime = "**/application/{{pdf,doc,rtf}}", fg = "{FG}" }},
	{{ mime = "vfs/{{absent,stale}}", fg = "{FAINT}" }},
	{{ url = "*", is = "orphan", fg = "{CRIT}" }},
	{{ url = "*", is = "exec",   fg = "{MINT}" }},
	{{ url = "*", is = "dummy",  fg = "{CRIT}" }},
	{{ url = "*/", is = "dummy", fg = "{CRIT}" }},
	{{ url = "*/", fg = "{FG}" }},
	{{ url = "*", fg = "{FG}" }},
]

'''
open(out, "w", encoding="utf-8").write(theme + icon.rstrip() + "\n")
print(out)
