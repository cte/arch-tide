//@ pragma IconTheme Adwaita
// Mac-style app switcher panel for Hyprland, drawn as a list grouped by workspace:
// the workspace number sits in the left margin (a thin line joins apps that share one),
// then each app's white logo mark, its name and its window title.
// (The pragma above gives Qt an icon theme; without a desktop environment it has none.)
//
// Hyprland's Lua config (~/.config/hypr/appswitch.lua) decides the order and which app is
// selected, and sends the state here as custom events (hl.dsp.event):
//   appswitch \t show \t <selected, 1-based> \t <current workspace>
//             \t <class> \t <name> \t <title> \t <workspace> \t <address> \t <class> ...
//   appswitch \t hide
// This file draws, and passes mouse hover/clicks back as require("appswitch").select/pick(i).
// Beside the list, a picture of the selected window (a screen copy taken as it's selected),
// so two windows of one app can be told apart.
// Run with: qs -c appswitch
//
// Icons, first match wins:
//   1. ~/.config/tide/marks/<window class>.svg or .png: a white logo mark (see its README)
//   2. the app's own icon, trimmed and evened out by trim-icon.py (cached in
//      ~/.cache/quickshell/appswitch-icons; delete it to rebuild)
//   3. a monogram tile, for apps with no icon at all

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    // tide/apply.py --reload: pick up a new gen/Tide.qml (token changes), keeping state
    IpcHandler { target: "shell"; function reload(): void { Quickshell.reload(false); } }
    id: root

    // ---- look: colours, radii, spacing, fonts and timing come from Tide.qml
    // (generated from ~/.config/tide/tide.toml); only the switcher's own sizes live here.
    readonly property int    panelWidth: 460
    readonly property int    pad:        Tide.pad
    readonly property int    gutter:     28    // left margin holding the workspace numbers
    readonly property int    rowHeight:  Tide.rowHeight
    readonly property int    iconBox:    20
    readonly property int    markSize:   17
    readonly property color  panelColor: Tide.glass
    readonly property color  panelEdge:  Tide.edge
    readonly property color  hiliteColor: Tide.hilite
    readonly property color  fg:         Tide.fg
    readonly property color  fgSoft:     Tide.soft
    readonly property color  fgDim:      Tide.dim
    readonly property color  lineDim:    Tide.line
    readonly property color  accent:     Tide.accent
    readonly property color  lineAccent: Tide.accentLine
    readonly property int    inset:      Tide.inset
    readonly property string font:       Tide.font
    readonly property int    showDelay:  110   // ms; a quick tap switches without flashing the panel
    readonly property int    previewWidth: 300 // the selected window's picture, right of the list
    readonly property int    previewMinHeight: 190

    readonly property string home:      Quickshell.env("HOME")
    readonly property string marks:     home + "/.config/tide/marks"
    readonly property string iconCache: home + "/.cache/quickshell/appswitch-icons"
    readonly property string trimmer:   home + "/.config/quickshell/appswitch/trim-icon.py"

    // ---- state from Hyprland ----------------------------------------------
    property var    apps: []        // [{ cls, name, title, ws, address }] in display order
    property int    selected: 0     // 0-based
    // Where the pointer was when the panel opened (panel coordinates), and whether it has
    // travelled since. Until it has, hover selects nothing: a pointer resting where the
    // panel opens (focusing a window puts it there) must not steal the selection.
    property point  pointerStart: Qt.point(-1, -1)
    property bool   pointerMoved: false
    property string currentWs: ""
    property bool   wanted: false   // switcher is open (panel shows after showDelay)

    // Desktop entries load lazily: reading the list at startup loads them, and
    // depending on its length makes icons/names refresh once they arrive.
    readonly property int entryCount: DesktopEntries.applications.values.length

    // The selected window, for its picture
    readonly property var selectedToplevel: {
        const a = apps[selected] ? apps[selected].address : "";
        if (!a) return null;
        const t = Hyprland.toplevels.values.find(t => t.address === a);
        return t && t.wayland ? t : null;
    }

    function entryFor(cls) {
        return root.entryCount >= 0 ? DesktopEntries.heuristicLookup(cls) : null;
    }

    // The app's own icon as { name, url }: name (theme name or file path) goes to trim-icon.py,
    // url is what Qt can draw meanwhile. null if it has none.
    function iconFor(cls) {
        const e = entryFor(cls);
        const candidates = [e ? e.icon : "", cls, cls.toLowerCase(), cls.split(".").pop().toLowerCase()];
        for (const c of candidates) {
            if (!c) continue;
            if (c.startsWith("/")) return { name: c, url: "file://" + c };
            const p = Quickshell.iconPath(c, true);
            if (p) return { name: c, url: p };
        }
        return null;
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

    function nameFor(app) {
        const e = entryFor(app.cls);
        return (e && e.name) ? e.name : app.name;
    }

    // Window title without a trailing " - Slack" / " — Google Chrome", and blank if it only repeats the name.
    function titleFor(app, name) {
        let t = (app.title || "").trim();
        for (const sep of [" - ", " — ", " – "]) {
            if (t.endsWith(sep + name)) t = t.slice(0, -(sep.length + name.length)).trim();
        }
        return t === name ? "" : t;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.split("\t");
            if (f[0] !== "appswitch") return;

            if (f[1] === "show") {
                const list = [];
                for (let i = 4; i < f.length; i += 5)
                    list.push({ cls: f[i], name: f[i + 1] || f[i], title: f[i + 2] || "", ws: f[i + 3] || "",
                                address: (f[i + 4] || "").replace(/^0x/, "") });
                root.apps = list;
                root.currentWs = f[3] || "";
                root.selected = Math.max(0, parseInt(f[2]) - 1);
                if (!root.wanted) {
                    root.wanted = true; delayTimer.restart(); markList.running = true;
                    root.pointerStart = Qt.point(-1, -1); root.pointerMoved = false;
                }
            } else if (f[1] === "hide") {
                root.wanted = false;
                delayTimer.stop();
                panel.visible = false;
            }
        }
    }

    Timer {
        id: delayTimer
        interval: root.showDelay
        onTriggered: if (root.wanted) panel.visible = true
    }

    PanelWindow {
        id: panel
        visible: false

        // Show on the monitor you're working on.
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }

        // No anchors: the compositor centers it. Never take keyboard focus,
        // so the held key and Tab keep going to Hyprland.
        WlrLayershell.namespace: "appswitch"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"

        implicitWidth:  box.width
        implicitHeight: box.height

        Rectangle {
            id: box
            width:  root.panelWidth + (root.selectedToplevel ? root.previewWidth + root.pad : 0)
            height: Math.max(list.height, root.selectedToplevel ? root.previewMinHeight : 0) + root.pad * 2
            radius: Tide.radiusPanel
            color: root.panelColor
            border.color: root.panelEdge
            border.width: 1

            // Selection highlight, slides between rows (the margin stays outside it).
            Rectangle {
                x: root.pad + root.gutter
                y: root.pad + root.selected * root.rowHeight
                width: root.panelWidth - root.pad * 2 - root.gutter
                height: root.rowHeight
                radius: Tide.radiusRow
                color: root.hiliteColor
                Behavior on y { NumberAnimation { duration: Tide.fast; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
            }

            // The selected window's picture, fitted into the column right of the list
            Item {
                id: preview
                visible: root.selectedToplevel !== null
                x: root.panelWidth; y: root.pad
                width: root.previewWidth; height: box.height - root.pad * 2
                Rectangle { anchors.fill: parent; radius: Tide.radiusRow; color: Qt.rgba(0, 0, 0, 0.18) }
                ScreencopyView {
                    id: shot
                    anchors.centerIn: parent
                    // fit the window's shape into the column
                    readonly property real ratio: sourceSize.height > 0 ? sourceSize.width / sourceSize.height : 16 / 10
                    width: Math.min(parent.width - 12, (parent.height - 12) * ratio)
                    height: width / ratio
                    captureSource: panel.visible && root.selectedToplevel ? root.selectedToplevel.wayland : null
                    live: false
                }
            }

            Column {
                id: list
                x: root.pad; y: root.pad
                width: root.panelWidth - root.pad * 2

                Repeater {
                    model: root.apps
                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool isSel: index === root.selected
                        readonly property string name: root.nameFor(modelData)
                        readonly property bool firstInWs: index === 0 || root.apps[index - 1].ws !== modelData.ws
                        readonly property bool lastInWs: index === root.apps.length - 1 || root.apps[index + 1].ws !== modelData.ws
                        readonly property bool isCurrentWs: modelData.ws === root.currentWs
                        opacity: modelData.ws === "–" && !isSel ? 0.55 : 1     // minimized (appswitch.lua)
                        width: list.width
                        height: root.rowHeight

                        // Mouse (while Cmd is held, as on macOS): moving over a row selects it,
                        // clicking switches to it. Hover reacts only once the pointer has
                        // travelled a few pixels since the panel opened. Qt reports a "move"
                        // whenever a row appears under the pointer, and rows are rebuilt on
                        // every Tab, so a resting pointer would otherwise keep selecting.
                        MouseArea {
                            anchors.fill: parent
                            anchors.leftMargin: root.gutter
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: mouse => {
                                if (!root.pointerMoved) {
                                    const p = mapToItem(box, mouse.x, mouse.y);
                                    if (root.pointerStart.x < 0) { root.pointerStart = p; return; }
                                    if (Math.abs(p.x - root.pointerStart.x) + Math.abs(p.y - root.pointerStart.y) < 6) return;
                                    root.pointerMoved = true;
                                }
                                if (row.isSel) return;
                                root.selected = row.index;   // instant feedback; Hyprland echoes it back
                                Hyprland.dispatch(`function() require("appswitch").select(${row.index + 1}) end`);
                            }
                            onClicked: Hyprland.dispatch(`function() require("appswitch").pick(${row.index + 1}) end`)
                        }

                        // ---- margin: workspace number on a group's first row, a line joining the rest
                        Text {
                            visible: row.firstInWs
                            x: 0; width: root.gutter
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: row.modelData.ws
                            color: row.isCurrentWs ? root.accent : root.fgDim
                            font.family: root.font
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        Rectangle {
                            visible: !(row.firstInWs && row.lastInWs)
                            x: Math.round(root.gutter / 2); width: 1
                            radius: 1
                            y: row.firstInWs ? root.rowHeight / 2 + 10 : 0
                            height: (row.lastInWs ? root.rowHeight / 2 + 6 : root.rowHeight) - y
                            color: row.isCurrentWs ? root.lineAccent : root.lineDim
                        }

                        // ---- icon: white mark, else trimmed app icon, else monogram
                        Item {
                            id: iconArea
                            x: root.gutter + root.inset
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.iconBox; height: root.iconBox

                            Image {
                                id: icon
                                readonly property var appIcon: root.iconFor(row.modelData.cls)
                                readonly property string trimmed: root.iconCache + "/" + row.modelData.cls + ".png"
                                readonly property string mark: root.markFor([row.modelData.cls])
                                readonly property var sources: (mark ? [mark] : []).concat(appIcon ? ["file://" + trimmed, appIcon.url] : [])
                                readonly property bool isMark: mark !== "" && stage === 0
                                property int stage: 0
                                anchors.centerIn: parent
                                width:  isMark ? root.markSize : root.iconBox
                                height: isMark ? root.markSize : root.iconBox
                                visible: stage < sources.length && status === Image.Ready
                                source: stage < sources.length ? sources[stage] : ""
                                sourceSize.width: 60; sourceSize.height: 60
                                fillMode: Image.PreserveAspectFit
                                cache: false
                                smooth: true; mipmap: true
                                opacity: isMark && !row.isSel ? 0.85 : 1.0
                                onStatusChanged: {
                                    if (status !== Image.Error) return;
                                    if (source.toString() === "file://" + trimmed)   // no trimmed copy yet: make one
                                        Quickshell.execDetached(["python3", "-I", root.trimmer, appIcon.name, trimmed]);
                                    Qt.callLater(() => stage += 1);   // not inside the source binding's own update
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 1
                                visible: icon.stage >= icon.sources.length
                                radius: 5
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#16414f" }
                                    GradientStop { position: 1.0; color: "#0d2a34" }
                                }
                                border.color: Qt.rgba(111/255, 211/255, 238/255, 0.25)
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: row.name.charAt(0).toUpperCase()
                                    color: root.accent
                                    font.family: root.font
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }
                        }

                        Text {
                            id: nameText
                            anchors.left: iconArea.right
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.name
                            color: row.isSel ? root.fg : root.fgSoft
                            font.family: root.font
                            font.pixelSize: Tide.size
                            font.weight: Font.Medium
                        }

                        Text {
                            anchors.left: nameText.right
                            anchors.leftMargin: 16
                            anchors.right: parent.right
                            anchors.rightMargin: root.inset
                            anchors.baseline: nameText.baseline   // sit on the name's line, not just centred
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                            text: root.titleFor(row.modelData, row.name)
                            color: root.fgDim
                            font.family: root.font
                            font.pixelSize: Tide.sizeSmall
                        }
                    }
                }
            }
        }
    }
}
