// The bar while a panel is open, as with macOS's menu bar: a clear strip over the bar lights
// the block that opened the panel (the clock, the next meeting, the graphs, or battery and
// quick settings), and moving the pointer onto another of those blocks opens its panel instead.
// Clicking the open panel's block closes it, and the block stays lit, as hovered, until the
// pointer leaves it: Waybar can't see the pointer until the strip goes, and lights its hover a
// frame or two late, so letting go at once made the block flicker. Everything else in the bar
// (workspaces, the app tray, the alert icons) still reaches Waybar.
//   Waybar takes no outside requests to restyle a block, so the light is drawn here, in
//   Waybar's hover colour and shape (5 px from the top, 28 tall, radius 7), at the blocks'
//   places, measured from the bar (keep them in step with waybar/style.css and config.jsonc):
//   - the centre: the clock, 2 px, then the next meeting, centred together, so the clock moves
//     as the meeting's text changes. Their texts come from the scripts that write them
//     (tide-clock.txt, tide-meeting-label.txt) and are measured here in the bar's font; Qt
//     measures it 2.75 % wider than Waybar (Pango) draws it, hence `textScale`. The clock is its
//     text plus 20 px; the meeting, its text plus 40 (padding and the ring).
//   - the right: the power mode, battery and quick settings end 8 px from the edge, 32 px an
//     icon (more when the battery shows its percentage); the graphs are the 70 px before them,
//     2 px apart. The power menu has no block of its own: it opens from quick settings, in the
//     same corner, which stays lit.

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
    // the block a click just closed, still under the pointer (see above)
    property string linger: ""
    onCurrentChanged: if (current !== "") linger = ""
    // the block to light: power's menu lights quick settings only when it opened from there
    readonly property string lit: current === "power" ? (power.atCorner ? "quick" : "") : (current || linger)
    property string shown: ""                         // keeps its place while the light fades out
    onLitChanged: if (lit) shown = lit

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
    readonly property real textScale: 0.9725
    readonly property real clockWidth: Math.round((mDate.advanceWidth + mTime.advanceWidth) * textScale) + 20
    readonly property real meetingWidth: meetingParts[0] ? Math.round((mTitle.advanceWidth + mLeft.advanceWidth) * textScale) + 40 : 0
    readonly property real centreWidth: clockWidth + (meetingWidth ? 2 + meetingWidth : 0)

    // ---- the right: battery's percentage shows at 25 % and below (config.jsonc) ----------
    readonly property var battery: UPower.displayDevice
    readonly property real batteryPct: { const p = battery ? battery.percentage : 100; return p <= 1 ? p * 100 : p; }
    readonly property bool batteryLow: !!battery && battery.isLaptopBattery && Math.round(batteryPct) <= 25
                                       && battery.state !== UPowerDeviceState.FullyCharged
    TextMetrics { id: mPct; font.family: "Noto Sans"; font.pixelSize: 13; font.weight: 500; text: " " + Math.round(bh.batteryPct) + "%" }
    readonly property bool hasBattery: !!battery && battery.isLaptopBattery      // vega has none
    // the power mode's icon shows beside the battery unless it's balanced
    readonly property bool modeShown: PowerProfiles.profile !== PowerProfile.Balanced
    readonly property real controlsWidth: 32 * (1 + (hasBattery ? 1 : 0) + (modeShown ? 1 : 0))
                                          + (batteryLow ? Math.ceil(mPct.advanceWidth) : 0)

    PanelWindow {
        id: strip
        visible: bh.current !== "" || bh.linger !== "" || light.opacity > 0
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; left: true; right: true }
        implicitHeight: bh.barHeight
        exclusionMode: ExclusionMode.Ignore                 // over the bar, not below it
        color: "transparent"
        function zone(n) { return ({ calendar: zClock, meeting: zMeeting, system: zGraphs, quick: zQuick })[n] || null; }
        // while lingering, only that block takes the pointer; the rest of the bar is Waybar's
        mask: bh.current !== "" ? allZones : lingerZone
        Region { id: allZones; Region { item: zClock } Region { item: zMeeting } Region { item: zGraphs } Region { item: zQuick } }
        Region { id: lingerZone; item: strip.zone(bh.linger) }
        WlrLayershell.namespace: "tide-barhover"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        // the open panel's block, lit as Waybar lights a hovered one; fading over the same
        // 120 ms as Waybar's hover fades out (waybar/style.css), so the two cross-fade
        Rectangle {
            id: light
            readonly property Item block: strip.zone(bh.shown)
            opacity: bh.lit !== "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 120 } }
            visible: block !== null
            x: block ? block.x : 0; width: block ? block.width : 0
            y: 5; height: 28; radius: 7
            color: Tide.hilite
        }
        Zone { id: zClock;  name: "calendar"; x: Math.floor((strip.width - bh.centreWidth) / 2); width: bh.clockWidth }
        Zone { id: zMeeting; name: "meeting"; x: zClock.x + zClock.width + 2; width: bh.meetingWidth; visible: width > 0 }
        Zone { id: zQuick;  name: "quick";    x: strip.width - 8 - width; width: bh.controlsWidth }
        Zone { id: zGraphs; name: "system";   x: zQuick.x - 2 - width; width: 70 }
    }

    component Zone: Item {
        id: z
        property string name
        height: bh.barHeight
        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor
                       onHoveredChanged: if (!hovered && bh.linger === z.name) bh.linger = "";
                                         else if (hovered && bh.current !== "") bh.pick(z.name) }
        TapHandler {
            onTapped: {
                if (bh.current !== z.name) { bh.linger = ""; bh.pick(z.name); return; }
                bh.linger = hover.hovered ? z.name : "";
                bh.closeCurrent();
            }
        }
    }
}
