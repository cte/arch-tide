//@ pragma IconTheme Adwaita
// Tide's small pop-ups, in one Quickshell process: run with  qs -c tide
// (Hyprland starts it through hypr/scripts/qs-keep.sh, which restarts it if it dies)
//   Osd.qml        volume / brightness / mic pill
//   PowerMenu.qml  power menu (Waybar's power button)
//   BatteryWatch.qml  low-battery warnings at 20, 10 and 5 %
//   Privacy.qml    which of the mic, camera and screen are in use, for the bar
//   QuickSettings.qml  quick settings (the bar's system icons)
//   Glance.qml     calendar, weather and system rings (the bar's clock)
//   Notifications.qml  notification pop-ups and history; NotificationCard.qml
//   BarHover.qml   with a panel open, hovering another bar block opens its panel instead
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
    Glance { id: glance; onOpenChanged: if (open) { quick.close(); power.open = false; } }
    Osd { quiet: quick.open }      // the panel's own sliders show the level while it is open
    PowerMenu { id: power; onOpenChanged: if (open) { quick.close(); glance.close(); } }
    Capture { id: capture; onOpenChanged: if (open) { quick.close(); glance.close(); power.open = false; } }
    BatteryWatch {}
    Privacy { id: privacy }
    BarHover {
        quick: quick; glance: glance; power: power
        // the controls block's icons: 7 always there, and the ones that come and go
        controlIcons: 7 + (privacy.micApps.length > 0 ? 1 : 0) + (privacy.camApps.length > 0 ? 1 : 0)
                      + (privacy.sharing ? 1 : 0) + (notes.quiet ? 1 : 0) + (quick.tsUp ? 1 : 0) + (quick.airplane ? 1 : 0)
    }

    // The bar keeps the block that opened a panel highlighted while it's open, like macOS's
    // menu bar: the controls for quick settings, the clock or graphs for glance's page, the power
    // button for the power menu. Waybar restyles itself when tide/gen/bar-state.css changes
    // (reload_style_on_change; its style.css imports the file).
    FileView { id: barState; path: Quickshell.env("HOME") + "/.config/tide/gen/bar-state.css"; preload: false; printErrors: false }
    function tellBar() {
        const lit = [];
        if (quick.open)  lit.push("#controls");
        if (glance.open) lit.push(glance.page === "system" ? "#image.load" : "#custom-clock");
        if (power.open)  lit.push("#power");
        barState.setText(lit.length ? lit.join(", ") + " { background: @hover; }\n"
                                      // the power icon is dim at rest and brightens on hover
                                      + (power.open ? "#power #custom-power { color: @fg; }\n" : "")
                                    : "/* No panel open. Written by quickshell/tide/shell.qml */\n");
    }
    Connections { target: quick;  function onOpenChanged() { tellBar(); } }
    Connections { target: glance; function onOpenChanged() { tellBar(); } function onPageChanged() { tellBar(); } }
    Connections { target: power;  function onOpenChanged() { tellBar(); } }
    Component.onCompleted: tellBar()
}
