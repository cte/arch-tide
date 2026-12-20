//@ pragma IconTheme Adwaita
// Tide's small pop-ups, in one Quickshell process: run with  qs -c tide
//   Osd.qml        volume / brightness / mic pill
//   PowerMenu.qml  power menu (Waybar's power button)
//   QuickSettings.qml  quick settings (the bar's system icons)
//   Glance.qml     calendar, weather and system rings (the bar's clock)
//   Notifications.qml  notification pop-ups and history; NotificationCard.qml
// Look comes from Tide.qml, generated from ~/.config/tide/tide.toml.

import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    Notifications { id: notes; panelOpen: quick.open }
    QuickSettings { id: quick; notes: notes; onOpenChanged: if (open) glance.close() }
    Glance { id: glance; onOpenChanged: if (open) quick.close() }
    Osd { quiet: quick.open }      // the panel's own sliders show the level while it is open
    PowerMenu {}

    // The bar keeps the block that opened a panel highlighted while it's open, like macOS's
    // menu bar: the controls for quick settings, the clock and graphs for glance. Waybar
    // restyles itself when tide/gen/bar-state.css changes (reload_style_on_change; its
    // style.css imports the file). One file for both panels: they never open together.
    FileView { id: barState; path: Quickshell.env("HOME") + "/.config/tide/gen/bar-state.css"; preload: false; printErrors: false }
    function tellBar() {
        barState.setText(quick.open  ? "#controls { background: @hover; }\n"
                       : glance.open ? "#glance { background: @hover; }\n"
                       : "/* No panel open. Written by quickshell/tide/shell.qml */\n");
    }
    Connections { target: quick;  function onOpenChanged() { tellBar(); } }
    Connections { target: glance; function onOpenChanged() { tellBar(); } }
    Component.onCompleted: tellBar()
}
