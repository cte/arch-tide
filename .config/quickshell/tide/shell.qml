//@ pragma IconTheme Adwaita
// Tide's small pop-ups, in one Quickshell process: run with  qs -c tide
//   Osd.qml        volume / brightness / mic pill
//   PowerMenu.qml  power menu (Waybar's power button)
// Look comes from Tide.qml, generated from ~/.config/tide/tide.toml.

import QtQuick
import Quickshell

ShellRoot {
    Osd {}
    PowerMenu {}
}
