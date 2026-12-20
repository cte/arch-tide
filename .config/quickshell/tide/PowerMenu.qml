// Power menu: a Tide glass panel like the Cmd+Tab switcher.
// Open/close: Hyprland custom event "power\ttoggle" (Super+M, the power key) opens it in the
// middle of the screen; Waybar's power button sends "power\ttoggle\tbar" (scripts/power-menu.sh)
// and it drops from the button like the other bar panels. Keys: Up/Down, Enter, Esc; or hover and click.
// Clicking outside the panel closes it. Log out, Restart and Shut down end the session, so they
// take a second press (Enter or click) within a few seconds, then close apps gracefully first
// with hyprshutdown, which waits for each app and shows any that won't quit.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: menu

    readonly property int panelWidth: 260
    readonly property int iconBox: 20

    property bool open: false
    property bool atBar: false             // opened from the bar's power button
    property int  selected: 0
    property var  hoverOrigin: null    // hover selects only after the pointer really moves

    // hyprshutdown closes every app gracefully, then exits Hyprland and runs --post-cmd.
    function ending(label, post) {
        const args = ["hyprshutdown", "-t", label];
        if (post) args.push("-p", post);
        return ["sh", "-c", "command -v hyprshutdown >/dev/null 2>&1 && exec \"$@\" || hyprctl dispatch 'hl.dsp.exit()'", "sh"].concat(args);
    }
    readonly property var actions: [
        { name: "Lock",      glyph: 0xE10B, cmd: ["loginctl", "lock-session"] },
        { name: "Sleep",     glyph: 0xE11E, cmd: ["systemctl", "suspend"] },
        { name: "Log out",   glyph: 0xE10E, confirm: "Press again to log out",   cmd: ending("Logging out…", "") },
        { name: "Restart",   glyph: 0xE149, confirm: "Press again to restart",   cmd: ending("Restarting…", "systemctl reboot") },
        { name: "Shut down", glyph: 0xE140, confirm: "Press again to shut down", cmd: ending("Shutting down…", "systemctl poweroff") },
    ]
    property int armed: -1                 // the row waiting for its second press

    function toggle(fromBar) {
        if (open) { open = false; return; }
        atBar = !!fromBar;
        selected = 0; armed = -1; hoverOrigin = null; open = true;
    }
    function run(i) {
        const a = actions[i];
        if (!a) return;
        if (a.confirm && armed !== i) { armed = i; selected = i; disarm.restart(); return; }
        armed = -1;
        open = false;
        Quickshell.execDetached(a.cmd);
    }
    onSelectedChanged: if (selected !== armed) armed = -1
    onOpenChanged: if (!open) armed = -1
    Timer { id: disarm; interval: 4000; onTriggered: menu.armed = -1 }
    function hoverMoved(x, y) {
        if (hoverOrigin === true) return true;
        if (hoverOrigin === null) { hoverOrigin = Qt.point(x, y); return false; }
        if (Math.abs(x - hoverOrigin.x) + Math.abs(y - hoverOrigin.y) > 4) { hoverOrigin = true; return true; }
        return false;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "power" && f[1] === "toggle") menu.toggle(f[2] === "bar");
        }
    }

    PanelWindow {
        visible: menu.open
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Normal               // below the bar, which stays clickable
        color: "transparent"
        WlrLayershell.namespace: "tide-power"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        MouseArea { anchors.fill: parent; onClicked: menu.open = false }

        Rectangle {
            id: box
            // From the bar: under the power button, at the right edge like quick settings
            x: menu.atBar ? parent.width - width - 12 : Math.round((parent.width - width) / 2)
            y: menu.atBar ? 8 : Math.round((parent.height - height) / 2)
            width: menu.panelWidth
            height: list.height + Tide.pad * 2
            radius: Tide.radiusPanel
            color: Tide.glass
            border.color: Tide.edge
            border.width: 1
            focus: true

            Keys.onPressed: (ev) => {
                const n = menu.actions.length;
                if (ev.key === Qt.Key_Escape) menu.open = false;
                else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab) menu.selected = (menu.selected + 1) % n;
                else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab) menu.selected = (menu.selected - 1 + n) % n;
                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) menu.run(menu.selected);
                else return;
                ev.accepted = true;
            }

            MouseArea { anchors.fill: parent }   // clicks on the panel don't close it

            Rectangle {
                x: Tide.pad
                y: Tide.pad + menu.selected * Tide.rowHeight
                width: box.width - Tide.pad * 2
                height: Tide.rowHeight
                radius: Tide.radiusRow
                color: Tide.hilite
                Behavior on y { NumberAnimation { duration: Tide.fast; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
            }

            Column {
                id: list
                x: Tide.pad; y: Tide.pad
                width: box.width - Tide.pad * 2
                Repeater {
                    model: menu.actions
                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool isSel: index === menu.selected
                        width: list.width
                        height: Tide.rowHeight

                        Text {
                            id: glyph
                            anchors { left: parent.left; leftMargin: Tide.inset; verticalCenter: parent.verticalCenter }
                            width: menu.iconBox
                            horizontalAlignment: Text.AlignHCenter
                            text: String.fromCodePoint(row.modelData.glyph)
                            color: Tide.fg
                            opacity: row.isSel ? 1.0 : 0.85
                            font { family: Tide.iconFont; pixelSize: 17 }
                        }
                        Text {
                            readonly property bool isArmed: row.index === menu.armed
                            anchors { left: glyph.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            text: isArmed ? row.modelData.confirm : row.modelData.name
                            color: isArmed ? Tide.warn : row.isSel ? Tide.fg : Tide.soft
                            font { family: Tide.font; pixelSize: Tide.size; weight: Font.Medium }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: (m) => {
                                const p = mapToItem(null, m.x, m.y);
                                if (menu.hoverMoved(p.x, p.y)) menu.selected = row.index;
                            }
                            onClicked: menu.run(row.index)
                        }
                    }
                }
            }
        }
    }
}
