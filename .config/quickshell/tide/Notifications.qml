// Notifications: Tide's own notification service (org.freedesktop.Notifications). New ones pop up at the top right, under the bar; all of them are listed in
// quick settings (QuickSettings.qml), grouped by app. Cards: NotificationCard.qml.
//
//   pop-ups    at most 3, newest on top; they leave after 5 s (low urgency), 10 s (normal)
//              or the app's own timeout, never for critical ones; hovering any card holds
//              them all. When a fourth arrives, the oldest non-critical card makes room, so a
//              critical one (low battery) stays; a "+N more" pill counts the cards pushed off
//              and opens quick settings.
//              None while quick settings is open (its list shows them) or in Do not
//              disturb (critical ones still show).
//   history    every notification stays until dismissed, cleared, or closed by its app,
//              except "transient" ones, which go when their pop-up does.
//   replacing  a notification with the same x-canonical-private-synchronous tag as an
//              earlier one (volume, airplane mode, ...) replaces it.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland

Scope {
    id: notifs

    // Kept across config reloads (saving these files), which would otherwise turn Do not
    // disturb off and make every notification's time read "now".
    PersistentProperties {
        id: persist
        reloadableId: "notifications"
        property bool dnd: false
        property var times: ({})
    }
    property alias dnd: persist.dnd
    property bool panelOpen: false        // quick settings is showing the list
    readonly property int maxPopups: 3

    // newest first
    readonly property var list: server.trackedNotifications.values.slice().reverse()
    property alias times: persist.times   // notification id -> when it arrived (ms)
    property var popups: []               // notifications currently popped up, newest first
    property var overflow: []             // pushed off the stack by newer ones, still unread
    signal showAll()                      // the "+N more" pill: shell.qml opens quick settings
    property real now: Date.now()
    Timer { interval: 30000; running: true; repeat: true; onTriggered: notifs.now = Date.now() }

    NotificationServer {
        id: server
        keepOnReload: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        actionsSupported: true
        imageSupported: true
        extraHints: ["x-canonical-private-synchronous"]

        onNotification: (n) => {
            const tag = n.hints["x-canonical-private-synchronous"];
            if (tag)
                for (const o of server.trackedNotifications.values)
                    if (o !== n && o.hints["x-canonical-private-synchronous"] === tag) o.dismiss();
            n.tracked = true;
            const t = Object.assign({}, notifs.times);
            t[n.id] = Date.now();
            notifs.times = t;
            notifs.now = Date.now();
            n.closed.connect(() => notifs.unpop(n));
            const loud = !notifs.dnd || n.urgency === NotificationUrgency.Critical;
            if (loud && !notifs.panelOpen) notifs.pop(n);
            else if (n.transient) n.expire();
        }
    }

    // From a shell:  qs -c tide ipc call notifications clear   (or: dnd)
    IpcHandler {
        target: "notifications"
        function clear(): void { notifs.clearAll(); }
        function dnd(): void { notifs.dnd = !notifs.dnd; }
        function isDnd(): bool { return notifs.dnd; }        // for the bar's custom/dnd
    }
    // The bar shows a bell-off while Do not disturb is on (waybar/scripts/dnd.sh asks isDnd).
    onDndChanged: Quickshell.execDetached(["pkill", "-RTMIN+10", "-x", "waybar"])

    function pop(n) {
        const list = [n].concat(popups.filter(p => p !== n));
        const out = overflow.filter(p => p !== n);
        while (list.length > maxPopups) {
            // drop the oldest card that isn't critical, else the oldest
            let i = list.length - 1;
            while (i >= 0 && list[i].urgency === NotificationUrgency.Critical) i--;
            out.push(list.splice(i >= 0 ? i : list.length - 1, 1)[0]);
        }
        popups = list;
        overflow = out;
    }
    function unpop(n) {
        if (popups.indexOf(n) >= 0) popups = popups.filter(p => p !== n);
        if (overflow.indexOf(n) >= 0) overflow = overflow.filter(p => p !== n);
    }
    onPopupsChanged: if (!popups.length) overflow = []     // the pill goes with the last card
    function timedOut(n) {
        unpop(n);
        if (n.transient) n.expire();
    }
    function clearAll() {
        for (const n of server.trackedNotifications.values.slice()) n.dismiss();
        popups = [];
    }
    onPanelOpenChanged: if (panelOpen) { popups = []; overflow = []; }

    // ---- time and names --------------------------------------------------------------
    function ago(n) {
        const s = Math.max(0, (now - (times[n.id] || now)) / 1000);
        if (s < 60) return "now";
        if (s < 3600) return Math.floor(s / 60) + " min";
        if (s < 86400) return Math.floor(s / 3600) + " h";
        return Math.floor(s / 86400) + " d";
    }
    function appLabel(n) {
        if (n.appName) return n.appName;
        const e = DesktopEntries.byId(n.desktopEntry);
        return e ? e.name : "Notification";
    }

    // ---- Tide marks: white app icons from apply.py (gen/notify-icons) ------------------
    readonly property string markDir: Quickshell.env("HOME") + "/.config/tide/gen/notify-icons/icons/hicolor/scalable/apps"
    property var marks: ({})
    Process {
        running: true
        command: ["sh", "-c", "ls \"$0\"", notifs.markDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = {};
                for (const f of text.split("\n")) if (f.endsWith(".png")) m[f.slice(0, -4).toLowerCase()] = f;
                notifs.marks = m;
            }
        }
    }
    function markFor(n) {
        const keys = [n.desktopEntry, n.appName, n.appIcon, (n.appName || "").replace(/\s+/g, "-")];
        for (const k of keys) {
            if (!k) continue;
            const f = marks[k.toLowerCase()];
            if (f) return "file://" + markDir + "/" + f;
        }
        return "";
    }

    // ---- clicking a notification: its default action, else focus the app's window -------
    function activate(n) {
        const def = n.actions.find(a => a.identifier === "default");
        if (def) def.invoke();                 // invoking closes it unless it's resident
        else { focusApp(n); if (!n.resident) n.dismiss(); }
    }
    // Many apps (Ghostty, Slack, Chrome) don't raise themselves on Wayland, so ask Hyprland.
    function focusApp(n) {
        const keys = [n.desktopEntry, n.appName].filter(k => k).map(k => k.toLowerCase().replace(/\.desktop$/, ""));
        if (!keys.length) return;
        let best = null;
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject || {};
            const names = [(o.class || "").toLowerCase(), (o.initialClass || "").toLowerCase()];
            const hit = keys.some(k => names.includes(k) || names.includes(k.split(".").pop()));
            if (hit && (!best || (o.focusHistoryID ?? 1e9) < (best.focusHistoryID ?? 1e9))) best = o;
        }
        if (best && best.address)
            Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' + best.address + '" })']);
    }

    // ---- pop-ups -----------------------------------------------------------------------
    PanelWindow {
        visible: notifs.popups.length > 0 && !notifs.panelOpen
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; right: true }
        margins { top: 8; right: 12 }
        exclusionMode: ExclusionMode.Normal                // below the bar
        implicitWidth: 404
        implicitHeight: Math.max(1, stack.height)
        color: "transparent"
        mask: Region { item: stack }
        WlrLayershell.namespace: "tide-notes"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Column {
            id: stack
            width: 404
            spacing: 8
            move: Transition { NumberAnimation { property: "y"; duration: Tide.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
            add: Transition {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tide.normal }
                NumberAnimation { property: "x"; from: 24; to: 0; duration: Tide.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve }
            }
            Repeater {
                // ScriptModel keeps the cards that stay, so a new arrival doesn't restart
                // the others' timers or replay their slide-in.
                model: ScriptModel { values: notifs.popups }
                delegate: NotificationCard {
                    id: pc
                    required property var modelData
                    n: modelData
                    store: notifs
                    popup: true
                    width: 404
                    Timer {
                        interval: {
                            const n = pc.modelData;
                            const t = n.expireTimeout;           // seconds (milliseconds from some apps)
                            if (t > 0) return Math.max(2000, t > 300 ? t : t * 1000);
                            return n.urgency === NotificationUrgency.Low ? 5000 : 10000;
                        }
                        running: pc.modelData.urgency !== NotificationUrgency.Critical && !stackHover.hovered
                        onTriggered: notifs.timedOut(pc.modelData)
                    }
                }
            }
            // Cards pushed off by newer ones: click to see them all in quick settings
            Rectangle {
                visible: notifs.overflow.length > 0
                anchors.right: parent.right
                width: more.implicitWidth + 28
                height: 30
                radius: height / 2
                color: moreHover.hovered ? Qt.lighter(Tide.glass, 1.4) : Tide.glass
                border.color: Tide.edge
                border.width: 1
                Text {
                    id: more
                    anchors.centerIn: parent
                    text: "+" + notifs.overflow.length + " more"
                    color: Tide.soft
                    font { family: Tide.font; pixelSize: Tide.size - 1; weight: Font.Medium }
                }
                HoverHandler { id: moreHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: notifs.showAll() }
            }
            HoverHandler { id: stackHover }        // hovering any card holds them all
        }
    }
}
