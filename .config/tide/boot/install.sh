#!/usr/bin/env bash
# Tide boot: a themed Plymouth splash (it draws the disk-password prompt), then auto-login
# on tty1, where ~/.zprofile starts Hyprland. The disk password is what proves it's you.
#
#   sudo ~/.config/tide/boot/install.sh      install / update
#   sudo ~/.config/tide/boot/uninstall.sh    undo all of it
#
# Design: layout B (the computer's name above a glass password field), see plymouth/tide.script.
#
# Safety net: a second boot entry, "Arch Linux (no splash)", boots without the splash
# (pick it in the boot menu if the splash ever misbehaves).
set -euo pipefail

[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
USER_NAME=${SUDO_USER:?Run with sudo from your own account.}
SRC=$(dirname "$(readlink -f "$0")")/plymouth
THEME=/usr/share/plymouth/themes/tide
ENTRY=/boot/loader/entries/arch.conf
NOSPLASH=/boot/loader/entries/arch-nosplash.conf

echo "==> 1/6 Installing Plymouth"
pacman -S --needed --noconfirm plymouth

echo "==> 2/6 Installing the Tide theme (images drawn from tide.toml by make-theme.py)"
sudo -u "$USER_NAME" "$SRC/../make-theme.py"
rm -rf "$THEME"
install -d "$THEME"
install -m644 "$SRC"/*.png "$SRC/tide.script" "$SRC/tide.plymouth" "$THEME/"
mkdir -p /etc/plymouth
cat > /etc/plymouth/plymouthd.conf <<'EOF'
[Daemon]
Theme=tide
# Images are drawn at 2x for this 2880x1920 panel and tide.script scales them for other
# screens; do not let Plymouth scale them again.
DeviceScale=1
ShowDelay=0
EOF

echo "==> 3/6 Adding the plymouth hook to the boot image (after systemd, before sd-encrypt)"
if ! grep -qE '^HOOKS=.*[( ]plymouth[ )]' /etc/mkinitcpio.conf; then
    sed -i -E 's/^(HOOKS=\(base systemd) /\1 plymouth /' /etc/mkinitcpio.conf
fi
grep -qE '^HOOKS=\(base systemd plymouth ' /etc/mkinitcpio.conf || {
    echo "Couldn't add the plymouth hook to /etc/mkinitcpio.conf; stopping before the boot image is touched."
    exit 1
}
grep '^HOOKS=' /etc/mkinitcpio.conf

echo "==> 4/6 Boot entries: splash on the default, plus a no-splash fallback"
if [ ! -f "$NOSPLASH" ]; then
    sed -e 's/^title .*/title    Arch Linux (no splash)/' -e 's/ quiet splash//' "$ENTRY" > "$NOSPLASH"
fi
grep -qE '^options .* splash' "$ENTRY" || sed -i -E 's/^(options .*)$/\1 quiet splash/' "$ENTRY"
grep -H '^options' "$ENTRY" "$NOSPLASH"

echo "==> 5/6 Auto-login for $USER_NAME on tty1 (~/.zprofile then starts Hyprland)"
mkdir -p /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\\\u' --noclear --autologin $USER_NAME %I \$TERM
EOF
cat /etc/systemd/system/getty@tty1.service.d/autologin.conf
systemctl daemon-reload

echo "==> 6/6 Rebuilding the boot image"
mkinitcpio -P
lsinitcpio /boot/initramfs-linux.img | grep -q 'usr/share/plymouth/themes/tide/tide.plymouth' \
    && echo "Boot image contains the Tide splash." \
    || { echo "WARNING: the Tide theme isn't in the boot image. Boot 'Arch Linux (no splash)' if needed."; exit 1; }

echo
echo "Done. Reboot to see it. If anything looks wrong, pick 'Arch Linux (no splash)' in the boot menu."
