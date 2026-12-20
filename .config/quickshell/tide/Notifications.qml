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
//              earlier one (volume, airplane mode, ...) replaces it. A burst from one app shows
//              as its newest card, the rest counted in "+N more".
//   quiet      Do not disturb, or automatically while the screen is shared (Privacy.qml);
//              turning it off while sharing overrides that until the sharing ends.
//   sound      the sound an app asks for (sound-file / sound-name), and a warning sound for
//              critical ones; none for low urgency, when quiet, or with suppress-sound. Apps
//              that play their own (Slack, browsers) don't ask, so nothing doubles up.
//   history    capped at the newest 100 (critical ones are kept).
//   keys       Super+Backspace dismisses the newest banner, Super+Return opens it,
//              Super+Shift+D toggles Do not disturb (hyprland.lua, via the IPC below).
//   per app    a card's bell-off button (on hover) mutes its app: its notifications go quietly
//              to the list (critical ones still show). Kept in muted-apps.json; the Do not
//              disturb page in quick settings lists them, to unmute.
//   reply      apps that offer an inline reply (chat apps) get a Reply button and a field.
//   DND        on until turned off, or for a while (quick settings: 1 hour, 3 hours, until
//              tomorrow morning). Calls (category call.*) and the apps in dndAllowApps still
//              come through, like critical ones.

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
        property real dndUntil: 0         // ms; 0 = until turned off
        property int dndMinutes: 0        // the choice behind it: 0, minutes, or -1 (tomorrow morning)
        property var times: ({})
    }
    property alias dnd: persist.dnd
    property alias dndUntil: persist.dndUntil
    property alias dndMinutes: persist.dndMinutes
    // Do not disturb for a while: minutes, or -1 for "until 8 tomorrow morning"; 0 = no end
    function quietFor(minutes) {
        if (minutes < 0) {
            const d = new Date();
            if (d.getHours() >= 8) d.setDate(d.getDate() + 1);
            d.setHours(8, 0, 0, 0);
            dndUntil = d.getTime();
        } else dndUntil = minutes ? Date.now() + minutes * 60000 : 0;
        dndMinutes = minutes;
        dnd = true;
    }
    Timer {
        interval: 15000; running: notifs.dnd && notifs.dndUntil > 0; repeat: true
        onTriggered: if (Date.now() >= notifs.dndUntil) { notifs.dnd = false; notifs.dndUntil = 0; }
    }
    // Muted apps, by appKey(), kept across restarts
    FileView {
        id: mutedStore
        path: Quickshell.statePath("muted-apps.json")
        printErrors: false
        onAdapterUpdated: writeAdapter()
        onLoadFailed: writeAdapter()
        JsonAdapter {
            id: mutedData
            property var apps: []         // [{ key, label }]
        }
    }
    readonly property var mutedApps: mutedData.apps
    function isMuted(n) { const k = appKey(n); return mutedData.apps.some(a => a.key === k); }
    function muteApp(n) {
        if (isMuted(n)) return;
        mutedData.apps = mutedData.apps.concat([{ key: appKey(n), label: appLabel(n) }]);
        unpop(n);
    }
    function unmuteApp(key) { mutedData.apps = mutedData.apps.filter(a => a.key !== key); }
    // The notification whose reply field is open: the pop-ups take the keyboard meanwhile
    property var replyFor: null

    // Still shown during Do not disturb: apps whose name or desktop entry contains one of these
    readonly property var dndAllowApps: ["calendar", "alarm", "clock", "reminder"]
    function allowedWhileQuiet(n) {
        if (n.urgency === NotificationUrgency.Critical) return true;
        if (/^(x-[a-z]+\.)?call/.test(n.hints["category"] || "")) return true;
        const who = ((n.appName || "") + " " + (n.desktopEntry || "")).toLowerCase();
        return dndAllowApps.some(a => who.includes(a));
    }
    property bool sharing: false          // the screen is being shared (shell.qml, from Privacy.qml)
    property bool autoAllowed: true       // turned off by hand during this sharing
    onSharingChanged: autoAllowed = true
    readonly property bool autoQuiet: sharing && autoAllowed
    readonly property bool quiet: dnd || autoQuiet
    function toggleQuiet() {
        if (quiet) { dnd = false; dndUntil = 0; if (sharing) autoAllowed = false; }
        else { dndUntil = 0; dndMinutes = 0; dnd = true; }
    }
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
        inlineReplySupported: true
        imageSupported: true
        extraHints: ["x-canonical-private-synchronous", "sound-file", "sound-name", "suppress-sound", "category"]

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
            n.closed.connect(() => { notifs.unpop(n); notifs.forget(n); });
            const muted = notifs.isMuted(n) && n.urgency !== NotificationUrgency.Critical;
            const loud = !muted && (!notifs.quiet || notifs.allowedWhileQuiet(n));
            if (loud) notifs.chime(n);
            if (loud && !notifs.panelOpen) notifs.pop(n);
            else if (n.transient) n.expire();
            notifs.trim();
        }
    }

    // From a shell:  qs -c tide ipc call notifications clear   (or: dnd)
    IpcHandler {
        target: "notifications"
        function clear(): void { notifs.clearAll(); }
        function dnd(): void { notifs.toggleQuiet(); }
        function isDnd(): bool { return notifs.quiet; }      // for the bar's custom/dnd
        function dndReason(): string { return notifs.dnd ? "on" : notifs.autoQuiet ? "sharing" : "off"; }
        function dndUntil(): string { return notifs.dnd && notifs.dndUntil ? notifs.untilText(notifs.dndUntil) : ""; }
        function dndFor(minutes: int): void { notifs.quietFor(minutes); }
        // the newest banner: dismiss it, or open it (its default action, else its app)
        function dismissNewest(): void { if (notifs.popups.length) notifs.popups[0].dismiss(); }
        function activateNewest(): void { if (notifs.popups.length) notifs.activate(notifs.popups[0]); }
        // close the notification with this synchronous tag (e.g. resize mode's hint when it ends)
        function dismissTag(tag: string): void {
            for (const o of server.trackedNotifications.values.slice())
                if (o.hints["x-canonical-private-synchronous"] === tag) o.dismiss();
        }
    }
    // The bar shows a bell-off while it's quiet (waybar/scripts/dnd.sh asks isDnd).
    onQuietChanged: Quickshell.execDetached(["pkill", "-RTMIN+10", "-x", "waybar"])

    function chime(n) {
        const h = n.hints || {};
        if (h["suppress-sound"] === true || h["suppress-sound"] === "true" || n.urgency === NotificationUrgency.Low) return;
        const file = h["sound-file"], name = h["sound-name"];
        if (file) Quickshell.execDetached(["canberra-gtk-play", "-f", String(file).replace(/^file:\/\//, "")]);
        else if (name) Quickshell.execDetached(["canberra-gtk-play", "-i", String(name)]);
        else if (n.urgency === NotificationUrgency.Critical) Quickshell.execDetached(["canberra-gtk-play", "-i", "dialog-warning"]);
    }
    function forget(n) {                  // its arrival time isn't needed once it's gone
        if (!(n.id in times)) return;
        const t = Object.assign({}, times); delete t[n.id]; times = t;
    }
    readonly property int maxHistory: 100
    function trim() {
        const all = server.trackedNotifications.values;     // oldest first
        let extra = all.length - maxHistory;
        for (const o of all.slice()) {
            if (extra <= 0) break;
            if (o.urgency !== NotificationUrgency.Critical) { o.dismiss(); extra--; }
        }
    }
    function appKey(n) { return (n.desktopEntry || n.appName || "?").toLowerCase(); }

    function pop(n) {
        const out = overflow.filter(p => p !== n);
        // a burst from one app: its newest card stands for the rest
        const same = p => p !== n && p.urgency !== NotificationUrgency.Critical
                          && n.urgency !== NotificationUrgency.Critical && appKey(p) === appKey(n);
        for (const p of popups) if (same(p)) out.push(p);
        const list = [n].concat(popups.filter(p => p !== n && !same(p)));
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
    // opening quick settings clears the pop-ups; a reply started in either ends with the switch
    onPanelOpenChanged: { replyFor = null; if (panelOpen) { popups = []; overflow = []; } }

    // ---- time and names --------------------------------------------------------------
    function untilText(ms) {              // "3:15 PM", or "tomorrow 8:00 AM"
        const d = new Date(ms), t = Tide.time(d);
        return d.toDateString() === new Date().toDateString() ? t : "tomorrow " + t;
    }
    function clockTime(n) {               // "3:42 PM", or "Dec 18, 3:42 PM" before today
        const t = times[n.id];
        if (!t) return "";
        const d = new Date(t), time = Tide.time(d);
        return d.toDateString() === new Date().toDateString() ? time
             : d.toLocaleDateString(Qt.locale(), "MMM d") + ", " + time;
    }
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
        // the keyboard only while a pop-up's reply field is open (not one in quick settings)
        WlrLayershell.keyboardFocus: notifs.replyFor && notifs.popups.indexOf(notifs.replyFor) >= 0
                                     ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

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
                                 && notifs.replyFor !== pc.modelData && !pc.expanded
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
