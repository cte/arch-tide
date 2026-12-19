#!/usr/bin/env python3
"""Make the command palette show only the apps listed in ~/.config/quickshell/launcher/allowlist.

Every system .desktop entry NOT on the list gets a hiding copy in
~/.local/share/applications (same file id, NoDisplay=true). Those copies keep
the original Exec/MimeType lines, so "open with" and default apps still work.
Copies this script made are marked with X-Fuzzel-Allowlist=hidden; it only
ever creates, updates or deletes files carrying that marker.

Run with --list to print every app id and name (handy for editing the list).
"""
import os
import sys
from pathlib import Path

HOME = Path.home()
ALLOWLIST = Path(__file__).resolve().parent / "allowlist"
LOCAL = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share")) / "applications"
MARKER = "X-Fuzzel-Allowlist=hidden"   # historical name; existing hiding copies carry it


def system_dirs():
    dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    return [Path(d) / "applications" for d in dirs.split(":") if d]


def read_allowlist():
    if not ALLOWLIST.exists():
        return set()
    ids = set()
    for line in ALLOWLIST.read_text().splitlines():
        line = line.split("#", 1)[0].strip()
        if line:
            ids.add(line if line.endswith(".desktop") else line + ".desktop")
    return ids


def entry_fields(text):
    """Key/values of the [Desktop Entry] group (first occurrence wins)."""
    fields, in_main = {}, False
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            in_main = s == "[Desktop Entry]"
        elif in_main and "=" in s:
            k, v = s.split("=", 1)
            fields.setdefault(k.strip(), v.strip())
    return fields


def system_entries():
    """file id -> path, earlier XDG_DATA_DIRS win, like the spec says."""
    found = {}
    for d in system_dirs():
        if not d.is_dir():
            continue
        for f in sorted(d.rglob("*.desktop")):
            fid = str(f.relative_to(d)).replace("/", "-")
            found.setdefault(fid, f)
    return found


def hidden_copy(text):
    out, in_main, done = [], False, False
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            if in_main and not done:
                out += ["NoDisplay=true", MARKER]
                done = True
            in_main = s == "[Desktop Entry]"
        elif in_main and s.split("=", 1)[0].strip() in ("NoDisplay", "X-Fuzzel-Allowlist"):
            continue
        out.append(line)
    if in_main and not done:
        out += ["NoDisplay=true", MARKER]
    return "\n".join(out) + "\n"


def is_managed(path):
    try:
        return MARKER in path.read_text(errors="ignore")
    except OSError:
        return False


def main():
    entries = system_entries()

    if "--list" in sys.argv:
        allowed = read_allowlist()
        for fid, path in sorted(entries.items(), key=lambda kv: entry_fields(kv[1].read_text(errors="ignore")).get("Name", kv[0]).lower()):
            f = entry_fields(path.read_text(errors="ignore"))
            if f.get("NoDisplay", "").lower() == "true" or f.get("Type", "Application") != "Application":
                continue
            mark = "+" if fid in allowed else " "
            print(f"{mark} {fid:45} {f.get('Name', '?')}")
        return

    allowed = read_allowlist()
    LOCAL.mkdir(parents=True, exist_ok=True)

    for fid, path in entries.items():
        target = LOCAL / fid
        if fid in allowed:
            if target.exists() and is_managed(target):
                target.unlink()
            continue
        text = path.read_text(errors="ignore")
        f = entry_fields(text)
        if f.get("NoDisplay", "").lower() == "true" or f.get("Hidden", "").lower() == "true":
            if target.exists() and is_managed(target):
                target.unlink()
            continue  # already hidden by its package
        if target.exists() and not is_managed(target):
            continue  # a local file you (or an app) made: leave it alone
        new = hidden_copy(text)
        if not target.exists() or target.read_text(errors="ignore") != new:
            target.write_text(new)

    # Clean up hiding copies whose system entry has been uninstalled.
    for target in LOCAL.glob("*.desktop"):
        if target.name not in entries and is_managed(target):
            target.unlink()


if __name__ == "__main__":
    main()
