//@ pragma IconTheme Adwaita
// Mission Control for Hyprland (Tide theme): every window on the current workspace,
// spread out so none overlap. Each one glides out from where it sits and back again.
// A strip along the top shows the workspaces, with their apps' marks.
//
// Open/close:  Super + the key labelled Ctrl + Up opens (or closes), + Down closes;
//              a three-finger swipe up opens, down closes
//              (Hyprland sends "overview\t{toggle,open,close}" custom events)
//              qs -c overview ipc call overview toggle
// Mouse:       click goes to a window · drag one onto a workspace in the strip to move it
//              there · middle-click closes it · click the background to leave
// Keys:        type to pick out windows by name (Backspace, Esc clears) · arrows move ·
//              Enter goes to the window · 1–9 switch workspace · Esc closes
// Run with:    qs -c overview
//
// Pictures are taken when the overview opens, again when Hyprland says a window opened,
// closed or moved, and once a second for the selected window only. Not live: a live copy
// grabs every window at full size 120 times a second (GPU near 80%, fans on). Title
// changes don't retake pictures: Claude Code and others animate a spinner in theirs.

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
    readonly property int    dragWidth:   200     // a window being dragged shrinks to this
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
    property int  selected: 0        // index into windows
    property string filter: ""       // typed text; windows that don't match are dimmed
    property int  dropWs: -1         // workspace pill under a window being dragged
    property string closing: ""      // window asked to close by a middle-click
    property int  captureToken: 0    // bumped to retake every picture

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
            out.push({ address: o.address, cls: o.class, title: o.title || "",
                       x: o.at[0] - mx, y: o.at[1] - my, w: o.size[0], h: o.size[1],
                       focusId: o.focusHistoryID === undefined ? 99 : o.focusHistoryID });
        }
        // Reading order by where they sit, so the grid keeps their rough arrangement.
        out.sort((a, b) => (a.y - b.y) || (a.x - b.x));
        return out;
    }
    readonly property var addresses: windows.map(w => w.address)
    onWindowsChanged: if (selected >= windows.length) selected = Math.max(0, windows.length - 1)

    function matches(w) {
        if (!filter || !w) return true;
        const q = filter.toLowerCase();
        const t = Hyprland.toplevels.values.find(t => t.lastIpcObject && t.lastIpcObject.address === w.address);
        return ((t ? t.title : w.title) + " " + w.cls + " " + prettyName(w.cls)).toLowerCase().includes(q);
    }
    readonly property int matchCount: windows.filter(w => matches(w)).length
    onFilterChanged: {
        // keep the selection on a match: the current one if it still matches, else the first
        if (matches(windows[selected])) return;
        const i = windows.findIndex(w => matches(w));
        if (i >= 0) selected = i;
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
        filter = "";
        dropWs = -1;
        closing = "";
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
        if (address) Hyprland.dispatch(`hl.dsp.focus({ window = "address:${address}" })`);
        spread = false;
        dropWs = -1;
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
        filter = "";
        selected = 0;
    }
    function move(dx, dy) {
        const n = windows.length;
        if (!n) return;
        if (filter) {                          // step through the matches only
            const step = (dx || dy) > 0 ? 1 : -1;
            for (let k = 1; k < n; k++) {
                const i = (selected + step * k + n) % n;
                if (matches(windows[i])) { selected = i; return; }
            }
            return;
        }
        const cols = grid.cols;
        let i = selected + dx + dy * cols;
        if (dy !== 0 && (i < 0 || i >= n)) return;
        selected = (i + n) % n;
    }

    // ---- acting on one window ------------------------------------------------------------------
    function moveToWorkspace(address, ws) {
        Hyprland.dispatch(`hl.dsp.window.move({ workspace = "${ws}", follow = false, window = "address:${address}" })`);
        recapture.restart();
    }
    // Ask the window to close. An app may ask first ("Save changes?"): if it is still
    // there a moment later, leave the overview on it so its question can be seen.
    function closeWindow(address) {
        closing = address;
        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${address}" })`);
        closeCheck.restart();
    }
    Timer {
        id: closeCheck
        interval: 700
        onTriggered: {
            if (root.open && root.addresses.includes(root.closing)) root.close(root.closing);
            root.closing = "";
        }
    }
    // the workspace pill at a point in the panel, or -1
    function pillAt(x, y) {
        const p = stripRow.mapFromItem(null, x, y);
        const c = stripRow.childAt(p.x, p.y);
        return c && c.modelData ? c.modelData.id : -1;
    }

    // ---- triggers ---------------------------------------------------------------------------
    IpcHandler {
        target: "overview"
        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.close(""); }
    }
    readonly property var refreshEvents: ["openwindow", "closewindow", "movewindowv2",
                                          "changefloatingmode", "fullscreen"]
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "custom") {
                const f = event.data.trim().split("\t");
                if (f[0] !== "overview") return;
                if (f[1] === "toggle") root.toggle();
                else if (f[1] === "open") root.show();
                else if (f[1] === "close") root.close("");
            } else if (root.open && root.refreshEvents.includes(event.name)) {
                recapture.restart();
            }
        }
    }
    Timer {                                   // let the window settle, then fresh positions and pictures
        id: recapture
        interval: 120
        onTriggered: { Hyprland.refreshToplevels(); root.captureToken++; }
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
                const k = ev.key, typing = root.filter !== "";
                const plain = !(ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
                if (k === Qt.Key_Escape) { if (typing) root.filter = ""; else root.close(""); }
                // Super + the key labelled Ctrl + Down (Hyprland's bind normally gets there first)
                else if (k === Qt.Key_Down && (ev.modifiers & Qt.MetaModifier)) root.close("");
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || (k === Qt.Key_Space && !typing)) {
                    const w = root.windows[root.selected];
                    if (w && root.matches(w)) root.close(w.address);
                }
                else if (k === Qt.Key_Backspace) root.filter = root.filter.slice(0, -1);
                else if (k === Qt.Key_Left)  root.move(-1, 0);
                else if (k === Qt.Key_Right || k === Qt.Key_Tab) root.move(1, 0);
                else if (k === Qt.Key_Backtab) root.move(-1, 0);
                else if (k === Qt.Key_Up)    root.move(0, -1);
                else if (k === Qt.Key_Down)  root.move(0, 1);
                else if (!typing && k >= Qt.Key_1 && k <= Qt.Key_9) root.goWorkspace(k - Qt.Key_0);
                else if (!typing && k === Qt.Key_0) root.goWorkspace(10);
                else if (plain && ev.text.length === 1 && ev.text >= " ") root.filter += ev.text;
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
                    readonly property bool dropHere: root.dropWs === modelData.id && !current
                    width: Math.max(76, marksRow.width + 44); height: 48
                    radius: Tide.radiusPopover
                    color: dropHere ? Tide.hilite : current ? Tide.hilite : pillMouse.containsMouse ? Tide.control : Tide.glass
                    border.color: dropHere ? Tide.accent : current ? Tide.accentLine : Tide.edge
                    border.width: dropHere ? 2 : 1
                    scale: dropHere ? 1.08 : 1
                    Behavior on color { ColorAnimation { duration: Tide.fast } }
                    Behavior on scale { NumberAnimation { duration: Tide.fast; easing.type: Easing.OutCubic } }

                    Text {
                        anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                        text: pill.modelData.id
                        color: pill.current || pill.dropHere ? Tide.fg : Tide.dim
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

        // -- windows. One delegate per Hyprland window (shown only for the active workspace),
        // so a thumbnail keeps its picture and glides when the grid changes around it.
        Repeater {
            model: Hyprland.toplevels
            delegate: Item {
                id: thumb
                required property var modelData                 // HyprlandToplevel
                readonly property string address: modelData.lastIpcObject ? (modelData.lastIpcObject.address || "") : ""
                readonly property int slot: root.addresses.indexOf(address)
                readonly property var win: slot >= 0 ? root.windows[slot] : null
                readonly property var rect: slot >= 0 ? (root.grid.rects[slot] || null) : null
                readonly property bool isSel: root.spread && slot === root.selected && matched
                readonly property bool matched: root.matches(win)
                readonly property bool atHome: !root.spread

                // dragging onto the strip
                property bool dragging: false
                property bool leaving: false                  // dropped on another workspace
                property real dragX: 0
                property real dragY: 0
                property real pressX: 0
                property real pressY: 0

                visible: slot >= 0
                z: dragging || leaving ? 10 : 0
                x: (win ? (atHome || !rect ? win.x : rect.x) : 0) + dragX
                y: (win ? (atHome || !rect ? win.y : rect.y) : 0) + dragY
                width: win ? (atHome || !rect ? win.w : rect.w) : 1
                height: win ? (atHome || !rect ? win.h : rect.h) : 1
                opacity: leaving ? 0 : root.closing === address ? 0.35 : !matched ? 0.22 : dragging && root.dropWs > 0 ? 0.6 : 1
                Behavior on x       { enabled: root.animate && !thumb.dragging; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on y       { enabled: root.animate && !thumb.dragging; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on width   { enabled: root.animate; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on height  { enabled: root.animate; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on opacity { NumberAnimation { duration: Tide.normal } }

                // shrink around the point that was grabbed, so the strip stays in view
                transform: Scale {
                    origin.x: thumb.pressX
                    origin.y: thumb.pressY
                    xScale: thumb.dragging || thumb.leaving ? Math.min(1, root.dragWidth / thumb.width) : 1
                    yScale: xScale
                    Behavior on xScale { NumberAnimation { duration: Tide.normal; easing.type: Easing.OutCubic } }
                }

                onSlotChanged: if (slot < 0) { dragging = false; leaving = false; dragX = 0; dragY = 0; }

                // picture of the window, with the window's own rounded corners
                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: root.open && thumb.slot >= 0 ? thumb.modelData.wayland : null
                    live: false
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: maskShape
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                    Connections {
                        target: root
                        function onCaptureTokenChanged() { if (shot.captureSource) shot.captureFrame(); }
                    }
                    Timer {                            // the selected window stays fresh
                        interval: 1000
                        repeat: true
                        running: thumb.isSel && !thumb.dragging
                        onTriggered: shot.captureFrame()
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
                    opacity: thumb.isSel && !thumb.dragging ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tide.fast } }
                }

                // app mark and window title, under the window
                Row {
                    anchors { top: parent.bottom; topMargin: 10; horizontalCenter: parent.horizontalCenter }
                    spacing: 7
                    opacity: root.spread && !thumb.dragging ? (thumb.isSel ? 1 : 0.75) : 0
                    Behavior on opacity { NumberAnimation { duration: Tide.fast } }
                    Image {
                        id: labelMark
                        anchors.verticalCenter: parent.verticalCenter
                        visible: source != ""
                        width: 14; height: 14
                        source: thumb.win ? root.markFor(thumb.win.cls) : ""
                        sourceSize { width: 42; height: 42 }
                        fillMode: Image.PreserveAspectFit
                        smooth: true; mipmap: true
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Math.max(80, thumb.width - 24))
                        text: thumb.modelData.title || (thumb.win ? root.prettyName(thumb.win.cls) : "")
                        color: Tide.fg
                        elide: Text.ElideRight
                        font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    property real startX: 0                    // press, in panel coordinates
                    property real startY: 0
                    onEntered: if (root.spread && thumb.matched && !thumb.dragging) root.selected = thumb.slot
                    onPressed: (m) => {
                        if (m.button !== Qt.LeftButton) return;
                        const p = mapToItem(null, m.x, m.y);
                        startX = p.x; startY = p.y;
                        thumb.pressX = m.x; thumb.pressY = m.y;
                    }
                    onPositionChanged: (m) => {
                        if (!(m.buttons & Qt.LeftButton) || !root.spread || thumb.leaving) return;
                        const p = mapToItem(null, m.x, m.y);
                        if (!thumb.dragging && Math.hypot(p.x - startX, p.y - startY) < 8) return;
                        thumb.dragging = true;
                        thumb.dragX += p.x - startX; thumb.dragY += p.y - startY;
                        startX = p.x; startY = p.y;
                        root.dropWs = root.pillAt(p.x, p.y);
                    }
                    onReleased: (m) => {
                        if (m.button === Qt.MiddleButton) {
                            if (root.spread && thumb.win) root.closeWindow(thumb.address);
                            return;
                        }
                        if (thumb.dragging) {
                            const ws = root.dropWs;
                            root.dropWs = -1;
                            if (ws > 0 && ws !== root.activeWs) {
                                thumb.leaving = true;          // fades where it was dropped
                                thumb.dragging = false;
                                root.moveToWorkspace(thumb.address, ws);
                            } else {
                                thumb.dragging = false;        // glides back to its place
                                thumb.dragX = 0; thumb.dragY = 0;
                            }
                            return;
                        }
                        if (containsMouse && root.spread) root.close(thumb.address);
                    }
                }
            }
        }

        // -- what has been typed
        Rectangle {
            id: filterPill
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 12 }
            visible: opacity > 0
            opacity: root.spread && root.filter !== "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tide.fast } }
            width: filterRow.width + 32; height: 40
            radius: height / 2
            color: Tide.glass
            border.color: root.matchCount ? Tide.accentLine : Tide.edge
            border.width: 1
            Row {
                id: filterRow
                anchors.centerIn: parent
                spacing: 10
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String.fromCodePoint(0xF0349)      // magnify
                    color: Tide.dim
                    font { family: Tide.iconFont; pixelSize: 16 }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.filter
                    color: Tide.fg
                    font { family: Tide.font; pixelSize: Tide.sizeTitle }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !root.matchCount
                    text: "No matches"
                    color: Tide.dim
                    font { family: Tide.font; pixelSize: Tide.sizeSmall }
                }
            }
        }
    }
}
