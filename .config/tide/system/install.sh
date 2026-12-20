#!/usr/bin/env bash
# System-wide pieces of Tide that live outside ~ (the boot splash has its own, in ../boot).
#   sudo ~/.config/tide/system/install.sh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run with sudo."; exit 1; }
HERE=$(dirname "$(readlink -f "$0")")

install -Dm644 "$HERE/logind-tide.conf" /etc/systemd/logind.conf.d/tide.conf
systemctl kill -s HUP systemd-logind      # re-reads its config; sessions are untouched
echo "Power key: opens the Tide power menu (logind ignores the short press)."
