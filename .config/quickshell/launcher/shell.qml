//@ pragma IconTheme Adwaita
// Raycast-style command palette (Tide glass theme).
// Colours, radii, spacing, fonts and timing come from Tide.qml (generated from
// ~/.config/tide/tide.toml). App icons are the white marks in ~/.config/tide/marks,
// shared with the Cmd+Tab switcher; apps without one show their own icon.
//
// Open/close:  Super+Space (Hyprland sends a "launcher\ttoggle" custom event)
//              qs -c launcher ipc call launcher toggle
// Apps:        every visible desktop entry. ./allowlist (next to this file) decides which
//              apps show: its sync script hides the rest (NoDisplay), and runs on each open.
// Ranking:     match quality first, then how often you've launched it
//              (counts kept in ~/.local/state/quickshell/by-shell/<id>/launches.json).
// Keys:        type to filter · Up/Down or Ctrl+P/N · Enter opens · Esc closes

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

ShellRoot {
    id: root

    // ---- look (Tide) -----------------------------------------------------------
    readonly property color glass:     Tide.glass
    readonly property color edge:      Tide.edge
    readonly property color fg:        Tide.fg
    readonly property color soft:      Tide.soft
    readonly property color dim:       Tide.dim
    readonly property color faint:     Tide.faint
    readonly property color sel:       Tide.hilite
    readonly property color accent:    Tide.accent
    readonly property color keyBg:     Tide.control
    readonly property string font:     Tide.font
    readonly property string iconFont: Tide.iconFont
    readonly property int    panelWidth: 620
    readonly property int    rowHeight:  Tide.rowHeight
    readonly property int    maxListHeight: 9 * Tide.rowHeight + 2 * 34 + 2 * Tide.pad
    readonly property int    markSize:   17

    readonly property string home: Quickshell.env("HOME")
    readonly property string marks: home + "/.config/tide/marks"

    // A desktop entry's white mark: by its id, then its icon name (file stem for icon paths).
    function entryMark(e) {
        const stem = (e.icon || "").split("/").pop().replace(/\.(png|svg|xpm)$/, "");
        return root.markFor([e.id, stem]);
    }

    // ---- white marks (~/.config/tide/marks): listed at start and on each open, matched by name ----
    // markIndex maps a lowercase name to its file (.svg preferred over .png).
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
    // First mark matching any of the names, as a file URL, or "" if none.
    function markFor(names) {
        for (const n of names) {
            const f = n && root.markIndex[n.toLowerCase()];
            if (f) return "file://" + root.marks + "/" + f;
        }
        return "";
    }

    // ---- state -------------------------------------------------------------------
    property bool   open: false
    property string query: ""
    property int    selected: 0          // index into root.selectable
    property var    items: []            // rows: {type:"header",label} | {type:"app"|"cmd", ...}
    property var    selectable: []       // indices of non-header rows in items

    // Desktop entries load lazily; depending on the count rebuilds once they arrive.
    readonly property int entryCount: DesktopEntries.applications.values.length
    onEntryCountChanged: rebuild()
    onQueryChanged: { selected = 0; rebuild(); }

    // ---- built-in commands ---------------------------------------------------------
    readonly property var commands: [
        { name: "Lock screen",      glyph: 0xF033E, keywords: "lock",
          cmd: ["loginctl", "lock-session"] },
        { name: "Sleep",            glyph: 0xF04B2, keywords: "suspend sleep",
          cmd: ["systemctl", "suspend"] },
        { name: "Next wallpaper",   glyph: 0xF0E09, keywords: "wallpaper background",
          cmd: [home + "/.config/hypr/scripts/wallpaper.sh", "next"] },
        { name: "Random wallpaper", glyph: 0xF0E09, keywords: "wallpaper background shuffle",
          cmd: [home + "/.config/hypr/scripts/wallpaper.sh", "random"] },
    ]

    // ---- launch counts (for ranking) -------------------------------------------------
    FileView {
        id: store
        path: Quickshell.statePath("launches.json")
        printErrors: false
        onAdapterUpdated: writeAdapter()
        onLoadFailed: writeAdapter()          // first run: create the file
        JsonAdapter {
            id: counts
            property var launches: ({})
        }
    }
    function launchCount(key) { return counts.launches[key] || 0; }
    function bumpCount(key) {
        const c = Object.assign({}, counts.launches);
        c[key] = (c[key] || 0) + 1;
        counts.launches = c;
    }

    // ---- matching ------------------------------------------------------------------
    // Score how well the query matches text (0 = no match). Prefix > word start >
    // substring > in-order letters (fuzzy).
    // Fuzzy (in-order letters) matching is only tried on names, and only when the letters
    // sit fairly close together, so short queries don't pull in unrelated apps.
    function scoreText(q, text, fuzzy) {
        if (!text) return 0;
        const t = text.toLowerCase();
        if (t === q) return 1000;
        if (t.startsWith(q)) return 800 - t.length;
        const words = t.split(/[\s\-_.]+/);
        for (const w of words) if (w.startsWith(q)) return 600 - t.length;
        if (q.length >= 2 && words.length > 1 && words.map(w => w[0] || "").join("").startsWith(q))
            return 500;                                    // initials: "gc" -> Google Chrome
        const i = t.indexOf(q);
        if (i >= 0) return q.length >= 3 ? 400 - i : 0;   // 1-2 letter mid-word hits are noise
        if (!fuzzy || q.length < 2) return 0;
        let pos = t.indexOf(q[0]), start = pos;
        if (pos < 0) return 0;
        for (const ch of q.slice(1)) {
            const j = t.indexOf(ch, pos + 1);
            if (j < 0) return 0;
            pos = j;
        }
        const span = pos - start + 1;
        if (span > q.length * 3) return 0;
        return Math.max(1, 200 - (span - q.length) * 10);
    }
    function scoreFields(q, fields) {
        let best = 0;
        fields.forEach((f, k) => {
            const s = scoreText(q, f, k === 0);
            // Name matches beat generic-name / keyword matches.
            if (s > 0) best = Math.max(best, k === 0 ? s : s * 0.6);
        });
        return best;
    }

    function rebuild() {
        const q = root.query.trim().toLowerCase();
        const apps = [];
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay) continue;
            const key = "app:" + e.id;
            const s = q ? scoreFields(q, [e.name, e.genericName, (e.keywords || []).join(" "), e.id]) : 1;
            if (s > 0) apps.push({ type: "app", key: key, name: e.name, entry: e, score: s, uses: launchCount(key) });
        }
        const cmds = [];
        for (const c of root.commands) {
            const key = "cmd:" + c.name;
            const s = q ? scoreFields(q, [c.name, c.keywords]) : 1;
            if (s > 0) cmds.push({ type: "cmd", key: key, name: c.name, glyph: c.glyph, cmd: c.cmd, score: s, uses: launchCount(key) });
        }
        const order = (a, b) => (b.score - a.score) || (b.uses - a.uses) || a.name.localeCompare(b.name);
        apps.sort(order);
        cmds.sort(order);

        const rows = [], sel = [];
        const add = (label, list) => {
            if (!list.length) return;
            rows.push({ type: "header", label: label });
            for (const it of list) { sel.push(rows.length); rows.push(it); }
        };
        // When a command matches much better than any app, show System first.
        if (q && cmds.length && (!apps.length || cmds[0].score > apps[0].score + 100)) {
            add("System", cmds); add("Applications", apps);
        } else {
            add("Applications", apps); add("System", cmds);
        }
        root.items = rows;
        root.selectable = sel;
        if (root.selected >= sel.length) root.selected = Math.max(0, sel.length - 1);
    }

    readonly property var current: selectable.length ? items[selectable[selected]] : null

    function move(delta) {
        if (!selectable.length) return;
        selected = (selected + delta + selectable.length) % selectable.length;
        list.ensureVisible();
    }

    function activate(item) {
        if (!item) return;
        bumpCount(item.key);
        if (item.type === "app") {
            const e = item.entry;
            if (e.runInTerminal) Quickshell.execDetached(["ghostty", "-e"].concat(e.command));
            else e.execute();
        } else {
            Quickshell.execDetached(item.cmd);
        }
        close();
    }

    function show() {
        // Re-apply the allowlist (hides non-listed apps); entries refresh on change.
        Quickshell.execDetached(["python3", "-I", home + "/.config/quickshell/launcher/sync-allowlist.py"]);
        markList.running = true;          // pick up marks added since the last open
        query = "";
        input.text = "";
        selected = 0;
        rebuild();
        hoverOrigin = null;
        open = true;
        list.contentY = 0;
        input.forceActiveFocus();
    }
    function close() { open = false; }
    function toggle() { open ? close() : show(); }

    // Hover selects a row only after the pointer really moves. When the palette opens
    // under a parked pointer, Wayland reports a position anyway; that first report is
    // remembered and ignored until the pointer travels a few pixels from it.
    property var hoverOrigin: null
    function hoverMoved(x, y) {
        if (hoverOrigin === true) return true;
        if (hoverOrigin === null) { hoverOrigin = Qt.point(x, y); return false; }
        if (Math.abs(x - hoverOrigin.x) + Math.abs(y - hoverOrigin.y) > 4) { hoverOrigin = true; return true; }
        return false;
    }

    // ---- triggers --------------------------------------------------------------------
    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.close(); }
        // Open with text already typed (handy for testing and scripts).
        function search(text: string): void { root.show(); input.text = text; }
        // Launch the top result for some text, e.g. "qs -c launcher ipc call launcher launch slack".
        function launch(text: string): void { root.show(); input.text = text; root.activate(root.current); }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "launcher" && f[1] === "toggle") root.toggle();
        }
    }

    // ---- window ------------------------------------------------------------------------
    PanelWindow {
        id: panel
        visible: root.open

        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }

        // Full-screen, transparent: clicking outside the palette closes it.
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "launcher"            // Hyprland's blur-palette layer rule matches this
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        MouseArea { anchors.fill: parent; onClicked: root.close() }

        Rectangle {
            id: box
            x: (parent.width - width) / 2
            y: Math.round(parent.height * 0.16)
            width: root.panelWidth
            height: header.height + 1 + listWrap.height + 1 + footer.height
            radius: Tide.radiusPanel
            color: root.glass
            border.color: root.edge
            border.width: 1
            clip: true

            MouseArea { anchors.fill: parent }   // swallow clicks so they don't close

            // -- search header
            Item {
                id: header
                width: parent.width; height: 56
                TextInput {
                    id: input
                    anchors { left: parent.left; right: parent.right; leftMargin: Tide.inset + Tide.pad; rightMargin: Tide.inset + Tide.pad
                              verticalCenter: parent.verticalCenter }
                    color: root.fg
                    selectionColor: Qt.rgba(111/255, 211/255, 238/255, 0.35)
                    selectedTextColor: root.fg
                    font { family: root.font; pixelSize: 16 }
                    clip: true
                    onTextChanged: root.query = text

                    Text {
                        visible: !input.text
                        text: "Search for apps and commands…"
                        color: root.faint
                        font: input.font
                    }

                    Keys.onPressed: (ev) => {
                        const ctrl = ev.modifiers & Qt.ControlModifier;
                        if (ev.key === Qt.Key_Escape) { root.close(); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { root.activate(root.current); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab || (ctrl && (ev.key === Qt.Key_N || ev.key === Qt.Key_J))) { root.move(1); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab || (ctrl && (ev.key === Qt.Key_P || ev.key === Qt.Key_K))) { root.move(-1); ev.accepted = true; }
                        else if (ev.key === Qt.Key_PageDown) { root.move(Math.min(8, root.selectable.length - 1 - root.selected)); ev.accepted = true; }
                        else if (ev.key === Qt.Key_PageUp) { root.move(-Math.min(8, root.selected)); ev.accepted = true; }
                    }
                }
            }
            Rectangle { y: header.height; width: parent.width; height: 1; color: root.edge }

            // -- results
            Item {
                id: listWrap
                y: header.height + 1
                width: parent.width
                height: root.items.length ? Math.min(column.height + 2 * Tide.pad, root.maxListHeight) : 64

                Text {
                    visible: !root.items.length
                    anchors.centerIn: parent
                    text: "No results"
                    color: root.dim
                    font { family: root.font; pixelSize: 13 }
                }

                Flickable {
                    id: list
                    anchors { fill: parent; margins: Tide.pad }
                    contentHeight: column.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    function ensureVisible() {
                        const it = rep.itemAt(root.selectable[root.selected]);
                        if (!it) return;
                        // Keep the section header above the first row in view too.
                        const top = root.selected === 0 ? 0 : it.y;
                        if (top < contentY) contentY = top;
                        else if (it.y + it.height > contentY + height) contentY = it.y + it.height - height;
                    }

                    Column {
                        id: column
                        width: list.width
                        Repeater {
                            id: rep
                            model: root.items
                            delegate: Item {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool isHeader: modelData.type === "header"
                                readonly property bool isSel: !isHeader && root.selectable[root.selected] === index
                                width: column.width
                                height: isHeader ? (index === 0 ? 26 : 34) : root.rowHeight

                                // section label
                                Text {
                                    visible: row.isHeader
                                    anchors { left: parent.left; leftMargin: Tide.inset; bottom: parent.bottom; bottomMargin: 6 }
                                    text: row.isHeader ? row.modelData.label : ""
                                    color: root.dim
                                    font { family: root.font; pixelSize: 11; letterSpacing: 0.2 }
                                }

                                // result row
                                Rectangle {
                                    visible: !row.isHeader
                                    anchors.fill: parent
                                    radius: Tide.radiusRow
                                    color: row.isSel ? root.sel : "transparent"
                                    Behavior on color { ColorAnimation { duration: Tide.fast } }

                                    // App: white mark if there is one, else the app's own icon
                                    Image {
                                        id: appIcon
                                        readonly property string mark: row.modelData.type === "app" ? root.entryMark(row.modelData.entry) : ""
                                        readonly property bool isMark: mark !== ""
                                        visible: row.modelData.type === "app"
                                        anchors { left: parent.left; leftMargin: Tide.inset + (20 - width) / 2; verticalCenter: parent.verticalCenter }
                                        width: isMark ? root.markSize : 20; height: width
                                        sourceSize { width: 60; height: 60 }
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true; mipmap: true
                                        opacity: isMark && !row.isSel ? 0.85 : 1.0
                                        source: row.modelData.type !== "app" ? ""
                                              : isMark ? mark
                                              : (Quickshell.iconPath(row.modelData.entry.icon, true)
                                                 || Quickshell.iconPath("application-x-executable", ""))
                                    }
                                    // Command: a plain white glyph, like the marks
                                    Text {
                                        visible: row.modelData.type === "cmd"
                                        anchors { left: parent.left; leftMargin: Tide.inset; verticalCenter: parent.verticalCenter }
                                        width: 20
                                        horizontalAlignment: Text.AlignHCenter
                                        text: row.modelData.type === "cmd" ? String.fromCodePoint(row.modelData.glyph) : ""
                                        color: root.fg
                                        opacity: row.isSel ? 1.0 : 0.85
                                        font { family: root.iconFont; pixelSize: root.markSize }
                                    }
                                    Text {
                                        anchors { left: parent.left; leftMargin: Tide.inset + 20 + 12; right: kind.left; rightMargin: 12
                                                  verticalCenter: parent.verticalCenter }
                                        text: row.isHeader ? "" : row.modelData.name
                                        color: row.isSel ? root.fg : root.soft
                                        elide: Text.ElideRight
                                        font { family: root.font; pixelSize: Tide.size; weight: Font.Medium }
                                    }
                                    Text {
                                        id: kind
                                        anchors { right: parent.right; rightMargin: Tide.inset; verticalCenter: parent.verticalCenter }
                                        text: row.modelData.type === "app" ? (row.isSel ? "Open" : "Application")
                                                                           : (row.isSel ? "Run" : "Command")
                                        color: root.faint
                                        font { family: root.font; pixelSize: 11 }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        // Only real mouse movement moves the selection, so a parked
                                        // pointer doesn't steal it while you type.
                                        onPositionChanged: (m) => {
                                            const p = mapToItem(null, m.x, m.y);
                                            if (!root.hoverMoved(p.x, p.y)) return;
                                            const i = root.selectable.indexOf(row.index);
                                            if (i >= 0 && i !== root.selected) root.selected = i;
                                        }
                                        onClicked: root.activate(row.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Rectangle { y: listWrap.y + listWrap.height; width: parent.width; height: 1; color: root.edge }

            // -- footer: selected item + key hints
            Item {
                id: footer
                y: listWrap.y + listWrap.height + 1
                width: parent.width; height: 38

                Row {
                    anchors { left: parent.left; leftMargin: Tide.inset + Tide.pad; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.current ? root.current.name : ""
                        color: root.dim
                        font { family: root.font; pixelSize: 12 }
                    }
                }

                Row {
                    anchors { right: parent.right; rightMargin: Tide.inset + Tide.pad; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "↵"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.current && root.current.type === "cmd" ? "Run" : "Open"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                    Item { width: 12; height: 1 }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "Esc"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Close"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                }
            }
        }
    }
}
