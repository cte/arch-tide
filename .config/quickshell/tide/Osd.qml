// Volume / brightness pop-up: a small Tide glass pill at the top centre, just under the bar's
// clock, shown for a moment whenever a level changes, with the level as a number ("Muted"
// when muted). Not top right: notifications live there, and the pill would cover the newest.
//   Volume and mute:  follows PipeWire's default output (any change, from keys or the bar).
//   Microphone mute:  follows the default input's mute.
//   Output device:    names the new default output when it changes (headphones, Bluetooth).
//   Brightness:       Hyprland's brightness keys send an "osd\tbrightness" custom event
//                     after changing it; this reads the level back with brightnessctl.
//   Media keys:       play/pause, next and previous send "osd\tmedia\t<play|next|previous>"
//                     after playerctl acts; the pill shows the track that's now on.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Wayland

Scope {
    id: osd

    readonly property int holdMs: 1200        // how long the pill stays after the last change
    readonly property int pillWidth: 232
    readonly property int pillHeight: 44
    readonly property int topGap: 8           // below the bar, like notifications

    property string kind: "volume"            // volume | brightness | mic | output | media
    property string mediaWhat: "play"         // the media key pressed: play | next | previous
    property string label: ""                 // the output's name
    property real   level: 0                  // 0..1
    property bool   muted: false
    property bool   shown: false
    property bool   ready: false              // ignore the initial values PipeWire reports at start
    property bool   quiet: false              // set while quick settings is open

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [osd.sink, osd.source] }

    Timer { interval: 1500; running: true; onTriggered: osd.ready = true }
    Timer { id: hideTimer; interval: osd.holdMs; onTriggered: osd.shown = false }

    function show(k, l, m) {
        if (!ready || quiet) return;
        kind = k; level = Math.max(0, Math.min(1, l)); muted = m;
        shown = true;
        hideTimer.restart();
    }

    Connections {
        target: osd.sink ? osd.sink.audio : null
        function onVolumeChanged() { osd.show("volume", osd.sink.audio.volume, osd.sink.audio.muted); }
        function onMutedChanged()  { osd.show("volume", osd.sink.audio.volume, osd.sink.audio.muted); }
    }
    // A new default output: say which, so "why is there no sound" answers itself
    property var lastSink: null
    onSinkChanged: {
        if (sink && lastSink && sink !== lastSink) { label = sink.description || sink.nickname || sink.name; show("output", 1, false); }
        lastSink = sink;
    }
    Connections {
        target: osd.source ? osd.source.audio : null
        function onMutedChanged() { osd.show("mic", osd.source.audio.muted ? 0 : 1, osd.source.audio.muted); }
    }

    // Brightness: read it back after the keys change it. brightnessctl -e4 sets steps on a
    // perceptual curve, so show the level on that curve too (cur/max to the 1/4).
    Process {
        id: readBrightness
        command: ["brightnessctl", "-c", "backlight", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(",");
                const cur = parseInt(f[2]), max = parseInt(f[4]);
                if (max > 0) osd.show("brightness", Math.pow(cur / max, 0.25), false);
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "osd" && f[1] === "brightness") readBrightness.running = true;
            if (f[0] === "osd" && f[1] === "media") { osd.mediaWhat = f[2] || "play"; mediaRead.restart(); }
        }
    }

    // The player the keys went to: playerctl picks a playing one first, as here
    readonly property var player: {
        const ps = Mpris.players.values.filter(p => p.trackTitle);
        return ps.find(p => p.isPlaying) || ps[0] || null;
    }
    Timer {          // give the player a moment to switch track or state
        id: mediaRead
        interval: 300
        onTriggered: {
            const p = osd.player;
            if (!p) return;
            osd.label = p.trackTitle + (p.trackArtist ? " · " + p.trackArtist : "");
            osd.show("media", 1, !p.isPlaying);
        }
    }

    function glyph() {
        if (kind === "media") return mediaWhat === "next" ? 0xE160 : mediaWhat === "previous" ? 0xE15F : muted ? 0xE12E : 0xE13C;
        if (kind === "mic") return muted ? 0xE119 : 0xE118;
        if (kind === "output") return /bluez|headphone|headset/i.test(osd.sink ? osd.sink.name + osd.label : osd.label) ? 0xE0F1 : 0xE166;
        if (kind === "brightness") return level < 0.34 ? 0xE299 : level < 0.67 ? 0xE2B1 : 0xE178;
        if (muted || level === 0) return 0xE1AC;
        return level < 0.34 ? 0xE1A9 : level < 0.67 ? 0xE1AA : 0xE1AB;
    }

    PanelWindow {
        id: win
        visible: osd.shown
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true }                              // centred under the clock
        margins { top: osd.topGap }
        implicitWidth: osd.kind === "media" ? 340 : osd.pillWidth
        implicitHeight: osd.pillHeight
        exclusionMode: ExclusionMode.Normal                // below the bar, not over it
        color: "transparent"
        mask: Region {}                                    // never takes clicks
        WlrLayershell.namespace: "tide-osd"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Tide.glass
            border.color: Tide.edge
            border.width: 1

            Text {
                id: icon
                anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                width: 20
                horizontalAlignment: Text.AlignHCenter
                text: String.fromCodePoint(osd.glyph())
                color: osd.muted ? Tide.dim : Tide.fg
                font { family: Tide.iconFont; pixelSize: 18 }
            }

            // Level bar (the mic just shows on/off, so it gets a label instead)
            Rectangle {
                id: track
                visible: osd.kind !== "mic" && osd.kind !== "output" && osd.kind !== "media"
                anchors { left: icon.right; leftMargin: 14; right: value.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                height: 6
                radius: 3
                color: Tide.line
                Rectangle {
                    width: Math.max(parent.height, parent.width * osd.level)
                    visible: osd.level > 0
                    height: parent.height
                    radius: parent.radius
                    color: osd.muted ? Tide.dim : Tide.fg
                    Behavior on width { NumberAnimation { duration: Tide.fast; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
                }
            }
            Item {
                id: value
                visible: osd.kind !== "mic" && osd.kind !== "output" && osd.kind !== "media"
                anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                width: Math.max(30, valueText.implicitWidth)          // room for "100"
                height: valueText.implicitHeight
                Text {
                    id: valueText
                    anchors.right: parent.right
                    text: osd.muted ? "Muted" : Math.round(osd.level * 100)
                    color: osd.muted ? Tide.soft : Tide.fg
                    font { family: Tide.font; pixelSize: Tide.size; weight: Font.Medium; features: { "tnum": 1 } }
                }
            }
            Text {
                visible: osd.kind === "mic" || osd.kind === "output" || osd.kind === "media"
                anchors { left: icon.right; leftMargin: 14; right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: osd.kind === "output" || osd.kind === "media" ? osd.label : osd.muted ? "Microphone off" : "Microphone on"
                color: osd.muted && osd.kind !== "media" ? Tide.soft : Tide.fg
                font { family: Tide.font; pixelSize: Tide.size; weight: Font.Medium }
            }
        }
    }
}
