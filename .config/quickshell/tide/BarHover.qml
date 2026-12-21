// Hover to switch between the bar's panels, as with macOS's menus: while quick settings,
// a glance page or the power menu is open, moving the pointer onto another of those blocks in the
// bar opens its panel instead. Waybar reports no hover, so while a panel is open a clear
// strip over the bar watches the three blocks (everything between them still reaches
// Waybar: workspaces, the app tray, the alert icons). Clicking the open
// panel's block closes it, as before.
//   Spans, from waybar/style.css and config.jsonc (keep them in step): the centre holds the
//   clock then the next meeting, centred together, both opening the calendar; the clock moves
//   as the meeting's text changes. Their texts come from the scripts that write them (tide-clock.txt,
//   tide-meeting-label.txt) and are measured here in the bar's font. On the right, the power
//   mode, battery and quick settings end 8 px from the edge, 31 px an icon (more when the
//   battery shows its percentage); the graphs are the 72 px before them. The power menu has no
//   block of its own: it opens from quick settings, in the same corner.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland

Scope {
    id: bh
    required property var quick
    required property var glance
    required property var power
    readonly property int barHeight: 40
    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR")
    // the open panel, by the block that opened it ("meeting" is the calendar opened from it)
    readonly property string current: quick.open ? "quick"
        : glance.open ? (glance.page === "calendar" && glance.opener === "meeting" ? "meeting" : glance.page)
        : power.open ? "power" : ""

    function pick(which) {
        if (which === current) return;
        if (which === "quick") quick.toggle();
        else if (which === "meeting" && glance.open && glance.page === "calendar") glance.opener = "meeting";
        else if (which === "calendar" && glance.open && glance.page === "calendar") glance.opener = "clock";
        else if (which === "meeting") glance.toggle("calendar", "meeting");
        else if (which === "calendar" || which === "system") glance.toggle(which);
    }
    function closeCurrent() {
        if (current === "quick") quick.close();
        else if (current === "calendar" || current === "meeting" || current === "system") glance.close();
        else if (current === "power") power.open = false;
    }

    // ---- the centre: clock, then the next meeting (waybar/style.css) --------------------
    FileView { id: clockFile;   path: bh.run + "/tide-clock.txt";         printErrors: false }
    FileView { id: meetingFile; path: bh.run + "/tide-meeting-label.txt"; printErrors: false }
    Timer {                                                     // the texts change by the minute
        interval: 1000; repeat: true; running: strip.visible; triggeredOnStart: true
        onTriggered: { clockFile.reload(); meetingFile.reload(); }
    }
    function parts(f) { const t = f.loaded ? f.text().split("\t") : []; return t.length === 2 ? t : ["", ""]; }
    readonly property var clockParts: parts(clockFile)
    readonly property var meetingParts: parts(meetingFile)
    TextMetrics { id: mDate;  font: barFont.font; text: bh.clockParts[0] }
    TextMetrics { id: mTime;  font: barNum.font;  text: bh.clockParts[1] }
    TextMetrics { id: mTitle; font: barFont.font; text: bh.meetingParts[0] + "  " }
    TextMetrics { id: mLeft;  font: barNum.font;  text: bh.meetingParts[1] }
    Text { id: barFont; visible: false; font.family: "NotoSans Nerd Font Propo"; font.pixelSize: 13; font.weight: 500 }
    Text { id: barNum;  visible: false; font.family: barFont.font.family; font.pixelSize: 13; font.weight: 500; font.features: { "tnum": 1 } }
    // module padding 10 + 10; the meeting group: 8 + ring 16 + 6 + text + 8 + 2; 2 between
    readonly property real clockWidth: Math.ceil(mDate.advanceWidth + mTime.advanceWidth) + 20
    readonly property real meetingWidth: meetingParts[0] ? Math.ceil(mTitle.advanceWidth + mLeft.advanceWidth) + 40 + 2 : 0

    // ---- the right: battery's percentage shows at 25 % and below (config.jsonc) ----------
    readonly property var battery: UPower.displayDevice
    readonly property real batteryPct: { const p = battery ? battery.percentage : 100; return p <= 1 ? p * 100 : p; }
    readonly property bool batteryLow: !!battery && battery.isLaptopBattery && Math.round(batteryPct) <= 25
                                       && battery.state !== UPowerDeviceState.FullyCharged
    TextMetrics { id: mPct; font.family: "Noto Sans"; font.pixelSize: 13; font.weight: 500; text: " " + Math.round(bh.batteryPct) + "%" }
    readonly property bool hasBattery: !!battery && battery.isLaptopBattery      // vega has none
    // the power mode's icon shows beside the battery unless it's balanced
    readonly property bool modeShown: PowerProfiles.profile !== PowerProfile.Balanced
    readonly property real controlsWidth: 4 + 31 * (1 + (hasBattery ? 1 : 0) + (modeShown ? 1 : 0))
                                          + (batteryLow ? Math.ceil(mPct.advanceWidth) : 0)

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
        mask: Region { Region { item: zClock } Region { item: zMeeting } Region { item: zGraphs } Region { item: zQuick } }
        WlrLayershell.namespace: "tide-barhover"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Zone { id: zClock;  name: "calendar"; x: Math.round(strip.width / 2 - (bh.clockWidth + bh.meetingWidth) / 2); width: bh.clockWidth }
        Zone { id: zMeeting; name: "meeting"; x: zClock.x + zClock.width; width: bh.meetingWidth; visible: width > 0 }
        Zone { id: zQuick;  name: "quick";    x: strip.width - 8 - width; width: bh.controlsWidth }
        Zone { id: zGraphs; name: "system";   x: zQuick.x - 2 - width; width: 72 }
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
