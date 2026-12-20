//@ pragma IconTheme Adwaita
// Tide's small pop-ups, in one Quickshell process: run with  qs -c tide
//   Osd.qml        volume / brightness / mic pill
//   PowerMenu.qml  power menu (Waybar's power button)
//   QuickSettings.qml  quick settings (the bar's system icons)
//   Notifications.qml  notification pop-ups and history (instead of swaync); NotificationCard.qml
// Look comes from Tide.qml, generated from ~/.config/tide/tide.toml.

import QtQuick
import Quickshell

ShellRoot {
    Notifications { id: notes; panelOpen: quick.open }
    QuickSettings { id: quick; notes: notes }
    Osd { quiet: quick.open }      // the panel's own sliders show the level while it is open
    PowerMenu {}
}
