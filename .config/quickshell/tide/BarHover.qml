// Hover to switch between the bar's panels, as with macOS's menus: while quick settings,
// a glance page or the power menu is open, moving the pointer onto another of those blocks in the
// bar opens its panel instead. Waybar reports no hover, so while a panel is open a clear
// strip over the bar watches the four blocks (everything between them still reaches
// Waybar: workspaces, the app tray). Clicking the open panel's block closes it, as before.
//   Spans, measured on this bar (40 px tall): the clock and graphs are the centre ±115 px,
//   the clock up to centre +42 (its text's width moves that by a few px); power,
//   the last 46 px; the controls block ends 70 px from the right edge and takes about 31 px
//   per icon, counted from the optional icons showing (shell.qml passes the count).
//   While a panel is open, scrolling over the volume icon doesn't reach Waybar; the panel
//   has its own slider.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: bh
    required property var quick
    required property var glance
    required property var power
    property int controlIcons: 7
    readonly property int barHeight: 40
    readonly property string current: quick.open ? "quick" : glance.open ? glance.page : power.open ? "power" : ""

    function pick(which) {
        if (which === current) return;
        if (which === "quick") quick.toggle();
        else if (which === "calendar" || which === "system") glance.toggle(which);
        else power.toggle(true);
    }
    function closeCurrent() {
        if (current === "quick") quick.close();
        else if (current === "calendar" || current === "system") glance.close();
        else if (current === "power") power.open = false;
    }

    PanelWindow {
        id: strip
        visible: bh.current !== ""
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; left: true; right: true }
        implicitHeight: bh.barHeight
        exclusionMode: ExclusionMode.Ignore                 // over the bar, not below it
        color: "transparent"
        mask: Region { Region { item: zClock } Region { item: zGraphs } Region { item: zQuick } Region { item: zPower } }
        WlrLayershell.namespace: "tide-barhover"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Zone { id: zClock;  name: "calendar"; x: strip.width / 2 - 115; width: 157 }
        Zone { id: zGraphs; name: "system";   x: strip.width / 2 + 42; width: 73 }
        Zone { id: zQuick;  name: "quick";  x: strip.width - 70 - width; width: bh.controlIcons * 31 + 4 }
        Zone { id: zPower;  name: "power";  x: strip.width - 46; width: 46 }
    }

    component Zone: Item {
        id: z
        property string name
        height: bh.barHeight
        HoverHandler { cursorShape: Qt.PointingHandCursor
                       onHoveredChanged: if (hovered) bh.pick(z.name) }
        TapHandler { onTapped: if (bh.current === z.name) bh.closeCurrent(); else bh.pick(z.name) }
    }
}
