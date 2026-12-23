// The five small bars beside the song in the bar: what Spotify is playing, as a spectrum.
// cava does the listening (spectrum.conf) and runs only while `on`; BarHover.qml draws `levels`.
//   cava can't be told to follow one program, so it starts unconnected, and Spotify's stream is
//   linked to it here, again whenever either is new. A browser video or a call never moves the
//   bars. Unconnected it hears nothing; it never falls back to the microphone, and as a
//   listener of outputs (stream.capture.sink) it doesn't light the bar's microphone icon or
//   switch Bluetooth headphones to their call mode.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

Scope {
    id: sp
    property bool on: false
    property string player: "spotify"            // PipeWire's name for its stream
    readonly property string probe: "tide-spectrum"
    readonly property var silent: [0, 0, 0, 0, 0]
    property var levels: silent                  // 0-1, low notes first

    onOnChanged: { cava.running = on; if (!on) levels = silent; }
    Component.onCompleted: cava.running = on

    Process {
        id: cava
        command: ["cava", "-p", Quickshell.shellPath("spectrum.conf")]
        environment: ({ PIPEWIRE_AUTOCONNECT: "false",
                        PIPEWIRE_PROPS: "{ node.name=" + sp.probe + " node.autoconnect=false node.dont-fallback=true }" })
        stdout: SplitParser {
            onRead: line => {
                const f = line.split(";");
                if (sp.on && f.length > 5) sp.levels = f.slice(0, 5).map(v => Math.min(1, (parseInt(v) || 0) / 100));
            }
        }
        onExited: { sp.levels = sp.silent; if (sp.on) retry.restart(); }
    }
    Timer { id: retry; interval: 5000; onTriggered: cava.running = sp.on }      // PipeWire restarted, say

    function node(name) { return Pipewire.nodes.values.find(n => n.isStream && n.name === name) || null; }
    readonly property string pair: { const a = node(player), b = node(probe); return a && b ? a.id + ">" + b.id : ""; }
    onPairChanged: if (pair) { link.running = false; link.running = true; }
    Process {   // the ports follow their node a moment later, so keep trying briefly
        id: link
        command: ["sh", "-c", 'for i in 1 2 3 4 5 6 7 8 9 10; do sleep 0.1; '
            + 'pw-link "$1:output_FL" "$2:input_FL" && pw-link "$1:output_FR" "$2:input_FR" && exit; done 2>/dev/null',
            "sh", sp.player, sp.probe]
    }
}
