# arch-tide: notes for agents

This repo is the live desktop config for this machine. Paths under `~` are symlinks into the repo, and `scripts/link.sh` lists them. Edit the repo files: an edit through the symlink is the same file.

## Rules

- Keep colours, opacities, fonts, cursor and motion out of app configs. They go in `.config/tide/tide.toml`, and the app picks them up from `gen/`. Then run `~/.config/tide/apply.py --reload`.
- Never edit `.config/tide/gen/` or the generated boot images. They are rebuilt from `tide.toml`.
- Don't leave backup copies (`*.bak`, `*.orig`). Git is the backup.
- Hyprland is configured in **Lua** (`hyprland.lua`, Hyprland 0.57). Check with `hyprctl configerrors`, where empty means OK.
- Ctrl and Alt are swapped (`ctrl:swap_lalt_lctl`). A bind written `ALT` is pressed with the key labelled Ctrl.
- The palette hides apps by allowlist (`.config/quickshell/launcher/allowlist` plus `sync-allowlist.py`). It writes `NoDisplay` copies into `~/.local/share/applications`. Don't commit those.
- Notifications are Quickshell's (`quickshell/tide/Notifications.qml`). Editing the tide Quickshell files keeps the notifications (keepOnReload), but restarting it clears them, so warn the user before you do that. Hyprland runs it through `hypr/scripts/qs-keep.sh`, which starts it again if it dies (`journalctl -t qs-keep` says how it ended) but not after `qs kill -c tide`; to restart it: `qs kill -c tide; hyprctl dispatch 'hl.dsp.exec_cmd("~/.config/hypr/scripts/qs-keep.sh tide")'`.
- Adding a new linked path means adding it to `DIRS` or `FILES` in `scripts/link.sh`.

## Checks

- Hyprland: `hyprctl reload && hyprctl configerrors`
- hyprlock, without locking: `WAYLAND_DISPLAY=tide-nonexistent timeout 5 hyprlock --verbose` (prints config errors)
- Boot splash: `sudo ~/.config/tide/boot/install.sh` ends with "Boot image contains the Tide splash."
- Links: `scripts/link.sh` prints `ok` for every path when nothing has drifted
