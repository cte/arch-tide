// The bar's panel blocks, as with macOS's menu bar: the clock, the next meeting, what's playing,
// the graphs, and battery with quick settings each open a panel, and Tide, not Waybar, answers
// the pointer on them. A clear strip over each bar holds the five blocks. It lights a block on hover and keeps
// the open panel's block lit, both at once, with no fade; while a panel is open, moving onto
// another of the blocks opens its panel instead, and clicking the open panel's block closes it.
// Waybar used to light their hover itself, and every open and close passed the light between
// the two programs, which never quite meet: the block blinked or flashed brighter for a frame.
// Everything else in the bar (workspaces, the app drawer, the alert icons) is still Waybar's. The strip stands aside for fullscreen windows, as the bar does.
//   The light is Waybar's hover colour and shape (5 px from the top, 28 tall, radius 7), at the
//   blocks' places, measured from the bar (keep them in step with waybar/style.css and
//   config.jsonc):
//   - the centre: the clock, 2 px, then the next meeting, centred together, so the clock moves
//     as the meeting's text changes. Their texts come from the scripts that write them
//     (tide-clock.txt, tide-meeting-label.txt) and are measured here in the bar's font; Qt
//     measures it 2.75 % wider than Waybar (Pango) draws it, hence `textScale`; Pango rounds
//     each label up to a whole pixel. The clock is its
//     text plus 20 px; the meeting, its text plus 40 (padding and the ring).
//   - the right: the power mode, battery and quick settings end 8 px from the edge, 32 px an
//     icon (more when the battery shows its percentage); the graphs are the 70 px before them,
//     2 px apart. Scrolling there sets the volume, as it did in Waybar. What's playing comes
//     just before the graphs, 2 px apart, as wide as nowplaying.py says (tide-nowplaying-
//     label.txt, measured with Pango as Waybar lays it out); middle-click plays or pauses.
//     The album art, 18 px, covers its music icon (16 px, 8 px in), dimmed while paused as
//     the icon is. While it plays, the spectrum (Spectrum.qml) fills the room nowplaying.py
//     leaves between the art and the title. The power menu has no block of its own: it opens from quick settings, in
//     the same corner, which stays lit.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland
import Quickshell.Widgets

