#!/usr/bin/env bash
# Undo ~/.config/tide/boot/install.sh: no splash, no auto-login, boot image rebuilt.
#   sudo ~/.config/tide/boot/uninstall.sh            keep the plymouth package installed
#   sudo ~/.config/tide/boot/uninstall.sh --remove   also uninstall plymouth
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }

echo "==> Removing the plymouth hook"
sed -i -E '/^HOOKS=/ s/ plymouth / /' /etc/mkinitcpio.conf
grep '^HOOKS=' /etc/mkinitcpio.conf

echo "==> Boot entries: removing 'quiet splash' and the no-splash entry"
sed -i -E '/^options/ s/ quiet splash//' /boot/loader/entries/arch.conf
rm -f /boot/loader/entries/arch-nosplash.conf

echo "==> Removing auto-login"
rm -f /etc/systemd/system/getty@tty1.service.d/autologin.conf
rmdir --ignore-fail-on-non-empty /etc/systemd/system/getty@tty1.service.d 2>/dev/null || true
systemctl daemon-reload

echo "==> Rebuilding the boot image"
mkinitcpio -P

rm -rf /usr/share/plymouth/themes/tide
if [ "${1:-}" = "--remove" ]; then pacman -R --noconfirm plymouth; fi
echo "Done."
