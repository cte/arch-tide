# Not when Hyprland is already up (vega runs it as a user service: a login on tty1 must stay a shell).
if [ -z "$WAYLAND_DISPLAY" ] && [ "$XDG_VTNR" = 1 ] && ! pgrep -x Hyprland >/dev/null; then
  # start-hyprland runs Hyprland under its watchdog (the supported way; plain
  # "Hyprland" warns that it was launched without it)
  exec start-hyprland
fi
