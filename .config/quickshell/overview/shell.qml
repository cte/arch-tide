//@ pragma IconTheme Adwaita
// Mission Control for Hyprland (Tide theme): every window on the current workspace,
// spread out so none overlap (pictures refresh once a second). Each one glides out from where it sits
// and back again. A strip along the top shows the workspaces, with their apps' marks.
//
// Open/close:  Super + the key labelled Ctrl + Up, or a three-finger swipe up
//              (Hyprland sends an "overview\ttoggle" custom event)
//              qs -c overview ipc call overview toggle
// Keys:        arrows move · Enter or click goes to the window · 1–9 or a click on the
//              strip switches workspace · Esc, a click on the background or a swipe down closes
// Run with:    qs -c overview

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

ShellRoot {
    id: root

    // ---- look (Tide) -------------------------------------------------------------
    readonly property int    stripHeight: 88      // workspace strip, including its margins
    readonly property int    margin:      56      // around the window grid
    readonly property int    gap:         36      // between windows
    readonly property int    labelSpace:  30      // under each window, for its name
    readonly property real   maxScale:    0.8     // windows always shrink a little
    readonly property int    radius:      14      // Hyprland's window rounding (tide.rounding)
    readonly property int    duration:    Tide.slow
    readonly property var    curve:       Tide.curve

    readonly property string home:  Quickshell.env("HOME")
    readonly property string marks: home + "/.config/tide/marks"

    // ---- white marks (shared with the switcher and palette) ------------------------
    property var markIndex: ({})
    Process {
        id: markList
        command: ["ls", "-1", root.marks]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const idx = {};
                for (const f of text.split("\n")) {
                    const m = f.match(/^(.+)\.(svg|png)$/);
                    if (!m) continue;
                    const k = m[1].toLowerCase();
                    if (!idx[k] || m[2] === "svg") idx[k] = f;
                }
                root.markIndex = idx;
            }
        }
    }
    function markFor(cls) {
        const f = cls && root.markIndex[cls.toLowerCase()];
        return f ? "file://" + root.marks + "/" + f : "";
    }
    function prettyName(cls) {
        const e = cls && DesktopEntries.heuristicLookup(cls);
        if (e && e.name) return e.name;
        const last = (cls || "").split(".").pop();
        return last.charAt(0).toUpperCase() + last.slice(1);
    }

    // ---- state -----------------------------------------------------------------------
    property bool open: false        // the layer is shown
    property bool spread: false      // windows are in the grid (false: where they really are)
    property bool animate: false     // geometry changes glide (off for the very first placement)
    property int  selected: 0
    property string pendingFocus: "" // window to focus once the closing glide ends

    readonly property var monitor: Hyprland.focusedMonitor
    readonly property int activeWs: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : 1

    // Windows on the active workspace, from Hyprland's last client list.
    readonly property var windows: {
        const out = [];
        const mon = monitor ? monitor.lastIpcObject : null;
        const mx = mon ? (mon.x || 0) : 0, my = mon ? (mon.y || 0) : 0;
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject;
            if (!o || !o.at || !o.size || !t.wayland) continue;
            if (!o.workspace || o.workspace.id !== root.activeWs) continue;
            if (o.pinned || o.hidden || !o.class) continue;      // e.g. Wispr Flow's status pill
            out.push({ tl: t, address: o.address, cls: o.class, title: o.title || "",
                       x: o.at[0] - mx, y: o.at[1] - my, w: o.size[0], h: o.size[1],
                       focusId: o.focusHistoryID === undefined ? 99 : o.focusHistoryID });
        }
        // Reading order by where they sit, so the grid keeps their rough arrangement.
        out.sort((a, b) => (a.y - b.y) || (a.x - b.x));
        return out;
    }

    // Workspaces for the strip: 1–5 always, plus any higher one that has windows.
    readonly property var strip: {
        let last = 5;
        const apps = {};
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject;
            if (!o || !o.workspace || o.workspace.id < 1 || o.pinned || !o.class) continue;
            const id = o.workspace.id;
            if (id > last && id <= 10) last = id;
            (apps[id] = apps[id] || []).push(o.class);
        }
        const out = [];
        for (let i = 1; i <= last; i++) out.push({ id: i, classes: apps[i] || [] });
        return out;
    }

    // ---- grid layout -------------------------------------------------------------------
    // One scale for every window (so their sizes stay in proportion), with the column
    // count that lets them be largest. Returns a rect per window, in panel coordinates.
    function layout(wins, W, H) {
        const n = wins.length;
        if (!n) return { rects: [], cols: 1 };
        const top = stripHeight + margin / 2, areaW = W - 2 * margin, areaH = H - top - margin;
        let best = null;
        for (let cols = 1; cols <= n; cols++) {
            const rows = Math.ceil(n / cols);
            const cw = (areaW - (cols - 1) * gap) / cols;
            const ch = (areaH - (rows - 1) * gap) / rows - labelSpace;
            let s = maxScale;
            for (const w of wins) s = Math.min(s, cw / w.w, ch / w.h);
            if (!best || s > best.s) best = { s: s, cols: cols, rows: rows, cw: cw, ch: ch };
        }
        const rects = [];
        const rowH = best.ch + labelSpace;
        const gridH = best.rows * rowH + (best.rows - 1) * gap;
        const y0 = top + (areaH - gridH) / 2;
        for (let r = 0; r < best.rows; r++) {
            const inRow = wins.slice(r * best.cols, (r + 1) * best.cols);
            // Centre each row on the widths it really uses (a short last row sits in the middle).
            const widths = inRow.map(w => w.w * best.s);
            const rowW = widths.reduce((a, b) => a + b, 0) + (inRow.length - 1) * gap;
            let x = margin + (areaW - rowW) / 2;
            inRow.forEach((w, i) => {
                const h = w.h * best.s;
                rects.push({ x: x, y: y0 + r * (rowH + gap) + (best.ch - h) / 2, w: widths[i], h: h });
                x += widths[i] + gap;
            });
        }
        return { rects: rects, cols: best.cols };
    }
    readonly property var grid: layout(windows, panel.width, panel.height)

    // ---- open / close ------------------------------------------------------------------------
    function show() {
        if (open) return;
        Hyprland.refreshToplevels();          // fresh positions for the glide out
        Hyprland.refreshMonitors();
        markList.running = true;
        pendingFocus = "";
        animate = false;
        spread = false;
        selected = 0;
        open = true;
        startSpread.restart();
    }
    Timer {                                   // after the first frame at the real positions
        id: startSpread
        interval: 40
        onTriggered: {
            const wins = root.windows;
            let pick = 0;
            wins.forEach((w, i) => { if (w.focusId < wins[pick].focusId) pick = i; });
            root.selected = pick;
            root.animate = true;
            root.spread = true;
            focusScope.forceActiveFocus();
        }
    }
    function close(address) {
        if (!open || !spread) { if (open) finish.restart(); return; }
        pendingFocus = address || "";
        if (pendingFocus) Hyprland.dispatch(`hl.dsp.focus({ window = "address:${pendingFocus}" })`);
        spread = false;
        finish.restart();
    }
    Timer {
        id: finish
        interval: root.duration
        onTriggered: { root.open = false; root.animate = false; }
    }
    function toggle() { open ? close("") : show(); }
    function goWorkspace(id) {
        if (id === activeWs) return;
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${id} })`);
        Hyprland.refreshToplevels();
        selected = 0;
    }
    function move(dx, dy) {
        const n = windows.length;
        if (!n) return;
        const cols = grid.cols;
        let i = selected + dx + dy * cols;
        if (dy !== 0 && (i < 0 || i >= n)) return;
        selected = (i + n) % n;
    }

    // ---- triggers ---------------------------------------------------------------------------
    IpcHandler {
        target: "overview"
        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.close(""); }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] !== "overview") return;
            if (f[1] === "toggle") root.toggle();
            else if (f[1] === "open") root.show();
            else if (f[1] === "close") root.close("");
        }
    }

    // ---- window ---------------------------------------------------------------------------------
    PanelWindow {
        id: panel
        visible: root.open
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "overview"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // Dimmed backdrop; a click on it closes.
        Rectangle {
            anchors.fill: parent
            color: Tide.base
            opacity: root.spread ? 0.82 : 0
            Behavior on opacity { NumberAnimation { duration: root.duration; easing.type: Easing.OutCubic } }
            MouseArea { anchors.fill: parent; onClicked: root.close("") }
        }

        FocusScope {
            id: focusScope
            anchors.fill: parent
            focus: true
            Keys.onPressed: (ev) => {
                const k = ev.key;
                if (k === Qt.Key_Escape) root.close("");
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                    const w = root.windows[root.selected];
                    root.close(w ? w.address : "");
                }
                else if (k === Qt.Key_Left)  root.move(-1, 0);
                else if (k === Qt.Key_Right || k === Qt.Key_Tab) root.move(1, 0);
                else if (k === Qt.Key_Backtab) root.move(-1, 0);
                else if (k === Qt.Key_Up)    root.move(0, -1);
                else if (k === Qt.Key_Down)  root.move(0, 1);
                else if (k >= Qt.Key_1 && k <= Qt.Key_9) root.goWorkspace(k - Qt.Key_0);
                else if (k === Qt.Key_0) root.goWorkspace(10);
                else return;
                ev.accepted = true;
            }
        }

        // -- workspace strip
        Row {
            id: stripRow
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.spread ? 22 : -root.stripHeight
            opacity: root.spread ? 1 : 0
            Behavior on y { NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
            Behavior on opacity { NumberAnimation { duration: root.duration } }
            spacing: 10
            Repeater {
                model: root.strip
                delegate: Rectangle {
                    id: pill
                    required property var modelData
                    readonly property bool current: modelData.id === root.activeWs
                    width: Math.max(76, marksRow.width + 44); height: 48
                    radius: Tide.radiusPopover
                    color: current ? Tide.hilite : pillMouse.containsMouse ? Tide.control : Tide.glass
                    border.color: current ? Tide.accentLine : Tide.edge
                    border.width: 1
                    Behavior on color { ColorAnimation { duration: Tide.fast } }

                    Text {
                        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        text: pill.modelData.id
                        color: pill.current ? Tide.fg : Tide.dim
                        font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
                    }
                    Row {
                        id: marksRow
                        anchors { left: parent.left; leftMargin: 30; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        Repeater {
                            // one mark per app, at most four
                            model: [...new Set(pill.modelData.classes)].slice(0, 4)
                            delegate: Item {
                                required property var modelData
                                width: 16; height: 16
                                Image {
                                    id: stripMark
                                    anchors.fill: parent
                                    source: root.markFor(parent.modelData)
                                    sourceSize { width: 48; height: 48 }
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true; mipmap: true
                                    opacity: pill.current ? 1 : 0.7
                                }
                                Text {
                                    visible: stripMark.source == ""
                                    anchors.centerIn: parent
                                    text: root.prettyName(parent.modelData).charAt(0)
                                    color: Tide.soft
                                    font { family: Tide.font; pixelSize: 12; weight: Font.DemiBold }
                                }
                            }
                        }
                    }
                    MouseArea {
                        id: pillMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.goWorkspace(pill.modelData.id)
                    }
                }
            }
        }

        Text {
            visible: root.spread && !root.windows.length
            anchors.centerIn: parent
            text: "No windows on this workspace"
            color: Tide.dim
            font { family: Tide.font; pixelSize: Tide.sizeTitle }
        }

        // -- windows
        Repeater {
            model: root.windows
            delegate: Item {
                id: thumb
                required property var modelData
                required property int index
                readonly property var rect: root.grid.rects[index] || { x: modelData.x, y: modelData.y, w: modelData.w, h: modelData.h }
                readonly property bool isSel: root.spread && index === root.selected
                readonly property bool atHome: !root.spread

                x: atHome ? modelData.x : rect.x
                y: atHome ? modelData.y : rect.y
                width: atHome ? modelData.w : rect.w
                height: atHome ? modelData.h : rect.h
                Behavior on x      { enabled: root.animate; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on y      { enabled: root.animate; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on width  { enabled: root.animate; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on height { enabled: root.animate; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }

                // picture of the window, with the window's own rounded corners. Taken when
                // the overview opens and refreshed once a second, not live: a live copy
                // grabs every window at full size 120 times a second (GPU ~80%, fans).
                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: root.open ? thumb.modelData.tl.wayland : null
                    live: false
                    Timer {
                        interval: 1000
                        repeat: true
                        running: root.spread
                        onTriggered: shot.captureFrame()
                    }
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: maskShape
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                }
                Rectangle {
                    id: maskShape
                    anchors.fill: parent
                    radius: root.radius
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                }
                // selection ring, just outside the window
                Rectangle {
                    anchors { fill: parent; margins: -4 }
                    radius: root.radius + 4
                    color: "transparent"
                    border.color: Tide.accent
                    border.width: 2
                    opacity: thumb.isSel ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tide.fast } }
                }

                // app mark and window title, under the window
                Row {
                    anchors { top: parent.bottom; topMargin: 10; horizontalCenter: parent.horizontalCenter }
                    spacing: 7
                    opacity: root.spread ? (thumb.isSel ? 1 : 0.75) : 0
                    Behavior on opacity { NumberAnimation { duration: Tide.fast } }
                    Image {
                        id: labelMark
                        anchors.verticalCenter: parent.verticalCenter
                        visible: source != ""
                        width: 14; height: 14
                        source: root.markFor(thumb.modelData.cls)
                        sourceSize { width: 42; height: 42 }
                        fillMode: Image.PreserveAspectFit
                        smooth: true; mipmap: true
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Math.max(80, thumb.width - 24))
                        text: thumb.modelData.title || root.prettyName(thumb.modelData.cls)
                        color: Tide.fg
                        elide: Text.ElideRight
                        font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onEntered: if (root.spread) root.selected = thumb.index
                    onClicked: root.close(thumb.modelData.address)
                }
            }
        }
    }
}
