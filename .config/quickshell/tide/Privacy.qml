// Privacy indicators: the bar shows which of the microphone, camera and screen are in use,
// one coloured icon each (macOS collapses them into a single dot; this keeps them apart), with
// the apps named in the tooltip. Waybar's custom/privacy asks for them over IPC (bar) and is
// signalled (SIGRTMIN+11) whenever they change.
//   Microphone: a PipeWire capture stream from an app (not one recording a speaker's monitor).
//   Camera:     a PipeWire video capture stream, or any process holding /dev/video* open
//               (Chrome and most apps open the camera directly). inotifywait reports opens and
//               closes, so nothing polls.
//   Screen:     xdg-desktop-portal-hyprland's screencast node, present only while sharing.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Scope {
    id: priv

    // Binding the stream nodes makes their properties (media.class, application name) readable.
    PwObjectTracker { objects: Pipewire.nodes.values.filter(n => n.isStream) }

    function appOf(n) {
        const p = n.properties || {};
        return p["application.name"] || p["application.process.binary"] || n.description || n.name || "An app";
    }
    function uniq(a) { return a.filter((x, i) => a.indexOf(x) === i); }
    function streams(cls) {
        return Pipewire.nodes.values.filter(n => n.isStream && n.properties
            && n.properties["media.class"] === cls && n.properties["stream.capture.sink"] !== "true");
    }

    readonly property var micApps: uniq(streams("Stream/Input/Audio").map(appOf))
    readonly property var pwCamApps: streams("Stream/Input/Video").map(appOf)
    readonly property bool sharing: Pipewire.nodes.values.some(n => (n.name || "").startsWith("xdph-streaming"))
    property var v4lApps: []
    readonly property var camApps: uniq(pwCamApps.concat(v4lApps))

    // ---- the camera, opened directly ---------------------------------------------------
    Process {
        running: true
        command: ["sh", "-c", "ls /dev/video* >/dev/null 2>&1 || exec sleep infinity; "
                            + "exec inotifywait -m -q -e open -e close /dev/video*"]
        stdout: SplitParser { onRead: camCheck.restart() }
    }
    Timer { id: camCheck; interval: 400; onTriggered: camUsers.running = true }
    Component.onCompleted: camUsers.running = true
    Process {
        id: camUsers
        // PipeWire and WirePlumber open the device for their own clients, which show above.
        command: ["sh", "-c", "for p in $(fuser /dev/video* 2>/dev/null | tr -cs '0-9' ' '); do "
                            + "cat /proc/$p/comm 2>/dev/null; done | grep -vxE 'pipewire|wireplumber' | sort -u"]
        stdout: StdioCollector {
            onStreamFinished: priv.v4lApps = text.split("\n").filter(s => s)
        }
    }

    // ---- what the bar shows ------------------------------------------------------------
    function span(color, glyph) {
        return "<span color='" + color + "'>" + String.fromCodePoint(glyph) + "</span>";
    }
    readonly property string barJson: {
        const icons = [], tips = [];
        if (micApps.length) { icons.push(span(Tide.warn, 0xE118)); tips.push("Microphone in use: " + micApps.join(", ")); }
        if (camApps.length) { icons.push(span(Tide.ok, 0xE1A5));   tips.push("Camera in use: " + camApps.join(", ")); }
        if (sharing)        { icons.push(span(Tide.crit, 0xE14F)); tips.push("Your screen is being shared"); }
        return JSON.stringify({ text: icons.join(" "), class: icons.length ? "on" : "off", tooltip: tips.join("\n") });
    }
    onBarJsonChanged: tell.restart()
    Timer { id: tell; interval: 250; onTriggered: Quickshell.execDetached(["pkill", "-RTMIN+11", "-x", "waybar"]) }

    IpcHandler {
        target: "privacy"
        function bar(): string { return priv.barJson; }
    }
}
