//@ pragma IconTheme Adwaita
// Tide's small pop-ups, in one Quickshell process: run with  qs -c tide
// (Hyprland starts it through hypr/scripts/qs-keep.sh, which restarts it if it dies)
//   Osd.qml        volume / brightness / mic pill
//   PowerMenu.qml  power menu (quick settings' power button, Super+M, the power key)
//   BatteryWatch.qml  low-battery warnings at 20, 10 and 5 %
//   Privacy.qml    which of the mic, camera and screen are in use, for the bar
//   QuickSettings.qml  quick settings (the bar's system icons)
//   Glance.qml     calendar, weather and system rings (the bar's clock)
//   Notifications.qml  notification pop-ups and history; NotificationCard.qml
//   BarHover.qml   with a panel open, hovering another bar block opens its panel instead;
//                  the spectrum beside the song (Spectrum.qml: cava, on Spotify's sound only)
// Look comes from Tide.qml, generated from ~/.config/tide/tide.toml.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // tide/apply.py --reload: pick up a new gen/Tide.qml (token changes), keeping state
    IpcHandler { target: "shell"; function reload(): void { Quickshell.reload(false); } }
    Notifications { id: notes; panelOpen: quick.open; sharing: privacy.sharing; onShowAll: if (!quick.open) quick.toggle() }
    // One panel at a time, as with macOS's menus
    QuickSettings { id: quick; notes: notes; onOpenChanged: if (open) { glance.close(); power.open = false; } }
    Glance { id: glance; bar: bar; onOpenChanged: if (open) { quick.close(); power.open = false; } }
    Osd { quiet: quick.open }      // the panel's own sliders show the level while it is open
    PowerMenu { id: power; onOpenChanged: if (open) { quick.close(); glance.close(); } }
    Capture { id: capture; onOpenChanged: if (open) { quick.close(); glance.close(); power.open = false; } }
    BatteryWatch {}
    Privacy { id: privacy }
    BarHover {
        id: bar
        quick: quick; glance: glance; power: power
    }

}
