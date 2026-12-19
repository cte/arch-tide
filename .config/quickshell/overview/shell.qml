//@ pragma IconTheme Adwaita
// Mission Control for Hyprland (Tide theme): every window on the current workspace,
// spread out so none overlap, each on a frosted glass card with its name in a header.
// Each one glides out from where it sits and back again. Along the top, every workspace
// as a miniature desktop (wallpaper and windows), on glass cards too.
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
    readonly property int    stripHeight: 208     // workspace miniatures, including their margins
    readonly property int    miniW: 186
    readonly property int    miniH: 124
    readonly property int    margin:      56      // around the window grid
    readonly property int    gap:         44      // between windows
    readonly property int    labelSpace:  46      // the card header above each window
    readonly property real   maxScale:    0.8     // windows always shrink a little
    readonly property int    radius:      14      // Hyprland's window rounding (tide.rounding)
    readonly property int    dragWidth:   200     // a window being dragged shrinks to this
    readonly property int    duration:    Tide.slow
    readonly property var    curve:       Tide.curve


    // the wallpaper, for the workspace miniatures (awww says what it is showing)
    property string wallpaper: ""
    Process {
        id: wallQuery
        command: ["sh", "-c", "awww query 2>&1"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/image: (.+)$/m);
                if (m) root.wallpaper = "file://" + m[1].trim();
            }
        }
    }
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
        const wins = {};
        const mon = monitor ? monitor.lastIpcObject : null;
        const mx = mon ? (mon.x || 0) : 0, my = mon ? (mon.y || 0) : 0;
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject;
            if (!o || !o.workspace || !o.at || !o.size || o.pinned || o.hidden || !o.class || !t.wayland) continue;
            (wins[o.workspace.id] = wins[o.workspace.id] || []).push({ tl: t, x: o.at[0] - mx, y: o.at[1] - my, w: o.size[0], h: o.size[1] });
        }
        const out = [];
        for (let i = 1; i <= last; i++) out.push({ id: i, classes: apps[i] || [], wins: wins[i] || [] });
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
        wallQuery.running = true;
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
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(4/255, 22/255, 30/255, 0.74) }
                GradientStop { position: 0.35; color: Qt.rgba(4/255, 22/255, 30/255, 0.52) }
                GradientStop { position: 1.0; color: Qt.rgba(4/255, 22/255, 30/255, 0.7) }
            }
            opacity: root.spread ? 1 : 0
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
            y: root.spread ? 34 : -root.stripHeight
            opacity: root.spread ? 1 : 0
            Behavior on y { NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
            Behavior on opacity { NumberAnimation { duration: root.duration } }
            spacing: 26
            Repeater {
                model: root.strip
                delegate: Item {
                    id: pill
                    required property var modelData
                    readonly property bool current: modelData.id === root.activeWs
                    readonly property bool dropHere: root.dropWs === modelData.id && !current
                    readonly property real s: root.miniW / panel.width
                    width: root.miniW; height: root.miniH + 30
                    Rectangle {
                        anchors { fill: parent; margins: -8; bottomMargin: -4 }
                        radius: 18
                        scale: mini.scale
                        color: pill.current || pill.dropHere ? Qt.rgba(20/255, 64/255, 80/255, 0.78) : Qt.rgba(10/255, 36/255, 46/255, 0.72)
                        border.width: 1
                        border.color: pill.current || pill.dropHere ? Tide.accentLine : Qt.rgba(111/255, 211/255, 238/255, 0.16)
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                            height: parent.radius; radius: parent.radius
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.07) }
                                GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                            }
                        }
                        RectangularShadow {
                            anchors.fill: parent; z: -1
                            radius: parent.radius; blur: 30; offset.y: 10
                            color: Qt.rgba(0, 0, 0, 0.5)
                        }
                        RectangularShadow {
                            anchors.fill: parent; z: -2
                            radius: parent.radius; blur: 28; spread: 1
                            color: Qt.rgba(111/255, 211/255, 238/255, 0.4)
                            opacity: pill.current || pill.dropHere ? 1 : 0
                        }
                    }
                    Item {
                        id: mini
                        width: root.miniW; height: root.miniH
                        scale: pill.dropHere ? 1.08 : pillMouse.containsMouse && !pill.current ? 1.03 : 1
                        Behavior on scale { NumberAnimation { duration: Tide.normal; easing.type: Easing.OutCubic } }
                        Item {
                            id: miniContent
                            anchors.fill: parent
                            layer.enabled: true
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: miniMask
                                maskThresholdMin: 0.5
                                maskSpreadAtMin: 1.0
                            }
                            Image {
                                anchors.fill: parent
                                source: root.wallpaper
                                sourceSize.width: 480
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                            Repeater {
                                model: pill.modelData.wins
                                delegate: ScreencopyView {
                                    required property var modelData
                                    x: modelData.x * pill.s; y: modelData.y * pill.s
                                    width: modelData.w * pill.s; height: modelData.h * pill.s
                                    captureSource: root.open ? modelData.tl.wayland : null
                                    live: false
                                }
                            }
                            Rectangle {                // dim the ones you are not on
                                anchors.fill: parent
                                color: Tide.base
                                opacity: pill.current ? 0 : 0.28
                            }
                        }
                        Rectangle {
                            id: miniMask
                            anchors.fill: parent
                            radius: 10
                            visible: false
                            layer.enabled: true
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 10
                            color: "transparent"
                            border.color: Qt.rgba(1, 1, 1, 0.06)
                            border.width: 1
                        }
                        MouseArea {
                            id: pillMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.goWorkspace(pill.modelData.id)
                        }
                    }
                    Row {
                        anchors { horizontalCenter: parent.horizontalCenter; top: mini.bottom; topMargin: 9 }
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pill.modelData.id
                            color: pill.current ? Tide.accent : Tide.dim
                            font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.DemiBold }
                        }
                        Repeater {
                            model: [...new Set(pill.modelData.classes)].slice(0, 4)
                            delegate: Image {
                                required property var modelData
                                anchors.verticalCenter: parent.verticalCenter
                                width: 13; height: 13
                                source: root.markFor(modelData)
                                sourceSize { width: 39; height: 39 }
                                fillMode: Image.PreserveAspectFit
                                opacity: pill.current ? 1 : 0.65
                                visible: source != ""
                            }
                        }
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
                scale: isSel && root.spread ? 1.025 : 1
                Behavior on scale { NumberAnimation { duration: Tide.normal; easing.type: Easing.OutCubic } }
                z: dragging || leaving ? 10 : 0
                x: (win ? (atHome || !rect ? win.x : rect.x) : 0) + dragX
                y: (win ? (atHome || !rect ? win.y : rect.y + root.labelSpace) : 0) + dragY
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

                Rectangle {                       // the card
                    id: card
                    anchors { fill: parent; leftMargin: -9; rightMargin: -9; topMargin: -root.labelSpace + 4; bottomMargin: -9 }
                    radius: root.radius + 9
                    color: thumb.isSel ? Qt.rgba(20/255, 64/255, 80/255, 0.78) : Qt.rgba(10/255, 36/255, 46/255, 0.72)
                    border.width: 1
                    border.color: thumb.isSel ? Tide.accentLine : Qt.rgba(111/255, 211/255, 238/255, 0.16)
                    opacity: root.spread && !thumb.dragging ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: root.duration } }
                    Behavior on color { ColorAnimation { duration: Tide.normal } }
                    Rectangle {                   // light catching the top edge
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                        height: parent.radius
                        radius: parent.radius
                        gradient: Gradient {
                            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.07) }
                            GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) }
                        }
                    }
                    RectangularShadow {
                        anchors.fill: parent; z: -1
                        radius: parent.radius; blur: 44; offset.y: 16
                        color: Qt.rgba(0, 0, 0, 0.55)
                    }
                    RectangularShadow {
                        anchors.fill: parent; z: -2
                        radius: parent.radius; blur: 36; spread: 2
                        color: Qt.rgba(111/255, 211/255, 238/255, 0.45)
                        opacity: thumb.isSel ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Tide.normal } }
                    }
                    Row {                         // mark and title in the header
                        anchors { left: parent.left; leftMargin: 16; right: parent.right; rightMargin: 16; top: parent.top; topMargin: 11 }
                        spacing: 8
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 15; height: 15
                            source: thumb.win ? root.markFor(thumb.win.cls) : ""
                            sourceSize { width: 45; height: 45 }
                            fillMode: Image.PreserveAspectFit
                            visible: source != ""
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, card.width - 60)
                            text: thumb.modelData.title || (thumb.win ? root.prettyName(thumb.win.cls) : "")
                            color: thumb.isSel ? Tide.fg : Tide.soft
                            elide: Text.ElideRight
                            font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
                        }
                    }
                }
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
                MouseArea {                           // the whole card, header included
                    anchors { fill: parent; leftMargin: -9; rightMargin: -9; topMargin: -root.labelSpace + 4; bottomMargin: -9 }
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    property real startX: 0                    // press, in panel coordinates
                    property real startY: 0
                    onEntered: if (root.spread && thumb.matched && !thumb.dragging) root.selected = thumb.slot
                    onPressed: (m) => {
                        if (m.button !== Qt.LeftButton) return;
                        const p = mapToItem(null, m.x, m.y);
                        startX = p.x; startY = p.y;
                        const q = mapToItem(thumb, m.x, m.y);
                        thumb.pressX = q.x; thumb.pressY = q.y;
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