Scope {
    id: bh
    required property var quick
    required property var glance
    required property var power
    readonly property int barHeight: 40
    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR")
    // the open panel, by the block that opens it (glance's pages are named for theirs)
    readonly property string current: quick.open ? "quick" : glance.open ? glance.page : power.open ? "power" : ""
    readonly property var glancePages: ["calendar", "meeting", "music", "system"]
    // the open panel's block: power's menu lights quick settings only when it opened from there
    readonly property string lit: current === "power" ? (power.atCorner ? "quick" : "") : current

    function pick(which) {
        if (which === current) return;
        if (which === "quick") quick.toggle();
        else if (glancePages.includes(which)) glance.toggle(which);
    }
    function closeCurrent() {
        if (current === "quick") quick.close();
        else if (glancePages.includes(current)) glance.close();
        else if (current === "power") power.open = false;
    }

    // ---- the centre: clock, then the next meeting (waybar/style.css) --------------------
    FileView { id: clockFile;   path: bh.run + "/tide-clock.txt";         printErrors: false
               watchChanges: true; onFileChanged: reload() }
    FileView { id: meetingFile; path: bh.run + "/tide-meeting-label.txt"; printErrors: false
               watchChanges: true; onFileChanged: reload() }
    // "text<TAB>text<TAB>width": the width is Pango's, as Waybar lays the label out
    // (waybar/scripts/textwidth.py); without it, Qt's measure, scaled to Pango's.
    function parts(f) { const t = f.loaded ? f.text().trim().split("\t") : []; return t.length >= 2 ? t : ["", ""]; }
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
    function textWidth(p, a, b) { return +p[2] > 0 ? +p[2] : Math.ceil((a.advanceWidth + b.advanceWidth) * textScale); }
    readonly property real clockWidth: textWidth(clockParts, mDate, mTime) + 20
    readonly property real meetingWidth: meetingParts[0] ? textWidth(meetingParts, mTitle, mLeft) + 40 : 0
    // With no meeting, the meeting group stays in Waybar's row: 1px wide (the ring's empty
    // box), 2px from the clock.
    readonly property real centreWidth: clockWidth + 2 + (meetingWidth || 1)

    // ---- the right: what's playing, its width from nowplaying.py (0: nothing) -----------
    FileView { id: musicFile;   path: bh.run + "/tide-nowplaying-label.txt"; printErrors: false
               watchChanges: true; onFileChanged: reload() }
    readonly property var musicParts: musicFile.loaded ? musicFile.text().trim().split("\t") : []
    readonly property real musicWidth: { const w = parseInt(musicParts[0]); return w > 0 ? w : 0; }
    // where nowplaying.py left room for the spectrum, from the block's left edge (0: no room)
    readonly property real spectrumX: { const x = parseInt(musicParts[1]); return x > 0 ? x : 0; }
    Spectrum { id: spectrum; on: bh.spectrumX > 0 && !!bh.glance.player && bh.glance.player.isPlaying }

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

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: strip
            required property var modelData
            screen: modelData
            readonly property var monitor: Hyprland.monitorFor(modelData)
            // panels open on the focused monitor; its strip shows their block lit
            readonly property bool focused: !!monitor && !!Hyprland.focusedMonitor && monitor.name === Hyprland.focusedMonitor.name
            property string hovered: ""
            readonly property Item litBlock: zone(hovered || (focused ? bh.lit : ""))
            visible: !(monitor && monitor.activeWorkspace && monitor.activeWorkspace.hasFullscreen)
            anchors { top: true; left: true; right: true }
            implicitHeight: bh.barHeight
            exclusionMode: ExclusionMode.Ignore                 // over the bar, not below it
            color: "transparent"
            function zone(n) { return ({ calendar: zClock, meeting: zMeeting, music: zMusic, system: zGraphs, quick: zQuick })[n] || null; }
            mask: Region { Region { item: zClock } Region { item: zMeeting } Region { item: zMusic } Region { item: zGraphs } Region { item: zQuick } }
            WlrLayershell.namespace: "tide-barhover"
            WlrLayershell.layer: WlrLayer.Top                  // in front of Waybar: hypr/hyprland.lua
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Rectangle {
                visible: strip.litBlock !== null
                x: visible ? strip.litBlock.x : 0; width: visible ? strip.litBlock.width : 0
                y: 5; height: 28; radius: 7
                color: Tide.hilite
            }
            Zone { id: zClock;   strip: strip; name: "calendar"; x: Math.floor((strip.width - bh.centreWidth) / 2); width: bh.clockWidth }
            Zone { id: zMeeting; strip: strip; name: "meeting";  x: zClock.x + zClock.width + 2; width: bh.meetingWidth; visible: width > 0 }
            Zone { id: zQuick;   strip: strip; name: "quick";    x: strip.width - 8 - width; width: bh.controlsWidth
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: e => Quickshell.execDetached(e.angleDelta.y > 0
                        ? ["wpctl", "set-volume", "-l", "1", "@DEFAULT_AUDIO_SINK@", "5%+"]
                        : ["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"])
                }
            }
            Zone { id: zGraphs;  strip: strip; name: "system";   x: zQuick.x - 2 - width; width: 70 }
            Zone { id: zMusic;   strip: strip; name: "music";    x: zGraphs.x - 2 - width; width: bh.musicWidth; visible: width > 0
                ClippingRectangle {     // the album art, over Waybar's music icon
                    id: artBox
                    readonly property var player: bh.glance.player
                    visible: art.status === Image.Ready
                    x: 7; y: 10; width: 18; height: 18; radius: 4         // the bar's middle; covers the 16 px icon
                    color: "transparent"
                    opacity: player && player.isPlaying ? 1 : 0.6
                    Image { id: art; anchors.fill: parent; asynchronous: true; fillMode: Image.PreserveAspectCrop
                            source: artBox.player ? artBox.player.trackArtUrl : ""; sourceSize { width: 36; height: 36 } }
                }
                TapHandler {
                    acceptedButtons: Qt.MiddleButton
                    onTapped: Quickshell.execDetached([Quickshell.env("HOME") + "/.config/waybar/scripts/nowplaying.py", "toggle"])
                }
            }
        }
    }

    // The spectrum, in a window of its own no bigger than it is: every frame redraws only that
    // much of the screen, not the whole strip and the blurred bar under it.
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: spec
            required property var modelData
            screen: modelData
            readonly property var monitor: Hyprland.monitorFor(modelData)
            visible: spectrum.on && !(monitor && monitor.activeWorkspace && monitor.activeWorkspace.hasFullscreen)
            anchors { top: true; right: true }
            // the blocks to the music's right, as in the strip above
            margins { top: 11; right: 8 + bh.controlsWidth + 2 + 70 + 2 + bh.musicWidth - bh.spectrumX - implicitWidth }
            implicitWidth: 18; implicitHeight: 16               // five 2px bars, 2px apart
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            mask: Region {}                                     // clicks go to the strip
            WlrLayershell.namespace: "tide-spectrum"
            WlrLayershell.layer: WlrLayer.Top                   // in front of the strip: hypr/hyprland.lua
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            Repeater {
                model: 5
                Rectangle {
                    required property int index
                    x: index * 4; width: 2; radius: 1
                    height: 2 + Math.round(spectrum.levels[index] * 28) / 2       // half pixels: real ones at 2x
                    y: (16 - height) / 2
                    color: Tide.accent
                }
            }
        }
    }

    component Zone: Item {
        id: z
        property string name
        property var strip
        height: bh.barHeight
        HoverHandler {
            onHoveredChanged: {
                if (hovered) { z.strip.hovered = z.name; if (bh.current !== "") bh.pick(z.name); }
                else if (z.strip.hovered === z.name) z.strip.hovered = "";
            }
        }
        TapHandler {
            acceptedButtons: z.name === "meeting" ? (Qt.LeftButton | Qt.RightButton) : Qt.LeftButton
            onTapped: if (bh.current === z.name) bh.closeCurrent(); else bh.pick(z.name)
        }
    }
}
