// The capture bar, like macOS's Cmd+Shift+5: one place for every kind of capture.
// Open/close: the Cmd-position key + Shift + 5 (Hyprland sends "capture\ttoggle"), "capture"
// in the launcher, or qs -c tide ipc call capture toggle.
// Region, Window, Screen take a screenshot (hypr/scripts/capture.sh); Record region / Record
// screen start a recording (record.sh); Copy text is OCR (ocr.sh). The timer (Off, 3 s, 10 s)
// delays the shot or recording; a big countdown shows in the middle of the screen meanwhile.
// Keys: ←/→ or Tab, Enter, T cycles the timer, 1–6 pick directly, Esc closes.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: cap

    property bool open: false
    property int  selected: 0
    property int  delay: 0                 // seconds, kept between opens
    readonly property var delays: [0, 3, 10]
    property var  hoverOrigin: null
    readonly property string scripts: Quickshell.env("HOME") + "/.config/hypr/scripts/"
    readonly property var actions: [
        { name: "Region",        glyph: 0xE257, run: ["capture.sh", "region"] },
        { name: "Window",        glyph: 0xE426, run: ["capture.sh", "window"] },
        { name: "Screen",        glyph: 0xE11D, run: ["capture.sh", "screen"] },
        { name: "Record region", glyph: 0xE345, run: ["record.sh", "region"], gap: true },
        { name: "Record screen", glyph: 0xE483, run: ["record.sh", "screen"] },
        { name: "Copy text",     glyph: 0xE538, run: ["ocr.sh"], gap: true, noDelay: true },
    ]

    function toggle() {
        if (open) { open = false; return; }
        selected = 0; hoverOrigin = null; open = true;
    }
    function run(i) {
        const a = actions[i];
        if (!a) return;
        open = false;
        const args = [scripts + a.run[0]].concat(a.run.slice(1));
        if (!a.noDelay) args.push(String(delay));
        Quickshell.execDetached(args);
    }
    function cycleDelay() { delay = delays[(delays.indexOf(delay) + 1) % delays.length]; }
    function hoverMoved(x, y) {
        if (hoverOrigin === true) return true;
        if (hoverOrigin === null) { hoverOrigin = Qt.point(x, y); return false; }
        if (Math.abs(x - hoverOrigin.x) + Math.abs(y - hoverOrigin.y) > 4) { hoverOrigin = true; return true; }
        return false;
    }

    // ---- countdown (the scripts call it before a delayed capture)
    property int remaining: 0
    Timer { id: tick; interval: 1000; repeat: true; onTriggered: if (--cap.remaining <= 0) stop() }
    function countdown(seconds) { remaining = seconds; tick.restart(); }

    IpcHandler {
        target: "capture"
        function toggle(): void { cap.toggle(); }
        function countdown(seconds: int): void { cap.countdown(seconds); }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "capture" && f[1] === "toggle") cap.toggle();
        }
    }

    readonly property var screenNow: {
        const m = Hyprland.focusedMonitor;
        for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
        return Quickshell.screens[0];
    }

    PanelWindow {
        visible: cap.open
        screen: cap.screenNow
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "tide-capture"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        MouseArea { anchors.fill: parent; onClicked: cap.open = false }

        Rectangle {
            id: bar
            x: Math.round((parent.width - width) / 2)
            y: parent.height - height - 48
            width: tiles.width + Tide.pad * 2
            height: 84
            radius: Tide.radiusPanel
            color: Tide.glass
            border.color: Tide.edge
            border.width: 1
            focus: true

            Keys.onPressed: (ev) => {
                const n = cap.actions.length;
                if (ev.key === Qt.Key_Escape) cap.open = false;
                else if (ev.key === Qt.Key_Right || ev.key === Qt.Key_Tab) cap.selected = (cap.selected + 1) % n;
                else if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Backtab) cap.selected = (cap.selected - 1 + n) % n;
                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) cap.run(cap.selected);
                else if (ev.key === Qt.Key_T) cap.cycleDelay();
                else if (ev.key >= Qt.Key_1 && ev.key < Qt.Key_1 + n) cap.run(ev.key - Qt.Key_1);
                else return;
                ev.accepted = true;
            }
            MouseArea { anchors.fill: parent }       // clicks on the bar don't close it

            Row {
                id: tiles
                x: Tide.pad; anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: cap.actions
                    delegate: Row {
                        id: slot
                        required property var modelData
                        required property int index
                        spacing: 2
                        Rectangle {        // a divider before each new kind
                            visible: !!slot.modelData.gap
                            width: 1; height: 44; y: 12
                            color: Tide.edge
                        }
                        Item { visible: !!slot.modelData.gap; width: 4; height: 1 }
                        Rectangle {
                            readonly property bool isSel: slot.index === cap.selected
                            width: 106; height: 68
                            radius: Tide.radiusRow
                            color: isSel ? Tide.hilite : "transparent"
                            Behavior on color { ColorAnimation { duration: Tide.fast } }
                            Text {
                                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 12 }
                                text: String.fromCodePoint(slot.modelData.glyph)
                                color: slot.index >= 3 && slot.index <= 4 ? Tide.crit : Tide.fg
                                font { family: Tide.iconFont; pixelSize: 20 }
                            }
                            Text {
                                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                                text: slot.modelData.name
                                color: parent.isSel ? Tide.fg : Tide.soft
                                font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: (m) => {
                                    const p = mapToItem(null, m.x, m.y);
                                    if (cap.hoverMoved(p.x, p.y)) cap.selected = slot.index;
                                }
                                onClicked: cap.run(slot.index)
                            }
                        }
                    }
                }
                Rectangle { width: 1; height: 44; y: 12; color: Tide.edge }
                Item { width: 4; height: 1 }
                Rectangle {        // timer: Off, 3 s, 10 s
                    width: 70; height: 68
                    radius: Tide.radiusRow
                    color: timerMouse.containsMouse ? Tide.hilite : "transparent"
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 12 }
                        text: String.fromCodePoint(cap.delay ? 0xE1E0 : 0xE249)
                        color: cap.delay ? Tide.accent : Tide.dim
                        font { family: Tide.iconFont; pixelSize: 20 }
                    }
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                        text: cap.delay ? cap.delay + " s" : "No timer"
                        color: cap.delay ? Tide.accent : Tide.soft
                        font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
                    }
                    MouseArea { id: timerMouse; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor; onClicked: cap.cycleDelay() }
                }
            }
        }
    }

    // The countdown: a big number in the middle, gone before the capture happens.
    PanelWindow {
        visible: cap.remaining > 0
        screen: cap.screenNow
        implicitWidth: 140; implicitHeight: 140
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "tide-countdown"
        WlrLayershell.layer: WlrLayer.Overlay
        mask: Region {}                            // clicks go through
        Rectangle {
            anchors.fill: parent
            radius: 70
            color: Tide.glass
            border.color: Tide.edge; border.width: 1
            Text {
                anchors.centerIn: parent
                text: cap.remaining
                color: Tide.fg
                font { family: Tide.font; pixelSize: 56; weight: Font.DemiBold }
            }
        }
    }
}
