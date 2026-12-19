if [ -z "$WAYLAND_DISPLAY" ] && [ "$XDG_VTNR" = 1 ]; then
  # start-hyprland runs Hyprland under its watchdog (the supported way; plain
  # "Hyprland" warns that it was launched without it)
  exec start-hyprland
fi
