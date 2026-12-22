//@ pragma IconTheme Adwaita
// Mission Control for Hyprland (Tide theme): every window on the current workspace,
// spread out so none overlap, each on a frosted glass card with its name in a header.
// Each one glides out from where it sits and back again. Along the top, every workspace
// as a miniature desktop (wallpaper and windows), on glass cards too. Switching workspace
// pages the windows across: the old ones slide out one side as the new ones slide in.
//
// Open/close:  Super + the key labelled Ctrl + Up opens (or closes), + Down closes;
//              a three-finger swipe up opens, down closes
//              (Hyprland sends "overview\t{toggle,open,close}" custom events)
//              qs -c overview ipc call overview toggle
// Mouse:       click goes to a window · drag one onto a workspace in the strip to move it
//              there · middle-click closes it · click the background to leave
// Keys:        type to pick out windows by name (Backspace, Esc clears) · arrows move ·
//              Enter goes to the window · 1–9 switch workspace · Shift+1–9 moves the selected
//              window there · Cmd+W or Delete closes it · Esc closes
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
    // tide/apply.py --reload: pick up a new gen/Tide.qml (token changes), keeping state
    IpcHandler { target: "shell"; function reload(): void { Quickshell.reload(false); } }
    id: root

    // ---- look (Tide) -------------------------------------------------------------
    readonly property int    stripHeight: 208     // workspace miniatures, including their margins
    readonly property int    stripGap: 26
    // Workspace miniatures: 186 wide, smaller when that many (up to 10, plus the scratchpad's
    // card) would not fit across the screen, in the monitor's proportions.
    readonly property int    miniW: {
        const extra = scratch.length > 0 ? 120 + stripGap : 0;
        const room = areaW - 48 - extra - (strip.length - 1) * stripGap;
        return Math.floor(Math.min(186, room / Math.max(1, strip.length)));
    }
    readonly property int    miniH: Math.round(miniW * monH / monW)
    readonly property int    margin:      56      // around the window grid
    readonly property int    gap:         44      // between windows
    readonly property int    labelSpace:  46      // the card header above each window
    readonly property real   maxScale:    0.8     // windows always shrink a little
    readonly property int    radius:      14      // Hyprland's window rounding (tide.rounding)
    // Hyprland's own window decoration (hyprland.lua), drawn on the pictures while they sit
    // where the windows are, so the frame Mission Control appears on matches the desktop.
    readonly property color  borderActive:   Qt.rgba(111/255, 211/255, 238/255, 0x99/255)
    readonly property color  borderInactive: Qt.rgba(111/255, 211/255, 238/255, 0x1f/255)
    readonly property real   shadowActive:   0x38/255
    readonly property real   shadowInactive: 0x1a/255
    readonly property int    shadowRange:    22
    readonly property int    shadowOffset:   2
    readonly property int    dragWidth:   200     // a window being dragged shrinks to this
    readonly property int    duration:    Tide.slow
    readonly property var    curve:       Tide.curve


    // the wallpaper, for the backdrop and the workspace miniatures (awww says what it is
    // showing). It changes during the day: awww notes each new one in its cache
    // (~/.cache/awww/<version>/<output>), so watching that loads it straight away, while
    // Mission Control is hidden; each open asks again too, in case.
    property string wallpaper: ""
    property bool wallKnown: false           // awww has answered since the last open
    property string wallCache: ""
    Process {
        id: wallQuery
        command: ["sh", "-c", "awww query 2>&1; ls -d \"$HOME\"/.cache/awww/*/ 2>/dev/null | tail -n 1"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/image: (.+)$/m);
                if (m) root.wallpaper = "file://" + m[1].trim();
                const c = text.match(/^(\/.+\/awww\/[^\/]+)\/$/m);
                if (c) root.wallCache = c[1];
                root.wallKnown = true;
            }
        }
    }
    FileView {
        path: root.wallCache && root.monitor ? root.wallCache + "/" + root.monitor.name : ""
        watchChanges: true
        onFileChanged: wallQuery.running = true
    }
    // The backdrop keeps two copies: a new wallpaper loads behind the one showing (decoding
    // one takes 300 ms or more) and takes its place once it is in, so it is never blank.
    property var wallSlots: ["", ""]
    property int wallFront: 0
    property string wallBad: ""               // one that would not load: don't wait for it
    onWallpaperChanged: {
        const back = 1 - wallFront, slots = wallSlots.slice();
        slots[back] = slots[wallFront] === wallpaper ? "" : wallpaper;
        wallSlots = slots;
    }
    function wallLoaded(i) {
        if (i === wallFront || wallSlots[i] !== wallpaper) return;
        const slots = wallSlots.slice();
        slots[wallFront] = "";                // let the old one go
        wallFront = i;
        wallSlots = slots;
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
    property bool revealed: false    // raised above everything (open, and its pictures are in)
    property int  shownWs: 0         // the workspace the grid showed last; while activeWs differs,
                                     // the windows are paging over (however the switch came about)

    readonly property var monitor: Hyprland.focusedMonitor
    readonly property int activeWs: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : 1
    // where the monitor is, and the strip Waybar keeps for itself (the overview sits below it)
    // Hyprland switched workspace (Mission Control's own strip and keys, Super+Ctrl+arrows,
    // anything): once the thumbnails have seen it and started paging, it is the shown one.
    onActiveWsChanged: Qt.callLater(() => root.shownWs = root.activeWs)
    // Functions, not bindings: the thumbnails ask while the switch is still being announced,
    // before a binding on activeWs would have caught up.
    function paging() { return spread && activeWs !== shownWs; }
    function pageDir() { return activeWs > shownWs ? 1 : -1; }    // 1: to a higher workspace, pages left
    readonly property var monInfo: monitor ? monitor.lastIpcObject : null
    readonly property real monX: monInfo ? (monInfo.x || 0) : 0
    readonly property real monY: monInfo ? (monInfo.y || 0) : 0
    readonly property real resL: monInfo && monInfo.reserved ? monInfo.reserved[0] : 0
    readonly property real resT: monInfo && monInfo.reserved ? monInfo.reserved[1] : 0
    // the monitor in pixels, for decoding the wallpaper once at a size that doesn't change
    readonly property int  monPxW: monInfo ? (monInfo.width || 2880) : 2880
    readonly property int  monPxH: monInfo ? (monInfo.height || 1920) : 1920
    readonly property real monScale: monInfo ? (monInfo.scale || 1) : 1
    readonly property real resR: monInfo && monInfo.reserved ? monInfo.reserved[2] : 0
    readonly property real resB: monInfo && monInfo.reserved ? monInfo.reserved[3] : 0
    // the overview's area: the monitor below Waybar
    readonly property real monW: monPxW / monScale
    readonly property real monH: monPxH / monScale
    readonly property real areaW: monW - resL - resR
    readonly property real areaH: monH - resT - resB

    // Windows on the active workspace, from Hyprland's last client list.
    readonly property var windows: {
        const out = [];
        const mx = monX + resL, my = monY + resT;          // panel coordinates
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
        const names = {};          // workspace names (launcher: "Name this workspace")
        for (const w of Hyprland.workspaces.values) if (w.id >= 1 && w.name !== String(w.id)) names[w.id] = w.name;
        const out = [];
        for (let i = 1; i <= last; i++) out.push({ id: i, classes: apps[i] || [], name: names[i] || "" });
        return out;
    }

    // Classes of the windows on the scratchpad (Super+S), for its card at the end of the strip.
    readonly property var scratch: Hyprland.toplevels.values.map(t => t.lastIpcObject)
        .filter(o => o && o.workspace && o.workspace.name === "special:magic" && o.class)
        .map(o => o.class)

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
    readonly property var grid: layout(windows, areaW, areaH)

    // ---- open / close ------------------------------------------------------------------------
    function show() {
        if (open) return;
        Hyprland.refreshToplevels();          // fresh positions for the glide out
        Hyprland.refreshMonitors();
        markList.running = true;
        wallKnown = false;
        wallQuery.running = true;
        shownWs = activeWs;
        filter = "";
        dropWs = -1;
        closing = "";
        animate = false;
        spread = false;
        selected = 0;
        open = true;                          // pictures start, still out of sight
        revealWait.start();
    }
    // Raise it once every window's picture is in and the wallpaper is the one awww is showing
    // (or after 150 ms, whatever is missing; 400 ms while a new wallpaper loads): its first
    // frame on top is then exactly the desktop, and the glide starts a frame later.
    property int revealTicks: 0
    readonly property bool wallLoading: !wallKnown || wallSmall.status === Image.Loading
                                        || (wallSlots[wallFront] !== wallpaper && wallpaper !== wallBad)
    Timer {
        id: revealWait
        interval: 8
        repeat: true
        onRunningChanged: if (running) root.revealTicks = 0
        onTriggered: {
            let ready = true;
            for (let i = 0; i < thumbs.count; i++) {
                const t = thumbs.itemAt(i);
                if (t && t.slot >= 0 && !t.pictured) ready = false;
            }
            if (root.wallLoading) ready = false;
            ++root.revealTicks;
            if (ready || root.revealTicks > (root.wallLoading ? 50 : 18)) {
                stop();
                root.revealed = true;
                startSpread.restart();
            }
        }
    }
    Timer {                                   // after the first frame at the real positions
        id: startSpread
        interval: 16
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
        if (!open || !spread) { if (open) { revealWait.stop(); startSpread.stop(); finish.restart(); } return; }
        if (address) Hyprland.dispatch(`hl.dsp.focus({ window = "address:${address}" })`);
        spread = false;
        dropWs = -1;
        finish.restart();
    }
    Timer {
        id: finish
        interval: root.duration
        onTriggered: {
            root.revealed = false; root.open = false; root.animate = false;
        }
    }
    function toggle() { open ? close("") : show(); }
    // The windows page across like one sheet: the old workspace's slide out one side
    // as the new one's slide in from the other, toward where it sits in the strip.
    function goWorkspace(id) {
        if (id === activeWs) return;
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${id} })`);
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
    // Shift+digit arrives as the shifted symbol; the digit is what's wanted (US layout, else
    // the native key's digit text)
    function shiftDigit(ev) {
        const syms = [Qt.Key_Exclam, Qt.Key_At, Qt.Key_NumberSign, Qt.Key_Dollar, Qt.Key_Percent,
                      Qt.Key_AsciiCircum, Qt.Key_Ampersand, Qt.Key_Asterisk, Qt.Key_ParenLeft];
        const i = syms.indexOf(ev.key);
        if (i >= 0) return i + 1;
        return ev.key >= Qt.Key_1 && ev.key <= Qt.Key_9 ? ev.key - Qt.Key_0 : 0;
    }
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
        return c && c.ws ? c.ws.id : -1;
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
    // Never unmapped, never resized: closed, it waits full size on the background layer, under
    // the wallpaper (hyprland.lua orders it below), taking no input. Opening just raises it.
    // (Made afresh on each open, a new surface made Qt decode the wallpaper again, 100-300 ms;
    // grown from a pixel, Hyprland showed it black until Qt drew at the new size.)
    Region { id: noInput }
    PanelWindow {
        id: panel
        visible: true
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; bottom: true; left: true; right: true }
        mask: root.revealed ? null : noInput
        // Below Waybar, and opaque: Hyprland can skip drawing everything underneath, and
        // nothing is blurred per frame. (Hyprland blurring the screen behind a see-through
        // overview cost 24-40 ms a frame; this way frames take about 8, a full 120 Hz.)
        exclusionMode: ExclusionMode.Normal
        color: Tide.base
        surfaceFormat.opaque: true
        WlrLayershell.namespace: "overview"
        WlrLayershell.layer: root.revealed ? WlrLayer.Overlay : WlrLayer.Background
        WlrLayershell.keyboardFocus: root.revealed ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        // Backdrop: the wallpaper, lined up with the real one, so the first frame looks just
        // like the desktop. As the windows spread, a blurred, tinted copy fades in over it.
        // Both are drawn once and kept. A click on it closes.
        Item {
            id: backdrop
            anchors.fill: parent
            // Decoded once, at the monitor's size, and kept (two of them: see wallSlots).
            Repeater {
                model: 2
                delegate: Image {
                    required property int index
                    x: -root.resL; y: -root.resT
                    width: root.monW; height: root.monH
                    visible: index === root.wallFront
                    source: root.wallSlots[index]
                    sourceSize { width: root.monPxW; height: root.monPxH }
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    onStatusChanged: {
                        if (status === Image.Ready) root.wallLoaded(index);
                        else if (status === Image.Error) root.wallBad = root.wallSlots[index];
                    }
                }
            }
            Item {
                anchors.fill: parent
                opacity: root.spread ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: root.duration; easing.type: Easing.OutCubic } }
                layer.enabled: true
                Image {
                    id: wallSmall
                    x: -root.resL; y: -root.resT
                    width: root.monW; height: root.monH
                    source: root.wallpaper
                    sourceSize.width: 720
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: wallSmall
                    source: wallSmall
                    blurEnabled: true; blur: 1.0; blurMax: 48
                    saturation: 0.1
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(4/255, 22/255, 30/255, 0.62) }
                        GradientStop { position: 0.35; color: Qt.rgba(4/255, 22/255, 30/255, 0.4) }
                        GradientStop { position: 1.0; color: Qt.rgba(4/255, 22/255, 30/255, 0.58) }
                    }
                }
            }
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
                else if ((k === Qt.Key_W && (ev.modifiers & Qt.ControlModifier)) || k === Qt.Key_Delete) {
                    const w = root.windows[root.selected];          // Cmd+W (the Cmd-position key sends Ctrl)
                    if (w && root.matches(w)) root.closeWindow(w.address);
                }
                else if (!typing && (ev.modifiers & Qt.ShiftModifier) && root.shiftDigit(ev) > 0) {
                    const w = root.windows[root.selected];          // Shift+1–9: send it to that workspace
                    if (w && root.matches(w)) root.moveToWorkspace(w.address, root.shiftDigit(ev));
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
            y: root.spread ? 24 : -root.stripHeight
            opacity: root.spread ? 1 : 0
            Behavior on y { NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
            Behavior on opacity { NumberAnimation { duration: root.duration } }
            spacing: root.stripGap
            Repeater {
                model: root.strip.length              // a count, so the cards (and their pictures) stay put
                delegate: Item {
                    id: pill
                    required property int index
                    readonly property var ws: root.strip[index] || { id: index + 1, classes: [] }
                    readonly property bool current: ws.id === root.activeWs
                    readonly property bool dropHere: root.dropWs === ws.id && !current
                    readonly property real s: root.miniW / root.monW
                    width: root.miniW; height: root.miniH + 30
                    Rectangle {
                        anchors { fill: parent; margins: -8; bottomMargin: -4 }
                        radius: 18
                        scale: mini.scale
                        color: pill.current || pill.dropHere ? Qt.rgba(20/255, 64/255, 80/255, 0.78) : Qt.rgba(10/255, 36/255, 46/255, 0.72)
                        Behavior on color { ColorAnimation { duration: root.duration } }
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
                            Behavior on opacity { NumberAnimation { duration: root.duration } }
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
                            Repeater {                 // every window, shown on its own workspace's card
                                model: Hyprland.toplevels
                                delegate: ScreencopyView {
                                    required property var modelData
                                    readonly property var o: modelData.lastIpcObject
                                    readonly property bool here: !!(o && o.workspace && o.workspace.id === pill.ws.id && o.at && o.size
                                                                    && !o.pinned && !o.hidden && o.class)
                                    visible: here
                                    x: here ? (o.at[0] - root.monX) * pill.s : 0
                                    y: here ? (o.at[1] - root.monY) * pill.s : 0
                                    width: here ? o.size[0] * pill.s : 1
                                    height: here ? o.size[1] * pill.s : 1
                                    captureSource: root.open && here ? modelData.wayland : null
                                    live: false
                                }
                            }
                            Rectangle {                // dim the ones you are not on
                                anchors.fill: parent
                                color: Tide.base
                                opacity: pill.current ? 0 : 0.28
                                Behavior on opacity { NumberAnimation { duration: root.duration } }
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
                            onClicked: root.goWorkspace(pill.ws.id)
                        }
                    }
                    Row {
                        anchors { horizontalCenter: parent.horizontalCenter; top: mini.bottom; topMargin: 9 }
                        spacing: 6
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: pill.ws.name || pill.ws.id
                            color: pill.current ? Tide.accent : Tide.dim
                            font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.DemiBold }
                        }
                        Repeater {
                            model: [...new Set(pill.ws.classes)].slice(0, 4)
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
            // The scratchpad, while it holds windows: its apps' marks; a click shows it.
            Item {
                id: scratchPill
                visible: root.scratch.length > 0
                width: 120; height: root.miniH + 30
                Rectangle {
                    width: parent.width; height: root.miniH
                    radius: 18
                    scale: scratchMouse.containsMouse ? 1.03 : 1
                    Behavior on scale { NumberAnimation { duration: Tide.normal; easing.type: Easing.OutCubic } }
                    color: scratchMouse.containsMouse ? Qt.rgba(20/255, 64/255, 80/255, 0.78) : Qt.rgba(10/255, 36/255, 46/255, 0.72)
                    border.width: 1
                    border.color: Qt.rgba(111/255, 211/255, 238/255, 0.16)
                    Grid {
                        anchors.centerIn: parent
                        columns: 2; spacing: 10
                        Repeater {
                            model: [...new Set(root.scratch)].slice(0, 4)
                            delegate: Image {
                                required property var modelData
                                width: 22; height: 22
                                source: root.markFor(modelData)
                                sourceSize { width: 66; height: 66 }
                                fillMode: Image.PreserveAspectFit
                                opacity: 0.85
                            }
                        }
                    }
                    MouseArea {
                        id: scratchMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            Hyprland.dispatch(`hl.dsp.workspace.toggle_special("magic")`);
                            root.close("");
                        }
                    }
                }
                Text {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 4 }
                    text: "Scratchpad"
                    color: Tide.dim
                    font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.DemiBold }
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

        // -- Hyprland's window shadow, as a stretchable picture: drawn once here, pixel by pixel,
        // the way Hyprland draws it (falling off as the cube of the distance from the border,
        // nudged down, and not under the window itself). Laid out around a small box:
        // the border box (B) is 34 x 38, the shadow reaches 22 beyond it; 78 x 82 in all.
        property string shadowUrl: ""
        readonly property var shadowCuts: ({ w: 78, h: 82, l: 38, r: 38, t: 38, b: 42 })
        Canvas {
            id: shadowMaker
            width: 78; height: 82
            opacity: 0
            visible: panel.shadowUrl === ""
            onPaint: {
                // in half points, one fill per pixel (putImageData leaves a Canvas blank here)
                const ctx = getContext("2d");
                const k = 2, W = width * k, H = height * k;
                const L = root.shadowRange, off = root.shadowOffset, R = root.radius + 1;
                const Sx = 34, Sy = 38;
                // signed distance to a rounded box
                function sdf(x, y, x0, y0, x1, y1, r) {
                    const qx = Math.abs(x - (x0 + x1) / 2) - ((x1 - x0) / 2 - r);
                    const qy = Math.abs(y - (y0 + y1) / 2) - ((y1 - y0) / 2 - r);
                    return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
                }
                for (let py = 0; py < H; py++) for (let px = 0; px < W; px++) {
                    const x = (px + 0.5) / k - L, y = (py + 0.5) / k - L + off;    // from B's corner
                    const ds = sdf(x, y, 0, off, Sx, Sy + off, R);
                    let a = ds <= 0 ? 1 : Math.pow(Math.max(0, 1 - ds / L), 3);
                    const dw = sdf(x, y, 1, 1, Sx - 1, Sy - 1, R - 1);           // the window
                    a *= Math.min(1, Math.max(0, dw * k + 0.5));
                    if (a <= 0) continue;
                    ctx.fillStyle = Qt.rgba(0, 0, 0, Math.round(255 * a) / 255);
                    ctx.fillRect(px / k, py / k, 1 / k, 1 / k);
                }
                panel.shadowUrl = toDataURL("image/png");
            }
        }

        // -- windows. One delegate per Hyprland window (shown only for the active workspace),
        // so a thumbnail keeps its picture and glides when the grid changes around it.
        Repeater {
            id: thumbs
            model: Hyprland.toplevels
            delegate: Item {
                id: thumb
                readonly property bool pictured: shot.hasContent
                required property var modelData                 // HyprlandToplevel
                readonly property string address: modelData.lastIpcObject ? (modelData.lastIpcObject.address || "") : ""
                readonly property int slot: root.addresses.indexOf(address)
                readonly property var win: slot >= 0 ? root.windows[slot] : null
                readonly property var rect: slot >= 0 ? (root.grid.rects[slot] || null) : null
                readonly property bool isSel: root.spread && slot === root.selected && matched
                readonly property bool matched: root.matches(win)
                readonly property bool atHome: !root.spread
                // (Quickshell learns the active window from Hyprland's events: none yet, ask the list)
                readonly property bool focused: Hyprland.activeToplevel ? Hyprland.activeToplevel === modelData
                                                : !!(modelData.lastIpcObject && modelData.lastIpcObject.focusHistoryID === 0)

                // dragging onto the strip
                property bool dragging: false
                property bool leaving: false                  // dropped on another workspace
                property real dragX: 0
                property real dragY: 0
                property real pressX: 0
                property real pressY: 0

                // paging to another workspace (see goWorkspace)
                property bool ghost: false                    // gone from this workspace, sliding away
                property bool placeNow: false                 // jump, don't glide
                property real slideX: 0
                property int  lastSlot: -1
                // where it sits; kept when it leaves, so it can slide away from there
                readonly property real hx: win ? (atHome || !rect ? win.x : rect.x) : keptX
                readonly property real hy: win ? (atHome || !rect ? win.y : rect.y + root.labelSpace) : keptY
                readonly property real hw: win ? (atHome || !rect ? win.w : rect.w) : keptW
                readonly property real hh: win ? (atHome || !rect ? win.h : rect.h) : keptH
                property real keptX: 0
                property real keptY: 0
                property real keptW: 1
                property real keptH: 1
                onHxChanged: if (win) keptX = hx
                onHyChanged: if (win) keptY = hy
                onHwChanged: if (win) keptW = hw
                onHhChanged: if (win) keptH = hh

                visible: slot >= 0 || ghost
                scale: isSel && root.spread ? 1.025 : 1
                Behavior on scale { NumberAnimation { duration: Tide.normal; easing.type: Easing.OutCubic } }
                z: dragging || leaving ? 10 : 0
                x: hx + dragX + slideX
                y: hy + dragY
                width: hw
                height: hh
                opacity: leaving ? 0 : root.closing === address ? 0.35 : !matched ? 0.22 : dragging && root.dropWs > 0 ? 0.6 : 1
                Behavior on x       { enabled: root.animate && !thumb.dragging && !thumb.placeNow; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on y       { enabled: root.animate && !thumb.dragging && !thumb.placeNow; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on width   { enabled: root.animate && !thumb.placeNow; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on height  { enabled: root.animate && !thumb.placeNow; NumberAnimation { duration: root.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: root.curve } }
                Behavior on opacity { NumberAnimation { duration: Tide.normal } }

                // shrink around the point that was grabbed, so the strip stays in view
                transform: Scale {
                    origin.x: thumb.pressX
                    origin.y: thumb.pressY
                    xScale: thumb.dragging || thumb.leaving ? Math.min(1, root.dragWidth / thumb.width) : 1
                    yScale: xScale
                    Behavior on xScale { NumberAnimation { duration: Tide.normal; easing.type: Easing.OutCubic } }
                }

                onSlotChanged: {
                    const was = lastSlot;
                    lastSlot = slot;
                    if (slot < 0) {
                        dragging = false; dragX = 0; dragY = 0;
                        if (was >= 0 && root.paging() && !leaving) {
                            ghost = true;                     // slide out, away from where we're going
                            slideX = -root.pageDir() * root.areaW;
                            ghostDone.restart();
                        }
                        leaving = false;
                    } else if (was < 0 && root.paging()) {
                        placeNow = true;                      // start one page over...
                        ghost = false;
                        slideX = root.pageDir() * root.areaW;
                        Qt.callLater(() => { thumb.placeNow = false; thumb.slideX = 0; });   // ...and slide in
                    } else if (was < 0) {
                        slideX = 0;
                    }
                }
                Timer {
                    id: ghostDone
                    interval: root.duration
                    onTriggered: { thumb.placeNow = true; thumb.ghost = false; thumb.slideX = 0; Qt.callLater(() => thumb.placeNow = false); }
                }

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
                            source: root.markFor(thumb.modelData.lastIpcObject ? thumb.modelData.lastIpcObject.class : "")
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
                // Hyprland's shadow, while it sits where the window is
                BorderImage {
                    readonly property var c: panel.shadowCuts
                    readonly property real k: sourceSize.width > 0 ? sourceSize.width / c.w : 1   // pixels per point
                    x: -1 - root.shadowRange
                    y: -1 - root.shadowRange + root.shadowOffset
                    width: (thumb.width + 2 + 2 * root.shadowRange) * k
                    height: (thumb.height + 2 + 2 * root.shadowRange) * k
                    transformOrigin: Item.TopLeft
                    scale: 1 / k
                    source: panel.shadowUrl
                    border { left: c.l * k; right: c.r * k; top: c.t * k; bottom: c.b * k }
                    opacity: (thumb.focused ? root.shadowActive : root.shadowInactive) * (thumb.atHome ? 1 : 0)
                    visible: opacity > 0 && status === Image.Ready
                    Behavior on opacity { NumberAnimation { duration: root.duration; easing.type: Easing.InOutCubic } }
                }
                // picture of the window, with the window's own rounded corners
                ScreencopyView {
                    id: shot
                    anchors.fill: parent
                    captureSource: root.open && (thumb.slot >= 0 || thumb.ghost) ? thumb.modelData.wayland : null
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
                Rectangle {                           // Hyprland's border, likewise
                    anchors { fill: parent; margins: -1 }
                    radius: root.radius + 1
                    color: "transparent"
                    border.width: 1
                    border.color: thumb.focused ? root.borderActive : root.borderInactive
                    opacity: thumb.atHome ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: root.duration; easing.type: Easing.InOutCubic } }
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
                    text: String.fromCodePoint(0xE151)      // magnify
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
