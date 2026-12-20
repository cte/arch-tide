#!/usr/bin/env python3
"""Name the workspace you're on:  wsname.py <name>   (no name: back to its number)

The launcher's "Name this workspace" runs this. Names are kept in
~/.local/state/tide/workspace-names ("3<TAB>Mail" lines); hypr/wsnames.lua turns them into
workspace rules when Hyprland's config loads, so a workspace keeps its name after it empties
and Hyprland removes it. The overview shows the names under its miniatures.
"""
import json
import os
import subprocess
import sys

FILE = os.path.expanduser("~/.local/state/tide/workspace-names")


def lua(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    ws = json.loads(subprocess.check_output(["hyprctl", "activeworkspace", "-j"]))
    wid = str(ws["id"])
    if ws["id"] < 1:
        sys.exit("not a numbered workspace")
    name = " ".join(" ".join(sys.argv[1:]).split())        # one line, single spaces
    names = {}
    if os.path.exists(FILE):
        with open(FILE, encoding="utf-8") as f:
            for line in f:
                k, _, v = line.rstrip("\n").partition("\t")
                if k.isdigit() and v:
                    names[k] = v
    if name:
        names[wid] = name
    else:
        names.pop(wid, None)
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    with open(FILE, "w", encoding="utf-8") as f:
        for k in sorted(names, key=int):
            f.write(f"{k}\t{names[k]}\n")
    shown = name or wid
    subprocess.run(["hyprctl", "dispatch", f"hl.dsp.workspace.rename({{ workspace = {lua(wid)}, name = {lua(shown)} }})"],
                   capture_output=True)
    # and for when it's next created (wsnames.lua adds these from the file on config load)
    subprocess.run(["hyprctl", "eval", f"hl.workspace_rule({{ workspace = {lua(wid)}, default_name = {lua(shown)} }})"],
                   capture_output=True)


if __name__ == "__main__":
    main()
