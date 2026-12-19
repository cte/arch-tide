// Power menu: a Tide glass panel like the Cmd+Tab switcher.
// Open/close: Hyprland custom event "power\ttoggle" (Waybar's power button sends it via
// ~/.config/waybar/scripts/power-menu.sh). Keys: Up/Down, Enter, Esc; or hover and click.
// Clicking outside the panel closes it.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: menu

    readonly property int panelWidth: 260
    readonly property int iconBox: 20

    property bool open: false
    property int  selected: 0
    property var  hoverOrigin: null    // hover selects only after the pointer really moves

    readonly property var actions: [
        { name: "Lock",      glyph: 0xF033E, cmd: ["loginctl", "lock-session"] },
        { name: "Sleep",     glyph: 0xF04B2, cmd: ["systemctl", "suspend"] },
        { name: "Log out",   glyph: 0xF0343, cmd: ["sh", "-c", "command -v hyprshutdown >/dev/null 2>&1 && exec hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"] },
        { name: "Restart",   glyph: 0xF0709, cmd: ["systemctl", "reboot"] },
        { name: "Shut down", glyph: 0xF0425, cmd: ["systemctl", "poweroff"] },
    ]

    function toggle() {
        if (open) { open = false; return; }
        selected = 0; hoverOrigin = null; open = true;
    }
    function run(i) {
        const a = actions[i];
        open = false;
        if (a) Quickshell.execDetached(a.cmd);
    }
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
            if (f[0] === "power" && f[1] === "toggle") menu.toggle();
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
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "tide-power"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        MouseArea { anchors.fill: parent; onClicked: menu.open = false }

        Rectangle {
            id: box
            anchors.centerIn: parent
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
                            anchors { left: glyph.right; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            text: row.modelData.name
                            color: row.isSel ? Tide.fg : Tide.soft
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
