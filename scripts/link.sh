#!/usr/bin/env bash
# Link this repo's files into place and run the Tide generators.
#
#   ~/arch-tide/scripts/link.sh           link everything (skips paths that already hold other files)
#   ~/arch-tide/scripts/link.sh --force   replace whatever is at those paths with links
#   ~/arch-tide/scripts/link.sh --adopt   move this machine's files into the repo first, then link
#
# Safe to rerun. The boot splash is separate (it needs root): sudo ~/.config/tide/boot/install.sh
set -euo pipefail

REPO=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
MODE=${1:-}

# Folders that belong entirely to this setup: linked whole.
DIRS=(
  .config/hypr
  .config/waybar
  .config/ghostty
  .config/quickshell
  .config/tide
  .config/yazi
  .config/starship
  .config/bat
  .config/btop/themes
  .config/nvim
)

# Single files inside folders that other programs also write to.
FILES=(
  .zprofile
  .zshrc
  .config/gtk-3.0/settings.ini
  .config/gtk-4.0/settings.ini
  .config/spotify-launcher.conf
  .config/cava/config
  .local/bin/viz
  .config/systemd/user/dropbox.service.d/override.conf
  .config/systemd/user/xdg-desktop-portal-hyprland.service.d/override.conf
  .local/share/applications/chatgpt.desktop
  .local/share/applications/yazi-ghostty.desktop
)

link() {
  local rel=$1 src="$REPO/$1" dst="$HOME/$1"
  if [ "$(readlink -f "$dst" 2>/dev/null)" = "$(readlink -f "$src")" ] && [ -L "$dst" ]; then
    echo "ok      ~/$rel"
    return
  fi
  if [ "$MODE" = --adopt ] && [ -e "$dst" ] && [ ! -L "$dst" ] && [ ! -e "$src" ]; then
    mkdir -p "$(dirname "$src")"
    mv "$dst" "$src"
    echo "adopted ~/$rel"
  fi
  [ -e "$src" ] || { echo "missing $src"; return 1; }
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    if [ "$MODE" != --force ] && [ "$MODE" != --adopt ]; then
      echo "skip    ~/$rel already exists (rerun with --force to replace it)"
      return
    fi
    rm -rf "$dst"
  fi
  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
  echo "linked  ~/$rel"
}

for p in "${DIRS[@]}" "${FILES[@]}"; do link "$p"; done

echo "==> Tide: generating each app's theme files from tide.toml"
python3 "$HOME/.config/tide/apply.py"
link .config/cava/themes/tide      # now that gen/ has it (cava adds files of its own beside it)

# btop rewrites its btop.conf when it quits, so that file isn't in the repo. Pick the Tide
# theme in it, unless another one has been chosen.
if command -v btop >/dev/null; then
  conf="$HOME/.config/btop/btop.conf"
  [ -f "$conf" ] || btop --default-config > "$conf"
  sed -i 's/^color_theme = "Default"$/color_theme = "tide"/' "$conf"
fi

echo "==> Launcher: hiding apps that aren't on the allowlist"
python3 "$HOME/.config/quickshell/launcher/sync-allowlist.py"

echo "==> Folders open in Yazi"
xdg-mime default yazi-ghostty.desktop inode/directory

# Wispr Flow's installer writes an absolute icon path; the notification icons need its name.
for f in "$HOME"/.local/share/applications/ai.wispr.Flow*.desktop; do
  [ -f "$f" ] && sed -i 's|^Icon=.*|Icon=wispr-flow|' "$f"
done

systemctl --user daemon-reload

echo
echo "Done. Once, as root: sudo ~/.config/tide/boot/install.sh (boot splash, auto-login)"
echo "                    sudo ~/.config/tide/system/install.sh (power key opens the power menu)"
