// Quick settings: one glass panel at the top right, under the bar.
// Open/close: Hyprland custom event "quick\ttoggle" (the bar's system icons and its
// now-playing chip send it via ~/.config/waybar/scripts/quick-settings.sh).
//
//   header      battery, then lock / sleep / power menu
//   tiles       Wi-Fi, Bluetooth, stay awake, power mode, airplane mode, do not disturb;
//               a tile's chevron segment opens its list (networks, devices, power modes, how long
//               to stay awake: until turned off, or 30 min to 4 h, which then turns itself off)
//   sliders     volume (its chevron opens Sound: output device, microphone level, mute
//               and input device) and brightness
//   now playing any MPRIS player (Spotify, browsers, ...), when one is around; click the cover
//               or title to bring the player forward
//   notifications  the list from Notifications.qml, newest first, grouped by app
//
// Escape (or a click outside) closes it; on a list page Escape goes back first.
// Keyboard (Super+A opens it): Tab / Shift+Tab or the arrows move a focus ring; Space or
// Enter toggles a tile or presses a button; Left/Right on a slider change it by 5 % (Space
// mutes the volume). A tile's chevron is a stop of its own: Enter there opens its page, and
// going back returns to it.

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import Quickshell.Widgets

Scope {
    id: qs

    property bool open: false
    required property var notes             // Notifications.qml
    property string page: "main"            // main | wifi | bt | sound | power | awake
    readonly property int panelWidth: 404
    readonly property int gap: 8

    // Lucide glyphs (ttf-lucide-font; lucide.dev/icons)
    readonly property var ic: ({ "sunset": 0xE17A, "shield-check": 0xE1FF, "shield-off": 0xE15A, "server": 0xE153,
                                 "monitor": 0xE11D, "file-up": 0xE32A, "audio-lines": 0xE55A, "wifi": 0xE1AE, "wifi-off": 0xE1AF, "wifi-low": 0xE5F8, "wifi-high": 0xE5F7,
        "bluetooth": 0xE05C, "bluetooth-off": 0xE1B9, "bluetooth-connected": 0xE1B8, "coffee": 0xE096,
        "gauge": 0xE1BF, "zap": 0xE1B4, "leaf": 0xE2DE, "send": 0xE152, "bell": 0xE059, "bell-off": 0xE05A,
        "volume-x": 0xE1AC, "volume": 0xE1A9, "volume-1": 0xE1AA, "volume-2": 0xE1AB, "sun": 0xE178,
        "sun-dim": 0xE299, "lock": 0xE10B, "moon": 0xE11E, "power": 0xE140, "chevron-right": 0xE06F,
        "chevron-left": 0xE06E, "check": 0xE06C, "skip-back": 0xE15F, "skip-forward": 0xE160, "play": 0xE13C,
        "pause": 0xE12E, "music": 0xE122, "battery": 0xE053, "battery-low": 0xE056, "battery-medium": 0xE057,
        "battery-full": 0xE055, "battery-charging": 0xE054, "plug-zap": 0xE45C, "headphones": 0xE0F1,
        "speaker": 0xE166, "settings": 0xE154, "mouse": 0xE28E, "keyboard": 0xE284, "smartphone": 0xE163,
        "laptop": 0xE1CD, "gamepad-2": 0xE0DF, "mic": 0xE118, "mic-off": 0xE119, "timer": 0xE1E0 })
    function glyph(name) { return String.fromCodePoint(ic[name] || ic["settings"]); }

    function toggle() {
        if (open) { close(); return; }
        page = "main";
        kbd = false;
        opener = null;
        brightRead.running = true;
        rfkillRead.running = true;
        open = true;
    }
    function close() { open = false; pskFor = ""; }

    // ---- keyboard ----------------------------------------------------------------------
    property bool kbd: false                // the focus ring shows once a key moves it
    property Item opener: null              // the chevron that opened a list page, for back
    // Arrow keys and Tab walk the focus chain (every visible stop, in layout order).
    function navKey(item, ev, adjusts) {
        const k = ev.key;
        const fwd = k === Qt.Key_Tab || k === Qt.Key_Down || (!adjusts && k === Qt.Key_Right) ? true
                  : k === Qt.Key_Backtab || k === Qt.Key_Up || (!adjusts && k === Qt.Key_Left) ? false : null;
        if (fwd === null) return false;
        kbd = true;
        const next = item.nextItemInFocusChain(fwd);
        if (next) next.forceActiveFocus(fwd ? Qt.TabFocusReason : Qt.BacktabFocusReason);
        ev.accepted = true;
        return true;
    }
    function isPress(ev) { return ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter; }
    function openPage(name, from) { opener = from || null; page = name; }
    onPageChanged: if (kbd) Qt.callLater(() => {
        if (page === "main" && opener && opener.visible) opener.forceActiveFocus();
        else { const first = box.nextItemInFocusChain(true); if (first) first.forceActiveFocus(); }
    })
    // The password field takes keyboard focus; give it back when it goes, so Esc works.
    onPskForChanged: if (pskFor === "" && open) box.forceActiveFocus()
    function back() { if (page !== "main") { page = "main"; pskFor = ""; } else close(); }

    // Also from a shell:  qs -c tide ipc call quick toggle   (or: open wifi | bt | sound | power)
    IpcHandler {
        target: "quick"
        function toggle(): void { qs.toggle(); }
        function open(page: string): void { if (!qs.open) qs.toggle(); qs.page = page || "main"; }
        function close(): void { qs.close(); }
        // Stay awake for some minutes (0 = until turned off; -1 turns it off)
        function awake(minutes: int): void { if (minutes < 0) qs.stopAwake(); else qs.stayAwake(minutes); }
        function night(): void { qs.setNight(!qs.nightLight); }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "quick" && f[1] === "toggle") qs.toggle();
            if (f[0] === "osd" && f[1] === "brightness" && qs.open) brightRead.running = true;
        }
    }

    // ---- battery ---------------------------------------------------------------------
    readonly property var battery: UPower.displayDevice
    readonly property real batteryPct: {
        const p = battery ? battery.percentage : 0;
        return p <= 1 ? p * 100 : p;
    }
    readonly property bool charging: battery && battery.state === UPowerDeviceState.Charging
    readonly property bool plugged: battery && (battery.state === UPowerDeviceState.FullyCharged
                                                || battery.state === UPowerDeviceState.PendingCharge)
    function duration(s) {
        const m = Math.round(s / 60);
        if (m < 60) return m + " min";
        return Math.floor(m / 60) + " h " + (m % 60) + " min";
    }
    readonly property string batteryNote: {
        if (!battery) return "";
        if (charging) return battery.timeToFull > 0 ? "Charging · full in " + duration(battery.timeToFull) : "Charging";
        if (battery.state === UPowerDeviceState.FullyCharged) return "Fully charged";
        if (plugged) return "Plugged in";
        return battery.timeToEmpty > 0 ? "About " + duration(battery.timeToEmpty) + " left" : "On battery";
    }
    readonly property string batteryGlyph: charging ? "battery-charging" : plugged ? "plug-zap"
        : batteryPct < 25 ? "battery-low" : batteryPct < 60 ? "battery-medium" : "battery-full"

    // ---- Wi-Fi -----------------------------------------------------------------------
    readonly property var wifi: {
        const ds = Networking.devices.values;
        for (const d of ds) if (d.type === DeviceType.Wifi) return d;
        return null;
    }
    readonly property var wifiNetworks: {
        if (!wifi) return [];
        const ns = wifi.networks.values.slice();
        ns.sort((a, b) => (b.connected - a.connected) || (b.known - a.known) || (b.signalStrength - a.signalStrength));
        return ns;
    }
    readonly property var wifiCurrent: {
        for (const n of wifiNetworks) if (n.connected) return n;
        return null;
    }
    function wifiGlyph(s) { return s < 0.3 ? "wifi-low" : s < 0.6 ? "wifi-high" : "wifi"; }
    function secured(n) { return n.security !== undefined && n.security !== WifiSecurityType.Open; }
    property string pskFor: ""              // network asking for a password, by name
    // The last network that failed to connect, by name, and why. A password problem opens the
    // password field again (a saved network whose password changed takes the new one there).
    property string wifiFailName: ""
    property string wifiFailText: ""
    function wifiFailed(n, reason) {
        const pw = secured(n) && (reason === ConnectionFailReason.NoSecrets || reason === ConnectionFailReason.WifiAuthTimeout
                                  || reason === ConnectionFailReason.WifiClientFailed);
        wifiFailName = n.name;
        wifiFailText = pw ? "Couldn't connect · wrong password?" : "Couldn't connect";
        if (pw) pskFor = n.name;
    }
    Binding { target: qs.wifi; property: "scannerEnabled"; value: qs.open && qs.page === "wifi"; when: qs.wifi !== null }

    // ---- Bluetooth -------------------------------------------------------------------
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool btOn: adapter !== null && adapter.enabled
    readonly property var btDevices: {
        if (!adapter) return [];
        // unpaired devices that only announce their address are noise (phones, TVs, beacons nearby)
        const bare = /^([0-9A-F]{2}[-:]){5}[0-9A-F]{2}$/i;
        const ds = adapter.devices.values.filter(d => d.paired || (d.name !== "" && !bare.test(d.name)));
        ds.sort((a, b) => (b.connected - a.connected) || (b.paired - a.paired) || a.name.localeCompare(b.name));
        return ds;
    }
    readonly property var btConnected: btDevices.filter(d => d.connected)
    Binding { target: qs.adapter; property: "discovering"; value: qs.open && qs.page === "bt"; when: qs.adapter !== null && qs.adapter.enabled }
    function btGlyph(d) {
        const i = d.icon || "";
        if (i.includes("mouse")) return "mouse";
        if (i.includes("keyboard")) return "keyboard";
        if (i.includes("head") || i.includes("audio")) return "headphones";
        if (i.includes("phone")) return "smartphone";
        if (i.includes("computer")) return "laptop";
        if (i.includes("gaming")) return "gamepad-2";
        return "bluetooth";
    }
    function btActivate(d) {
        if (d.connected) d.disconnect();
        else if (d.paired) d.connect();
        else { d.trusted = true; d.pair(); }
    }

    // ---- power mode ------------------------------------------------------------------
    readonly property var profiles: [
        { p: PowerProfile.PowerSaver,  name: "Power saver", glyph: "leaf" },
        { p: PowerProfile.Balanced,    name: "Balanced",    glyph: "gauge" },
        { p: PowerProfile.Performance, name: "Performance", glyph: "zap" }
    ]
    readonly property var profileNow: {
        for (const x of profiles) if (x.p === PowerProfiles.profile) return x;
        return profiles[1];
    }
    function cycleProfile() {
        const i = profiles.indexOf(profileNow);
        let n = (i + 1) % 3;
        if (profiles[n].p === PowerProfile.Performance && !PowerProfiles.hasPerformanceProfile) n = 0;
        PowerProfiles.profile = profiles[n].p;
    }

    // ---- stay awake: a logind idle inhibitor, which hypridle honours -----------------
    // For a set time, like PowerToys Awake: awakeFor minutes (0 = until turned off), ending at
    // awakeUntil (ms since the epoch); then it turns itself off.
    PersistentProperties {                   // survives config reloads
        id: persist; reloadableId: "quick"
        property bool awake: false
        property int awakeFor: 0
        property real awakeUntil: 0
    }
    property alias awake: persist.awake
    property alias awakeFor: persist.awakeFor
    property alias awakeUntil: persist.awakeUntil
    readonly property var awakeChoices: [0, 30, 60, 120, 240]

    // Night light: hyprsunset (started by Hyprland, warm at login if this was on) changed over
    // its IPC. On is remembered as the file ~/.local/state/tide/nightlight.
    readonly property int nightTemp: 4000
    property bool nightLight: false
    Process {
        running: true
        command: ["sh", "-c", 'test -e "$HOME/.local/state/tide/nightlight" && echo on']
        stdout: StdioCollector { onStreamFinished: qs.nightLight = text.trim() === "on" }
    }
    function setNight(on) {
        nightLight = on;
        Quickshell.execDetached(["sh", "-c", on
            ? 'mkdir -p "$HOME/.local/state/tide" && : > "$HOME/.local/state/tide/nightlight"; pidof -q hyprsunset || { setsid -f hyprsunset -i; sleep 0.3; }; hyprctl hyprsunset temperature ' + nightTemp
            : 'rm -f "$HOME/.local/state/tide/nightlight"; hyprctl hyprsunset identity'])
    }
    function awakeLabel(m) { return m === 0 ? "Until I turn it off" : m < 60 ? "For " + m + " minutes" : m === 60 ? "For 1 hour" : "For " + m / 60 + " hours"; }
    // Tailscale: read with the CLI (the user is its operator, so up/down need no password).
    // Polled while the panel is open; the tile and the Tailscale page show it.
    property bool tsAvailable: false
    property bool tsUp: false
    property string tsState: ""           // BackendState: Running, Stopped, NeedsLogin, ...
    property var tsPeers: []              // [{ name, ip, os, online, lastSeen, exit, target }]
    property bool tsBusy: false
    Process {
        id: tsRead
        command: ["sh", "-c", "tailscale status --json && echo @@TARGETS && tailscale file cp --targets 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("@@TARGETS");
                let s;
                try { s = JSON.parse(parts[0]); } catch (e) { qs.tsAvailable = false; return; }
                qs.tsAvailable = true;
                qs.tsState = s.BackendState || "";
                qs.tsUp = qs.tsState === "Running";
                const targets = (parts[1] || "").split("\n").map(l => l.split("\t")[0].trim()).filter(x => x);
                const peers = Object.values(s.Peer || {}).map(p => ({
                    name: p.HostName || (p.DNSName || "").split(".")[0],
                    ip: (p.TailscaleIPs || [])[0] || "",
                    os: (p.OS || "").toLowerCase(),
                    online: !!p.Online,
                    lastSeen: p.LastSeen ? Date.parse(p.LastSeen) : 0,
                    exit: !!p.ExitNode,
                    target: targets.indexOf((p.TailscaleIPs || [])[0]) >= 0
                }));
                peers.sort((a, b) => (b.online - a.online) || a.name.localeCompare(b.name));
                qs.tsPeers = peers;
            }
        }
    }
    Timer { interval: 5000; running: qs.open; repeat: true; triggeredOnStart: true
            onTriggered: if (!tsRead.running) tsRead.running = true }
    Component.onCompleted: tsRead.running = true
    Process {
        id: tsToggle
        onExited: { qs.tsBusy = false; tsRead.running = true;
                    Quickshell.execDetached(["pkill", "-RTMIN+13", "-x", "waybar"]); }
    }
    function setTailscale(on) {
        if (tsBusy) return;
        tsBusy = true;
        tsToggle.command = ["tailscale", on ? "up" : "down"];
        tsToggle.running = true;
    }
    function tsSub() {
        if (tsBusy) return qs.tsUp ? "Disconnecting…" : "Connecting…";
        if (tsState === "NeedsLogin") return "Needs sign-in";
        if (!tsUp) return "Off";
        const n = tsPeers.filter(p => p.online).length;
        return n === 1 ? "1 device online" : n + " devices online";
    }
    function seenText(p) {
        if (p.exit) return "Exit node · online";
        if (p.online) return p.ip + " · online";
        if (!(p.lastSeen > 0)) return p.ip + " · offline";       // never seen (Tailscale says year 1)
        const h = (Date.now() - p.lastSeen) / 3600000;
        return p.ip + " · seen " + (h < 1 ? "just now" : h < 24 ? Math.round(h) + " h ago" : Math.round(h / 24) + " d ago");
    }
    function sendTo(p) {
        qs.close();
        Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/taildrop.py", "send", p.ip, p.name]);
    }

    function timeOf(ms) { return Tide.time(new Date(ms)); }
    function stayAwake(minutes) {
        awakeFor = minutes;
        awakeUntil = minutes ? Date.now() + minutes * 60000 : 0;
        if (awake) { awake = false; Qt.callLater(() => { qs.awake = true; }); }   // new reason for logind
        else awake = true;
    }
    function stopAwake() { awake = false; awakeFor = 0; awakeUntil = 0; }
    Process {
        running: qs.awake
        command: ["systemd-inhibit", "--what=idle", "--who=Tide",
                  "--why=" + (qs.awakeUntil ? "Staying awake until " + qs.timeOf(qs.awakeUntil) : "Staying awake until turned off"),
                  "sleep", "infinity"]
    }
    Timer {     // ends a timed stay-awake (also after a reload or a sleep)
        interval: 15000; repeat: true; triggeredOnStart: true
        running: qs.awake && qs.awakeUntil > 0
        onTriggered: if (Date.now() >= qs.awakeUntil) qs.stopAwake()
    }
    onAwakeChanged: refreshAwake.restart()
    Timer { id: refreshAwake; interval: 300; onTriggered: Quickshell.execDetached(["pkill", "-RTMIN+9", "-x", "waybar"]) }

    // ---- airplane mode: every radio soft-blocked (rfkill) -----------------------------
    property bool airplane: false
    Process {
        id: rfkillRead
        command: ["sh", "-c", "cat /sys/class/rfkill/rfkill*/soft 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const v = text.trim().split(/\s+/).filter(x => x !== "");
                qs.airplane = v.length > 0 && v.every(x => x === "1");
            }
        }
    }
    Process {
        running: true
        command: ["stdbuf", "-oL", "rfkill", "event"]
        stdout: SplitParser { onRead: rfkillSettle.restart() }
    }
    Timer { id: rfkillSettle; interval: 300; onTriggered: rfkillRead.running = true }

    // ---- notifications: one group per app, newest first --------------------------------
    readonly property var groups: {
        const g = [], at = {};
        for (const n of notes.list) {
            const k = (n.desktopEntry || n.appName || "?").toLowerCase();
            if (!(k in at)) { at[k] = g.length; g.push({ key: k, items: [] }); }
            g[at[k]].items.push(n);
        }
        return g;
    }
    property var expanded: ({})             // group key -> showing all of it
    property bool showAll: false            // more than the 3 newest groups
    onOpenChanged: if (!open) { expanded = {}; showAll = false; }

    // ---- volume and output -----------------------------------------------------------
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var sinks: Pipewire.nodes.values.filter(n => n.isSink && !n.isStream && n.audio)
    PwObjectTracker { objects: [qs.sink, qs.source].concat(qs.sinks, qs.sources, qs.appStreams) }
    // Apps playing sound, for the Sound page's mixer (each app's own volume)
    // (Quickshell counts a playback stream as a sink: it takes audio, from its app)
    readonly property var appStreams: Pipewire.nodes.values.filter(n => n.isStream && n.isSink && n.audio)
    function appName(n) {
        const p = n.properties || {};
        return p["application.name"] || n.description || n.nickname || n.name || "App";
    }
    readonly property real volume: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false
    function sinkName(n) { return n.description || n.nickname || n.name; }
    // Microphone: the default input, and every input device (a sink's monitor isn't a node)
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var sources: Pipewire.nodes.values.filter(n => !n.isSink && !n.isStream && n.audio)
    readonly property real micLevel: source && source.audio ? source.audio.volume : 0
    readonly property bool micMuted: source && source.audio ? source.audio.muted : false
    readonly property string volumeGlyph: muted || volume === 0 ? "volume-x"
        : volume < 0.34 ? "volume" : volume < 0.67 ? "volume-1" : "volume-2"

    // ---- brightness ------------------------------------------------------------------
    // On the same perceptual curve as the brightness keys and the OSD (brightnessctl -e4:
    // the slider shows cur/max to the 1/4). Hidden on machines with no backlight.
    property real brightness: 0
    property bool hasBacklight: false
    Process {
        id: brightRead
        command: ["brightnessctl", "-c", "backlight", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split(",");
                const cur = parseInt(f[2]), max = parseInt(f[4]);
                qs.hasBacklight = max > 0;
                if (max > 0) qs.brightness = Math.pow(cur / max, 0.25);
            }
        }
    }
    function setBrightness(v) {
        brightness = Math.max(0.05, v);
        Quickshell.execDetached(["brightnessctl", "-c", "backlight", "-e4", "-q", "set", Math.round(brightness * 100) + "%"]);
    }

    // ---- now playing -----------------------------------------------------------------
    readonly property var player: {
        // only players with a track: a browser tab that once played something lingers untitled
        const ps = Mpris.players.values.filter(p => p.trackTitle);
        for (const p of ps) if (p.isPlaying) return p;
        return ps.length ? ps[0] : null;
    }
    Timer {   // MPRIS doesn't stream the position; ask for it while it can move
        running: qs.open && qs.player !== null && qs.player.isPlaying
        interval: 1000; repeat: true
        onTriggered: qs.player.positionChanged()
    }
    // The cover or title: bring the player's window forward (Spotify can't raise itself, so
    // find its window by the app's name, which is its window class)
    function showPlayer() {
        const p = player;
        if (!p) return;
        close();
        if (p.canRaise) p.raise();
        const cls = (p.desktopEntry || p.identity || "").replace(/[^A-Za-z0-9_.-]/g, "");
        if (cls) Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "class:(?i)^' + cls + '$" })']);
    }
    function clock(s) {
        s = Math.max(0, Math.floor(s));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    // ====================================================================================
    component Glyph: Text {
        property string name
        text: qs.glyph(name)
        color: Tide.fg
        font { family: Tide.iconFont; pixelSize: 16 }
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    component Label: Text {
        color: Tide.fg
        font { family: Tide.font; pixelSize: Tide.size }
        elide: Text.ElideRight
    }
    component RoundButton: Rectangle {
        id: rb
        property string icon
        property bool danger: false
        signal clicked()
        activeFocusOnTab: visible
        Keys.onPressed: (ev) => { if (qs.isPress(ev)) { rb.clicked(); ev.accepted = true; } else qs.navKey(rb, ev, false); }
        Rectangle {        // keyboard focus ring
            anchors { fill: parent; margins: -3 }
            radius: (parent && parent.radius !== undefined ? parent.radius : 8) + 3
            color: "transparent"; border { color: Tide.accent; width: 2 }
            visible: !!parent && parent.activeFocus && qs.kbd
        }
        width: 32; height: 32; radius: 16
        color: rbMouse.containsMouse ? (danger ? Qt.rgba(1, 0.48, 0.54, 0.3) : Tide.hilite) : Tide.control
        Glyph { anchors.centerIn: parent; name: rb.icon; font.pixelSize: 15 }
        MouseArea { id: rbMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rb.clicked() }
    }
    component TextButton: Text {
        id: tb
        signal clicked()
        activeFocusOnTab: visible
        Keys.onPressed: (ev) => { if (qs.isPress(ev)) { tb.clicked(); ev.accepted = true; } else qs.navKey(tb, ev, false); }
        Rectangle { anchors { fill: parent; margins: -4 } radius: 6; color: "transparent"
                    border { color: Tide.accent; width: 2 } visible: tb.activeFocus && qs.kbd }
        color: tbMouse.containsMouse ? Tide.fg : Tide.accent
        font { family: Tide.font; pixelSize: Tide.sizeSmall; weight: Font.Medium }
        MouseArea { id: tbMouse; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tb.clicked() }
    }
    // A tile toggles its setting. One with a list (networks, devices, power modes) is split in
    // two, like Windows 11's quick settings: the main segment toggles, and a narrower segment at
    // its right, 2 px apart, opens the list behind its chevron. Each lights on its own hover.
    component Tile: Item {
        id: tile
        property bool on: false
        property string icon
        property string title
        property string sub
        property bool more: false
        signal toggled()
        signal opened()
        readonly property real radius: 14
        readonly property real inner: 5           // the corners where the two segments meet
        function tint(hover) {
            return on ? Qt.rgba(111/255, 211/255, 238/255, hover ? 0.24 : 0.17)
                      : Qt.rgba(200/255, 235/255, 245/255, hover ? 0.13 : 0.08);
        }
        activeFocusOnTab: true
        Keys.onPressed: (ev) => { if (qs.isPress(ev)) { tile.toggled(); ev.accepted = true; } else qs.navKey(tile, ev, false); }
        height: 56
        Rectangle {
            id: main
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: tile.more ? side.left : parent.right
                      rightMargin: tile.more ? 2 : 0 }
            topLeftRadius: tile.radius; bottomLeftRadius: tile.radius
            topRightRadius: tile.more ? tile.inner : tile.radius; bottomRightRadius: tile.more ? tile.inner : tile.radius
            color: tile.tint(mainMouse.containsMouse)
            Behavior on color { ColorAnimation { duration: Tide.fast } }
            Rectangle {        // keyboard focus ring
                anchors { fill: parent; margins: -3 }
                radius: tile.radius + 3
                color: "transparent"; border { color: Tide.accent; width: 2 }
                visible: tile.activeFocus && qs.kbd
            }
            Rectangle {
                id: bubble
                x: 10; anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 34; radius: 17
                color: tile.on ? Tide.accent : Qt.rgba(200/255, 235/255, 245/255, 0.12)
                Behavior on color { ColorAnimation { duration: Tide.fast } }
                Glyph { anchors.centerIn: parent; name: tile.icon; color: tile.on ? Tide.base : Tide.fg }
            }
            Column {
                anchors { left: bubble.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                Label { width: parent.width; text: tile.title; font.weight: Font.DemiBold }
                Label { width: parent.width; text: tile.sub; color: Tide.dim; font.pixelSize: 11 }
            }
            MouseArea { id: mainMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: tile.toggled() }
        }
        Rectangle {     // the list segment, its own keyboard stop: Enter opens the page
            id: side
            visible: tile.more
            activeFocusOnTab: tile.more
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: 34
            topRightRadius: tile.radius; bottomRightRadius: tile.radius
            topLeftRadius: tile.inner; bottomLeftRadius: tile.inner
            color: tile.tint(sideMouse.containsMouse)
            Behavior on color { ColorAnimation { duration: Tide.fast } }
            Keys.onPressed: (ev) => {
                if (qs.isPress(ev)) { qs.opener = side; tile.opened(); qs.opener = side; ev.accepted = true; }
                else qs.navKey(side, ev, false);
            }
            Rectangle {        // keyboard focus ring
                anchors { fill: parent; margins: -3 }
                radius: tile.radius + 3
                color: "transparent"; border { color: Tide.accent; width: 2 }
                visible: side.activeFocus && qs.kbd
            }
            Glyph { anchors.centerIn: parent; name: "chevron-right"; font.pixelSize: 14
                    color: sideMouse.containsMouse ? Tide.fg : Tide.dim }
            MouseArea { id: sideMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: tile.opened() }
        }
    }
    component Slider: Item {
        id: sl
        property real value: 0
        property string icon
        property bool dim: false
        property bool more: false
        signal moved(real v)
        signal iconClicked()
        signal opened()
        activeFocusOnTab: visible
        Keys.onPressed: (ev) => {
            if (ev.key === Qt.Key_Left || ev.key === Qt.Key_Right) {
                qs.kbd = true;
                sl.moved(Math.max(0, Math.min(1, Math.round((sl.value + (ev.key === Qt.Key_Right ? 0.05 : -0.05)) * 20) / 20)));
                ev.accepted = true;
            } else if (qs.isPress(ev)) { sl.iconClicked(); ev.accepted = true; }
            else qs.navKey(sl, ev, true);
        }
        height: 28
        Rectangle {
            id: track
            anchors { left: parent.left; right: pct.left; rightMargin: 8 }
            height: 28; radius: 14
            color: Tide.control
            Rectangle { anchors { fill: parent; margins: -3 } radius: 17; color: "transparent"; z: 2
                        border { color: Tide.accent; width: 2 } visible: sl.activeFocus && qs.kbd }
            Rectangle {
                width: Math.max(28, track.width * Math.min(1, sl.value)); height: 28; radius: 14
                color: sl.dim ? Tide.dim : Qt.rgba(232/255, 246/255, 250/255, 0.92)
            }
            Glyph { x: 6; width: 16; height: 28; name: sl.icon; color: Tide.base; font.pixelSize: 15 }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                property bool dragged: false
                function at(x) { return Math.max(0, Math.min(1, x / track.width)); }
                onPressed: (m) => { dragged = false; if (m.x > 28) sl.moved(at(m.x)); }
                onPositionChanged: (m) => { dragged = true; sl.moved(at(m.x)); }
                onClicked: (m) => { if (!dragged && m.x <= 28) sl.iconClicked(); }
                onWheel: (w) => sl.moved(Math.max(0, Math.min(1, sl.value + (w.angleDelta.y > 0 ? 0.05 : -0.05))))
            }
        }
        Label { id: pct; anchors { right: chev.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                width: 38; horizontalAlignment: Text.AlignRight; text: Math.round(sl.value * 100) + "%"
                color: Tide.dim; font.pixelSize: Tide.sizeSmall; font.features: { "tnum": 1 } }
        Rectangle {     // the list segment, as on a tile: its own keyboard stop, Enter opens the page
            id: chev
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: 30; height: 28; radius: 14     // kept when hidden: the percentages line up
            visible: sl.more
            activeFocusOnTab: sl.more && sl.visible
            color: chevMouse.containsMouse ? Tide.hilite : Tide.control
            Behavior on color { ColorAnimation { duration: Tide.fast } }
            Keys.onPressed: (ev) => {
                if (qs.isPress(ev)) { sl.opened(); qs.opener = chev; ev.accepted = true; }
                else qs.navKey(chev, ev, false);
            }
            Rectangle {        // keyboard focus ring
                anchors { fill: parent; margins: -3 }
                radius: 17
                color: "transparent"; border { color: Tide.accent; width: 2 }
                visible: chev.activeFocus && qs.kbd
            }
            Glyph { anchors.centerIn: parent; name: "chevron-right"; font.pixelSize: 14
                    color: chevMouse.containsMouse ? Tide.fg : Tide.dim }
            MouseArea { id: chevMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: sl.opened() }
        }
    }
    component Row2: Rectangle {     // a row on a list page
        id: r
        property string icon
        property string title
        property string sub
        property bool active: false
        property bool busy: false
        property string trailing: ""        // a glyph on the right (check, lock)
        property bool warn: false           // the sub line is a problem (a failed connection)
        signal clicked()
        activeFocusOnTab: visible
        Keys.onPressed: (ev) => { if (qs.isPress(ev)) { r.clicked(); ev.accepted = true; } else qs.navKey(r, ev, false); }
        Rectangle {        // keyboard focus ring
            anchors { fill: parent; margins: -3 }
            radius: (parent && parent.radius !== undefined ? parent.radius : 8) + 3
            color: "transparent"; border { color: Tide.accent; width: 2 }
            visible: !!parent && parent.activeFocus && qs.kbd
        }
        height: 44; radius: Tide.radiusRow
        color: rMouse.containsMouse ? Tide.hilite : active ? Qt.rgba(111/255, 211/255, 238/255, 0.1) : "transparent"
        Glyph { id: rIcon; x: 10; width: 24; anchors.verticalCenter: parent.verticalCenter; name: r.icon; color: r.active ? Tide.accent : Tide.fg }
        Column {
            anchors { left: rIcon.right; leftMargin: 10; right: rTrail.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            Label { width: parent.width; text: r.title; font.weight: r.active ? Font.DemiBold : Font.Normal }
            Label { width: parent.width; visible: text !== ""; text: r.busy ? "Connecting…" : r.sub; color: r.warn && !r.busy ? Tide.warn : Tide.dim; font.pixelSize: 11 }
        }
        Glyph { id: rTrail; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                width: 20; name: r.trailing || "check"; visible: r.trailing !== ""; color: r.trailing === "check" ? Tide.accent : Tide.faint; font.pixelSize: 14 }
        MouseArea { id: rMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r.clicked() }
    }
    component Switch: Rectangle {
        id: sw
        property bool on
        signal toggled()
        activeFocusOnTab: visible
        Keys.onPressed: (ev) => { if (qs.isPress(ev)) { sw.toggled(); ev.accepted = true; } else qs.navKey(sw, ev, false); }
        Rectangle {        // keyboard focus ring
            anchors { fill: parent; margins: -3 }
            radius: (parent && parent.radius !== undefined ? parent.radius : 8) + 3
            color: "transparent"; border { color: Tide.accent; width: 2 }
            visible: !!parent && parent.activeFocus && qs.kbd
        }
        width: 40; height: 22; radius: 11
        color: on ? Tide.accent : Tide.control
        Behavior on color { ColorAnimation { duration: Tide.fast } }
        Rectangle { width: 16; height: 16; radius: 8; y: 3; x: sw.on ? 21 : 3; color: sw.on ? Tide.base : Tide.fg
                    Behavior on x { NumberAnimation { duration: Tide.fast; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } } }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sw.toggled() }
    }
    component PageHead: Item {
        id: ph
        property string title
        property bool hasSwitch: false
        property bool on: false
        signal toggled()
        width: parent ? parent.width : 0; height: 34
        RoundButton { id: backBtn; anchors.verticalCenter: parent.verticalCenter; icon: "chevron-left"; color: "transparent"; onClicked: qs.back() }
        Label { anchors { left: backBtn.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                text: ph.title; font.pixelSize: Tide.sizeTitle; font.weight: Font.DemiBold }
        Switch { visible: ph.hasSwitch; anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                 on: ph.on; onToggled: ph.toggled() }
    }
    component Divider: Rectangle { width: parent ? parent.width : 0; height: 1; color: Tide.line }

    // ====================================================================================
    PanelWindow {
        id: win
        visible: qs.open || box.opacity > 0
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Normal               // below the bar, which stays clickable
        color: "transparent"
        WlrLayershell.namespace: "tide-quick"
        WlrLayershell.layer: WlrLayer.Overlay           // above fullscreen windows too
        WlrLayershell.keyboardFocus: qs.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        MouseArea { anchors.fill: parent; enabled: qs.open; onClicked: qs.close() }

        Rectangle {
            id: box
            anchors { right: parent.right; rightMargin: 12; top: parent.top }
            anchors.topMargin: qs.open ? qs.gap : qs.gap - 10
            Behavior on anchors.topMargin { NumberAnimation { duration: Tide.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
            opacity: qs.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: qs.open ? Tide.normal : Tide.fast } }
            width: qs.panelWidth
            height: content.height + 28
            Behavior on height { NumberAnimation { duration: Tide.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
            clip: true
            radius: Tide.radiusPanel
            color: Tide.glass
            border.color: Tide.edge
            border.width: 1
            focus: qs.open

            Keys.onEscapePressed: qs.back()
            // Nothing focused yet (just opened): the first arrow or Tab lands on the first tile.
            Keys.onPressed: (ev) => {
                if (!box.activeFocus) return;
                if ([Qt.Key_Tab, Qt.Key_Backtab, Qt.Key_Down, Qt.Key_Up, Qt.Key_Left, Qt.Key_Right].indexOf(ev.key) < 0) return;
                qs.kbd = true;
                const first = qs.page === "main" ? wifiTile : box.nextItemInFocusChain(true);
                if (first) first.forceActiveFocus(Qt.TabFocusReason);
                ev.accepted = true;
            }
            MouseArea { anchors.fill: parent }           // clicks on the panel don't close it

            Item {
                id: content
                x: 14; y: 14
                width: box.width - 28
                height: pages.children[pages.current] ? pages.children[pages.current].height : 0

                Item {
                    id: pages
                    width: parent.width
                    readonly property int current: ["main", "wifi", "bt", "sound", "power", "awake", "dnd", "vpn"].indexOf(qs.page)

                    // ---------------------------------------------------------- main
                    Column {
                        width: parent.width
                        spacing: 12
                        visible: qs.page === "main"

                        Item {     // header
                            width: parent.width; height: 36
                            Glyph { id: batIcon; x: 4; height: 36; name: qs.batteryGlyph; font.pixelSize: 18
                                    color: qs.charging || qs.plugged ? Tide.accent : qs.batteryPct < 10 ? Tide.crit : qs.batteryPct < 25 ? Tide.warn : Tide.fg }
                            Column {
                                anchors { left: batIcon.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                Label { text: Math.round(qs.batteryPct) + "%"; font.weight: Font.DemiBold; font.pixelSize: Tide.sizeTitle }
                                Label { text: qs.batteryNote; color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                            }
                            Row {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 6
                                RoundButton { icon: "lock"; onClicked: { qs.close(); Quickshell.execDetached(["loginctl", "lock-session"]); } }
                                RoundButton { icon: "moon"; onClicked: { qs.close(); Quickshell.execDetached(["systemctl", "suspend"]); } }
                                RoundButton { icon: "power"; danger: true
                                              onClicked: { qs.close(); Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.event("power\ttoggle\tcorner")']); } }
                            }
                        }

                        Grid {     // tiles
                            width: parent.width
                            columns: 2; columnSpacing: 8; rowSpacing: 8
                            readonly property real cell: (width - 8) / 2
                            Tile {
                                id: wifiTile
                                width: parent.cell; icon: Networking.wifiEnabled ? "wifi" : "wifi-off"; title: "Wi-Fi"; more: true
                                on: Networking.wifiEnabled
                                sub: !Networking.wifiEnabled ? "Off" : qs.wifiCurrent ? qs.wifiCurrent.name : "Not connected"
                                onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
                                onOpened: qs.openPage("wifi", qs.opener)
                            }
                            Tile {
                                width: parent.cell; title: "Bluetooth"; more: true
                                on: qs.btOn
                                icon: !qs.btOn ? "bluetooth-off" : qs.btConnected.length ? "bluetooth-connected" : "bluetooth"
                                sub: !qs.adapter ? "Unavailable" : !qs.btOn ? "Off"
                                     : qs.btConnected.length ? qs.btConnected.map(d => d.name).join(", ") : "On"
                                onToggled: if (qs.adapter) qs.adapter.enabled = !qs.adapter.enabled
                                onOpened: qs.openPage("bt", qs.opener)
                            }
                            Tile {
                                width: parent.cell; icon: "coffee"; title: "Stay awake"
                                on: qs.awake; more: true
                                sub: !qs.awake ? "Off" : qs.awakeUntil ? "Until " + qs.timeOf(qs.awakeUntil) : "Won't lock or sleep"
                                onToggled: qs.awake ? qs.stopAwake() : qs.stayAwake(0)
                                onOpened: qs.openPage("awake", qs.opener)
                            }
                            Tile {
                                width: parent.cell; icon: qs.profileNow.glyph; title: "Power mode"; more: true
                                on: qs.profileNow.p !== PowerProfile.Balanced; sub: qs.profileNow.name
                                onToggled: qs.cycleProfile()
                                onOpened: qs.openPage("power", qs.opener)
                            }
                            Tile {
                                width: parent.cell; icon: "send"; title: "Airplane mode"
                                on: qs.airplane; sub: qs.airplane ? "Radios off" : "Off"
                                onToggled: Quickshell.execDetached(["rfkill", qs.airplane ? "unblock" : "block", "all"])
                            }
                            Tile {
                                width: parent.cell; icon: qs.notes.quiet ? "bell-off" : "bell"; title: "Do not disturb"
                                on: qs.notes.quiet; more: true
                                sub: qs.notes.dnd ? (qs.notes.dndUntil ? "Until " + qs.notes.untilText(qs.notes.dndUntil) : "Notifications held")
                                     : qs.notes.autoQuiet ? "On while sharing screen" : "Off"
                                onToggled: qs.notes.toggleQuiet()
                                onOpened: qs.openPage("dnd", qs.opener)
                            }
                            Tile {     // a row of its own unless Tailscale fills the pair
                                width: qs.tsAvailable ? parent.cell : parent.width; icon: "sunset"; title: "Night light"
                                on: qs.nightLight
                                sub: !qs.nightLight ? "Off" : qs.tsAvailable ? "Warmer colors" : "Warmer colors, easier on the eyes at night"
                                onToggled: qs.setNight(!qs.nightLight)
                            }
                            Tile {
                                visible: qs.tsAvailable
                                width: parent.cell; icon: qs.tsUp ? "shield-check" : "shield-off"; title: "Tailscale"
                                on: qs.tsUp; more: true; sub: qs.tsSub()
                                onToggled: qs.setTailscale(!qs.tsUp)
                                onOpened: qs.openPage("vpn", qs.opener)
                            }
                        }

                        Column {   // sliders
                            width: parent.width; spacing: 10
                            Slider {
                                width: parent.width; icon: qs.volumeGlyph; value: qs.volume; dim: qs.muted; more: true
                                onMoved: (v) => { if (qs.sink && qs.sink.audio) { qs.sink.audio.volume = v; if (v > 0) qs.sink.audio.muted = false; } }
                                onIconClicked: if (qs.sink && qs.sink.audio) qs.sink.audio.muted = !qs.sink.audio.muted
                                onOpened: qs.openPage("sound", qs.opener)
                            }
                            Slider {
                                width: parent.width; icon: qs.brightness < 0.6 ? "sun-dim" : "sun"; value: qs.brightness
                                visible: qs.hasBacklight
                                onMoved: (v) => qs.setBrightness(v)
                            }
                        }

                        Divider { visible: qs.player !== null }
                        Column {   // now playing
                            visible: qs.player !== null
                            width: parent.width; spacing: 8
                            Item {
                                width: parent.width; height: 64
                                ClippingRectangle {
                                    id: art
                                    width: 64; height: 64; radius: 12
                                    color: "#0b3446"
                                    Rectangle {
                                        anchors.fill: parent
                                        gradient: Gradient {
                                            GradientStop { position: 0; color: "#0b3446" }
                                            GradientStop { position: 1; color: "#147a95" }
                                        }
                                    }
                                    Glyph { anchors.centerIn: parent; name: "music"; font.pixelSize: 22; color: Tide.soft; visible: cover.status !== Image.Ready }
                                    Image { id: cover; anchors.fill: parent; source: qs.player ? qs.player.trackArtUrl : ""
                                            fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize { width: 128; height: 128 } }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: qs.showPlayer() }
                                }
                                Column {
                                    anchors { left: art.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 1
                                    Label { width: parent.width; text: qs.player ? qs.player.trackTitle : ""
                                            font.weight: Font.DemiBold; font.pixelSize: Tide.sizeTitle
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: qs.showPlayer() } }
                                    Label { width: parent.width; color: Tide.dim; font.pixelSize: Tide.sizeSmall
                                            text: qs.player ? [qs.player.trackArtist, qs.player.identity].filter(x => x).join(" · ") : "" }
                                    Item {
                                        width: parent.width; height: 18
                                        visible: qs.player !== null && qs.player.lengthSupported && qs.player.length > 0
                                        Label { id: posL; anchors.verticalCenter: parent.verticalCenter; color: Tide.faint; font.pixelSize: 10
                                                text: qs.player ? qs.clock(qs.player.position) : "" }
                                        Rectangle {
                                            id: bar
                                            anchors { left: posL.right; leftMargin: 8; right: lenL.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                            height: 4; radius: 2; color: Tide.line
                                            Rectangle { height: 4; radius: 2; color: Tide.fg
                                                        width: qs.player && qs.player.length > 0 ? bar.width * Math.min(1, qs.player.position / qs.player.length) : 0 }
                                            MouseArea { anchors.fill: parent; anchors.margins: -6; enabled: qs.player !== null && qs.player.canSeek
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: (m) => qs.player.position = qs.player.length * Math.max(0, Math.min(1, m.x / bar.width)) }
                                        }
                                        Label { id: lenL; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                                color: Tide.faint; font.pixelSize: 10; text: qs.player ? qs.clock(qs.player.length) : "" }
                                    }
                                }
                            }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 10
                                RoundButton { icon: "skip-back"; color: "transparent"; opacity: qs.player && qs.player.canGoPrevious ? 1 : 0.35
                                              onClicked: if (qs.player && qs.player.canGoPrevious) qs.player.previous() }
                                Rectangle {
                                    id: playPause
                                    activeFocusOnTab: visible
                                    Keys.onPressed: (ev) => { if (qs.isPress(ev)) { if (qs.player) qs.player.togglePlaying(); ev.accepted = true; }
                                                              else qs.navKey(playPause, ev, false); }
                                    Rectangle {        // keyboard focus ring
            anchors { fill: parent; margins: -3 }
            radius: (parent && parent.radius !== undefined ? parent.radius : 8) + 3
            color: "transparent"; border { color: Tide.accent; width: 2 }
            visible: !!parent && parent.activeFocus && qs.kbd
        }
                                    width: 36; height: 36; radius: 18; color: ppMouse.containsMouse ? Tide.accent : Tide.fg
                                    Glyph { anchors.centerIn: parent; name: qs.player && qs.player.isPlaying ? "pause" : "play"; color: Tide.base }
                                    MouseArea { id: ppMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: if (qs.player) qs.player.togglePlaying() }
                                }
                                RoundButton { icon: "skip-forward"; color: "transparent"; opacity: qs.player && qs.player.canGoNext ? 1 : 0.35
                                              onClicked: if (qs.player && qs.player.canGoNext) qs.player.next() }
                            }
                        }

                        Divider {}
                        Item {     // notifications: heading
                            width: parent.width; height: 18
                            Label { x: 4; anchors.verticalCenter: parent.verticalCenter
                                    text: "NOTIFICATIONS"; color: Tide.dim; font.pixelSize: 11; font.weight: Font.DemiBold
                                    font.letterSpacing: 0.6 }
                            TextButton { anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                         visible: qs.notes.list.length > 0; text: "Clear all"; onClicked: qs.notes.clearAll() }
                        }
                        Label { visible: qs.notes.list.length === 0; x: 4; text: qs.notes.quiet ? "No notifications · Do not disturb is on" : "No notifications"
                                color: Tide.faint; font.pixelSize: Tide.sizeSmall }
                        Flickable {     // notifications: the list, scrolling past ~4 cards
                            id: noteFlick
                            visible: qs.notes.list.length > 0
                            width: parent.width
                            height: Math.min(noteList.implicitHeight, 360)
                            contentHeight: noteList.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            WheelScroll { flick: noteFlick }
                            Column {
                                id: noteList
                                width: parent.width
                                spacing: 6
                                Repeater {
                                    model: qs.showAll ? qs.groups : qs.groups.slice(0, 3)
                                    delegate: Column {
                                        id: grp
                                        required property var modelData
                                        readonly property bool open: !!qs.expanded[modelData.key]
                                        width: noteList.width
                                        spacing: 6
                                        Repeater {
                                            model: grp.open ? grp.modelData.items : grp.modelData.items.slice(0, 1)
                                            delegate: NotificationCard {
                                                required property var modelData
                                                required property int index
                                                width: grp.width
                                                n: modelData
                                                store: qs.notes
                                                more: !grp.open && index === 0 ? grp.modelData.items.length - 1 : 0
                                                onMoreClicked: { const e = Object.assign({}, qs.expanded); e[grp.modelData.key] = true; qs.expanded = e; }
                                            }
                                        }
                                        Item {      // an expanded app: fold it back, or clear just its notifications
                                            visible: grp.open
                                            width: parent.width; height: 22
                                            TextButton { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "Show less"
                                                         onClicked: { const e = Object.assign({}, qs.expanded); delete e[grp.modelData.key]; qs.expanded = e; } }
                                            TextButton { anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                                                         text: "Clear " + (grp.modelData.items.length ? qs.notes.appLabel(grp.modelData.items[0]) : "")
                                                         onClicked: { for (const n of grp.modelData.items.slice()) n.dismiss(); } }
                                        }
                                    }
                                }
                            }
                        }
                        TextButton {
                            visible: !qs.showAll && qs.groups.length > 3; x: 4
                            text: "Show " + (qs.groups.length - 3) + " more"
                            onClicked: qs.showAll = true
                        }
                    }

                    // ---------------------------------------------------------- Wi-Fi
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "wifi"
                        PageHead { title: "Wi-Fi"; hasSwitch: true; on: Networking.wifiEnabled
                                   onToggled: Networking.wifiEnabled = !Networking.wifiEnabled }
                        Label { visible: !Networking.wifiEnabled; x: 10; height: 40; verticalAlignment: Text.AlignVCenter
                                text: "Wi-Fi is off."; color: Tide.dim }
                        Label { visible: Networking.wifiEnabled && qs.wifiNetworks.length === 0; x: 10; height: 40
                                verticalAlignment: Text.AlignVCenter; text: "Looking for networks…"; color: Tide.dim }
                        Repeater {
                            model: Networking.wifiEnabled ? qs.wifiNetworks.slice(0, 12) : []
                            delegate: Column {
                                id: net
                                required property var modelData
                                width: parent.width
                                Row2 {
                                    width: parent.width
                                    icon: qs.wifiGlyph(net.modelData.signalStrength)
                                    title: net.modelData.name
                                    active: net.modelData.connected
                                    busy: net.modelData.stateChanging && !net.modelData.connected
                                    readonly property bool failed: qs.wifiFailName === net.modelData.name && !net.modelData.connected
                                    warn: failed
                                    sub: net.modelData.connected ? "Connected · click to disconnect" : failed ? qs.wifiFailText
                                         : net.modelData.known ? "Saved" : qs.secured(net.modelData) ? "" : "Open"
                                    trailing: net.modelData.connected ? "check" : qs.secured(net.modelData) && !net.modelData.known ? "lock" : ""
                                    onClicked: {
                                        const n = net.modelData;
                                        if (n.connected) n.disconnect();
                                        else if (failed && qs.secured(n)) qs.pskFor = qs.pskFor === n.name ? "" : n.name;
                                        else if (n.known || !qs.secured(n)) { qs.wifiFailName = ""; n.connect(); }
                                        else qs.pskFor = qs.pskFor === n.name ? "" : n.name;
                                    }
                                    // A saved network: Forget (NetworkManager drops its profile and password)
                                    TextButton {
                                        anchors { right: parent.right; rightMargin: net.modelData.connected ? 38 : 12; verticalCenter: parent.verticalCenter }
                                        visible: net.modelData.known
                                        text: "Forget"
                                        onClicked: { if (qs.wifiFailName === net.modelData.name) qs.wifiFailName = ""; net.modelData.forget(); }
                                    }
                                }
                                Connections {
                                    target: net.modelData
                                    function onConnectionFailed(reason) { qs.wifiFailed(net.modelData, reason); }
                                    function onConnectedChanged() { if (net.modelData.connected && qs.wifiFailName === net.modelData.name) qs.wifiFailName = ""; }
                                }
                                Rectangle {     // password, for a secured network not saved yet
                                    visible: qs.pskFor === net.modelData.name
                                    width: parent.width - 20; x: 10; height: 34; radius: Tide.radiusControl
                                    color: Tide.control; border.color: psk.activeFocus ? Tide.accentLine : "transparent"
                                    TextInput {
                                        id: psk
                                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                        verticalAlignment: TextInput.AlignVCenter
                                        echoMode: TextInput.Password; color: Tide.fg; selectionColor: Tide.accentLine
                                        font { family: Tide.font; pixelSize: Tide.size }
                                        onVisibleChanged: if (visible) { text = ""; forceActiveFocus(); }
                                        onAccepted: { qs.wifiFailName = ""; net.modelData.connectWithPsk(text); text = ""; qs.pskFor = ""; }
                                        Keys.onEscapePressed: qs.pskFor = ""
                                        Text { visible: !psk.text; anchors.verticalCenter: parent.verticalCenter; text: "Password, then Enter"
                                               color: Tide.faint; font: psk.font }
                                    }
                                }
                            }
                        }
                        Item {     // NetworkManager's own editor: VPNs, static IPs, hidden networks
                            width: parent.width; height: 34
                            TextButton { anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                         text: "Network settings…"
                                         onClicked: { qs.close(); Quickshell.execDetached(["nm-connection-editor"]); } }
                        }
                    }

                    // ---------------------------------------------------------- Bluetooth
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "bt"
                        PageHead { title: "Bluetooth"; hasSwitch: qs.adapter !== null; on: qs.btOn
                                   onToggled: qs.adapter.enabled = !qs.adapter.enabled }
                        Label { visible: !qs.btOn; x: 10; height: 40; verticalAlignment: Text.AlignVCenter
                                text: qs.adapter ? "Bluetooth is off." : "No Bluetooth adapter."; color: Tide.dim }
                        Repeater {
                            model: qs.btOn ? qs.btDevices.slice(0, 12) : []
                            delegate: Row2 {
                                required property var modelData
                                width: parent.width
                                icon: qs.btGlyph(modelData)
                                title: modelData.name || modelData.address
                                active: modelData.connected
                                busy: modelData.state === BluetoothDeviceState.Connecting || modelData.pairing
                                sub: modelData.connected ? "Connected" + (modelData.batteryAvailable ? " · " + Math.round(modelData.battery * 100) + "%" : "")
                                     : modelData.paired ? "Paired" : "Not paired · click to pair"
                                trailing: modelData.connected ? "check" : ""
                                onClicked: qs.btActivate(modelData)
                            }
                        }
                        Label { visible: qs.btOn && qs.adapter && qs.adapter.discovering; x: 10; height: 30; verticalAlignment: Text.AlignVCenter
                                text: "Looking for devices…"; color: Tide.faint; font.pixelSize: Tide.sizeSmall }
                        Divider {}
                        TextButton { x: 10; height: 30; verticalAlignment: Text.AlignVCenter; text: "Bluetooth settings…"
                                     onClicked: { qs.close(); Quickshell.execDetached(["overskride"]); } }
                    }

                    // ---------------------------------------------------------- sound output
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "sound"
                        PageHead { title: "Sound" }
                        Label { x: 10; height: 24; verticalAlignment: Text.AlignVCenter; text: "OUTPUT"; color: Tide.dim
                                font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
                        Repeater {
                            model: qs.sinks
                            delegate: Row2 {
                                required property var modelData
                                width: parent.width
                                icon: (modelData.name || "").includes("bluez") ? "headphones" : "speaker"
                                title: qs.sinkName(modelData)
                                active: qs.sink === modelData
                                trailing: qs.sink === modelData ? "check" : ""
                                onClicked: Pipewire.preferredDefaultAudioSink = modelData
                            }
                        }
                        Divider { visible: qs.appStreams.length > 0 }
                        Label { visible: qs.appStreams.length > 0; x: 10; height: 24; verticalAlignment: Text.AlignVCenter
                                text: "APPS"; color: Tide.dim; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
                        Repeater {       // the mixer: each app's own volume; its icon mutes the app
                            model: qs.appStreams
                            delegate: Column {
                                required property var modelData
                                x: 10; width: parent.width - 20; spacing: 4
                                Label { width: parent.width; text: qs.appName(modelData); elide: Text.ElideRight
                                        color: Tide.soft; font.pixelSize: Tide.sizeSmall }
                                Slider {
                                    width: parent.width
                                    icon: "audio-lines"
                                    value: modelData.audio ? modelData.audio.volume : 0
                                    dim: modelData.audio ? modelData.audio.muted : false
                                    onMoved: (v) => { if (modelData.audio) { modelData.audio.volume = v; if (v > 0) modelData.audio.muted = false; } }
                                    onIconClicked: if (modelData.audio) modelData.audio.muted = !modelData.audio.muted
                                }
                                Item { width: 1; height: 4 }
                            }
                        }
                        Divider { visible: qs.sources.length > 0 }
                        Label { visible: qs.sources.length > 0; x: 10; height: 24; verticalAlignment: Text.AlignVCenter
                                text: "MICROPHONE"; color: Tide.dim; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
                        Slider {     // input level; its icon (or Space) mutes the microphone
                            visible: qs.source !== null
                            x: 10; width: parent.width - 20
                            icon: qs.micMuted ? "mic-off" : "mic"; value: qs.micLevel; dim: qs.micMuted
                            onMoved: (v) => { if (qs.source && qs.source.audio) { qs.source.audio.volume = v; if (v > 0) qs.source.audio.muted = false; } }
                            onIconClicked: if (qs.source && qs.source.audio) qs.source.audio.muted = !qs.source.audio.muted
                        }
                        Item { width: 1; height: 4 }
                        Repeater {
                            model: qs.sources.length > 1 ? qs.sources : []    // a picker only when there's a choice
                            delegate: Row2 {
                                required property var modelData
                                width: parent.width
                                icon: (modelData.name || "").includes("bluez") ? "headphones" : "mic"
                                title: qs.sinkName(modelData)
                                active: qs.source === modelData
                                trailing: qs.source === modelData ? "check" : ""
                                onClicked: Pipewire.preferredDefaultAudioSource = modelData
                            }
                        }
                    }

                    // ---------------------------------------------------------- power mode
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "power"
                        PageHead { title: "Power mode" }
                        Repeater {
                            model: qs.profiles
                            delegate: Row2 {
                                required property var modelData
                                width: parent.width
                                visible: modelData.p !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile
                                icon: modelData.glyph
                                title: modelData.name
                                sub: modelData.p === PowerProfile.PowerSaver ? "Longer battery, slower"
                                   : modelData.p === PowerProfile.Performance ? "Fastest, more fan and heat" : "The usual"
                                active: PowerProfiles.profile === modelData.p
                                trailing: active ? "check" : ""
                                onClicked: PowerProfiles.profile = modelData.p
                            }
                        }
                    }

                    // ---------------------------------------------------------- stay awake
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "awake"
                        PageHead { title: "Stay awake"; hasSwitch: true; on: qs.awake
                                   onToggled: qs.awake ? qs.stopAwake() : qs.stayAwake(0) }
                        Label { x: 10; width: parent.width - 20; height: 32; verticalAlignment: Text.AlignVCenter
                                text: "Keeps the screen from dimming, locking or sleeping."; color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                        Repeater {
                            model: qs.awakeChoices
                            delegate: Row2 {
                                required property int modelData
                                readonly property bool chosen: qs.awake && qs.awakeFor === modelData
                                width: parent.width
                                icon: modelData === 0 ? "coffee" : "timer"
                                title: qs.awakeLabel(modelData)
                                sub: chosen && qs.awakeUntil ? "Until " + qs.timeOf(qs.awakeUntil) : ""
                                active: chosen
                                trailing: chosen ? "check" : ""
                                onClicked: qs.stayAwake(modelData)
                            }
                        }
                    }

                    // ---------------------------------------------------------- Do not disturb
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "dnd"
                        PageHead { title: "Do not disturb"; hasSwitch: true; on: qs.notes.quiet
                                   onToggled: qs.notes.toggleQuiet() }
                        Label { x: 10; width: parent.width - 20; height: 44; verticalAlignment: Text.AlignVCenter; wrapMode: Text.Wrap
                                text: "Notifications wait quietly here. Calls, calendar and alarms still come through."
                                color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                        Repeater {
                            model: [{ m: 0, t: "Until I turn it off" }, { m: 60, t: "For 1 hour" }, { m: 180, t: "For 3 hours" },
                                    { m: -1, t: "Until tomorrow morning" }]
                            delegate: Row2 {
                                required property var modelData
                                readonly property bool chosen: qs.notes.dnd && qs.notes.dndMinutes === modelData.m
                                width: parent.width
                                icon: modelData.m === 0 ? "bell-off" : "timer"
                                title: modelData.t
                                sub: chosen && qs.notes.dndUntil ? "Until " + qs.notes.untilText(qs.notes.dndUntil) : ""
                                active: chosen
                                trailing: chosen ? "check" : ""
                                onClicked: qs.notes.quietFor(modelData.m)
                            }
                        }
                        Divider { visible: qs.notes.mutedApps.length > 0 }   // muted apps
                        Label { visible: qs.notes.mutedApps.length > 0; x: 10; height: 24; verticalAlignment: Text.AlignVCenter
                                text: "MUTED APPS"; color: Tide.dim; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
                        Repeater {       // muted from a notification's bell-off button; click to unmute
                            model: qs.notes.mutedApps
                            delegate: Row2 {
                                required property var modelData
                                width: parent.width
                                icon: "bell-off"
                                title: modelData.label
                                sub: "Notifications go quietly to the list · click to unmute"
                                onClicked: qs.notes.unmuteApp(modelData.key)
                            }
                        }
                    }

                    // ---------------------------------------------------------- Tailscale
                    Column {
                        width: parent.width; spacing: 4
                        visible: qs.page === "vpn"
                        PageHead { title: "Tailscale"; hasSwitch: true; on: qs.tsUp
                                   onToggled: qs.setTailscale(!qs.tsUp) }
                        Label { x: 10; width: parent.width - 20; height: 44; verticalAlignment: Text.AlignVCenter; wrapMode: Text.Wrap
                                text: qs.tsUp ? "Click one of your devices to send it files. Files sent here land in Downloads."
                                      : qs.tsState === "NeedsLogin" ? "Sign in with: tailscale login" : "Off: your other devices can't reach this one."
                                color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                        Repeater {
                            model: qs.tsUp ? qs.tsPeers : []
                            delegate: Row2 {
                                required property var modelData
                                width: parent.width
                                icon: /android|ios/.test(modelData.os) ? "smartphone" : /windows|macos/.test(modelData.os) ? "laptop"
                                      : modelData.os === "linux" ? "monitor" : "server"
                                title: modelData.name
                                sub: qs.seenText(modelData)
                                active: modelData.online
                                trailing: modelData.target && modelData.online ? "file-up" : ""
                                onClicked: if (modelData.target) qs.sendTo(modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
