// Glance: the panel under the bar's clock (Waybar custom/clock, on click).
//   calendar   this month, today in the accent colour; ‹ › change month, the wheel too
//   next up    the next events from your iCal calendars (agenda.py; the calendar links go in
//              ~/.local/share/tide/calendars, outside the repo). Days with events get a dot.
//   weather    now, today's high and low, and the next 5 hours, from Open-Meteo (free, no key).
//              The city is searched for in the panel (Open-Meteo's geocoding, as you type)
//              and kept, with °F/°C,
//              in ~/.local/state/tide/weather.json, outside the repo. Click the temperature
//              to switch °F/°C. Refreshed every 15 minutes while the shell runs.
//   rings      CPU, GPU (amdgpu's gpu_busy_percent), memory and disk (/), and network
//              throughput with the last minute as a sparkline; read every 2 s while open
//   activity   the processes using the most CPU or memory, measured as btop does (procs.py,
//              only while open), highest first, each with its app's icon and name:
//              the last minute as a sparkline, click to switch to the app, Quit on hover
//              (click twice; Shift: force quit). The CPU column is a share of the whole
//              machine, like the CPU ring. "Open btop" for everything.
//   footer     the date, and how long the machine has been up
// Toggle: Hyprland custom event "glance\ttoggle" (waybar/scripts/glance.sh), or
//         qs -c tide ipc call glance toggle

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "png.js" as Png
import Quickshell.Wayland

Scope {
    id: gl

    property bool open: false
    property date today: new Date()
    property int shift: 0                  // months from this one
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + shift, 1)

    // open first: readStats() reads disk and uptime only while open
    function toggle() { if (open) close(); else { today = new Date(); shift = 0; editing = false; open = true; readStats(); readAgenda(); } }
    // The city field takes keyboard focus; give it back when editing ends, so Esc works.
    onEditingChanged: if (!editing && open) box.forceActiveFocus()
    function close() { open = false; editing = false; activity = []; armed = ""; }

    IpcHandler {
        target: "glance"
        function toggle(): void { gl.toggle(); }
        function close(): void { gl.close(); }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "glance" && f[1] === "toggle") gl.toggle();
        }
    }

    readonly property var ic: ({
        "sun": 0xE178, "moon": 0xE11E, "cloud-sun": 0xE216, "cloud-moon": 0xE215, "cloud": 0xE088,
        "cloud-fog": 0xE214, "cloud-drizzle": 0xE08A, "cloud-rain": 0xE08E, "cloud-snow": 0xE090,
        "cloud-lightning": 0xE08C, "cloud-hail": 0xE08B, "snowflake": 0xE165,
        "cpu": 0xE0A9, "memory-stick": 0xE445, "hard-drive": 0xE0ED, "battery-medium": 0xE057,
        "battery-charging": 0xE054, "chevron-left": 0xE06E, "chevron-right": 0xE06F,
        "map-pin": 0xE111, "pencil": 0xE1F9, "search": 0xE151, "loader-circle": 0xE10A,
        "arrow-down": 0xE042, "arrow-up": 0xE04A, "gpu": 0xE66A, "x": 0xE1B2,
        "terminal": 0xE181, "app-window": 0xE426, "cog": 0xE30B
    })
    function glyph(name) { return String.fromCodePoint(ic[name] || ic["cloud"]); }

    // ---- calendar ----------------------------------------------------------------------
    // The week starts on the locale's first day (Sunday in the US, Monday in most of Europe).
    readonly property int weekStart: Qt.locale().firstDayOfWeek % 7     // 0 = Sunday, as getDay()
    readonly property var dayLetters: [0, 1, 2, 3, 4, 5, 6].map(i => Qt.locale().dayName((weekStart + i) % 7, Locale.NarrowFormat))
    readonly property var cells: {          // the weeks from the first week-start on or before the 1st
        const first = shown, lead = (first.getDay() - weekStart + 7) % 7;
        const start = new Date(first.getFullYear(), first.getMonth(), 1 - lead);
        const weeks = Math.ceil((lead + new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()) / 7);
        const out = [];
        for (let i = 0; i < weeks * 7; i++) {
            const d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i);
            out.push({ day: d.getDate(), inMonth: d.getMonth() === first.getMonth(), weekend: d.getDay() === 0 || d.getDay() === 6,
                       today: d.toDateString() === today.toDateString(), busy: !!busyDays[d.toDateString()] });
        }
        return out;
    }

    // ---- next up (agenda.py) -------------------------------------------------------------
    property var agenda: ({ configured: false, events: [], errors: [] })
    readonly property var busyDays: {       // date string -> true, for the calendar's dots
        const out = {};
        for (const e of agenda.events) {
            const d = new Date(e.start), end = new Date(Math.max(e.start, e.end - 1));
            for (let i = 0; i < 40 && d <= end; i++) { out[d.toDateString()] = true; d.setDate(d.getDate() + 1); }
        }
        return out;
    }
    readonly property var nextUp: {
        const now = Date.now();
        return agenda.events.filter(e => e.end > now).slice(0, 3);
    }
    function readAgenda() { if (!agendaRead.running) agendaRead.running = true; }
    Process {
        id: agendaRead
        command: [Quickshell.shellDir + "/agenda.py"]
        stdout: StdioCollector {
            onStreamFinished: { try { gl.agenda = JSON.parse(text); } catch (e) {} }
        }
    }
    Component.onCompleted: readAgenda()
    // "Now", "Today 3:00 PM", "Tomorrow", "Mon 10:00 AM", "Dec 30"
    function whenText(e) {
        const s = new Date(e.start), now = new Date();
        if (e.start <= now.getTime()) return e.allDay ? "Today" : "Now";
        const days = Math.round((new Date(s.getFullYear(), s.getMonth(), s.getDate()) - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 86400000);
        const day = days === 0 ? "Today" : days === 1 ? "Tomorrow"
                  : days < 7 ? Qt.locale().dayName(s.getDay(), Locale.ShortFormat)
                  : Qt.locale().monthName(s.getMonth(), Locale.ShortFormat) + " " + s.getDate();
        return e.allDay ? day : day + " " + Tide.time(s);
    }

    Timer {     // roll over at midnight while open
        interval: 60000; running: gl.open; repeat: true
        onTriggered: { const d = new Date(); if (d.toDateString() !== gl.today.toDateString()) gl.today = d; }
    }

    // ---- system ------------------------------------------------------------------------
    property real cpu: 0
    property real gpu: 0
    property real mem: 0
    property real disk: 0
    property real uptime: 0
    property var lastCpu: null
    property string gpuPath: ""             // /sys/class/drm/cardN/device/gpu_busy_percent
    property real rx: 0                     // bytes per second, all interfaces but lo
    property real tx: 0
    property var lastNet: null
    property var rxHist: []                 // the last 30 samples (a minute)
    property var txHist: []
    property var cpuHist: []                // also the last minute, for the bar's sparklines
    property var memHist: []

    // Sampled all the time (a few small /proc reads every 2 s): the bar's sparklines use
    // them, and the network line has its last minute ready when the panel opens. Disk
    // and uptime only while open.
    function readStats() {
        stat.reload(); meminfo.reload(); netdev.reload();
        if (gpuPath) gpuFile.reload();
        if (open) { up.reload(); df.running = true; }
    }
    Timer { interval: 2000; running: true; repeat: true; onTriggered: gl.readStats() }

    FileView {
        id: stat; path: "/proc/stat"
        onLoaded: {
            const f = text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
            const idle = f[3] + (f[4] || 0), total = f.reduce((a, b) => a + b, 0);
            if (gl.lastCpu && total > gl.lastCpu.total) {
                gl.cpu = 100 * (1 - (idle - gl.lastCpu.idle) / (total - gl.lastCpu.total));
                gl.cpuHist = gl.cpuHist.concat([gl.cpu]).slice(-30);
            }
            gl.lastCpu = { idle: idle, total: total };
        }
    }
    FileView {
        id: meminfo; path: "/proc/meminfo"
        onLoaded: {
            const m = {};
            for (const l of text().split("\n")) { const p = l.split(/:\s+/); if (p.length > 1) m[p[0]] = parseInt(p[1]); }
            if (m.MemTotal) {
                gl.mem = 100 * (1 - m.MemAvailable / m.MemTotal);
                gl.memHist = gl.memHist.concat([gl.mem]).slice(-30);
            }
            gl.drawBar();
        }
    }
    FileView { id: up; path: "/proc/uptime"; onLoaded: gl.uptime = parseFloat(text()) }
    FileView {
        id: netdev; path: "/proc/net/dev"
        onLoaded: {
            let r = 0, t = 0;
            for (const l of text().split("\n").slice(2)) {
                const p = l.trim().split(/[:\s]+/);
                if (p.length < 10 || p[0] === "lo") continue;
                r += Number(p[1]); t += Number(p[9]);
            }
            const now = Date.now();
            if (gl.lastNet && now > gl.lastNet.at) {
                const dt = (now - gl.lastNet.at) / 1000;
                gl.rx = Math.max(0, (r - gl.lastNet.r) / dt);
                gl.tx = Math.max(0, (t - gl.lastNet.t) / dt);
                gl.rxHist = gl.rxHist.concat([gl.rx]).slice(-30);
                gl.txHist = gl.txHist.concat([gl.tx]).slice(-30);
            }
            gl.lastNet = { r: r, t: t, at: now };
        }
    }
    FileView { id: gpuFile; path: gl.gpuPath; printErrors: false; onLoaded: gl.gpu = parseInt(text()) || 0 }
    Process {       // find the GPU's load file once
        running: true
        command: ["sh", "-c", "ls /sys/class/drm/card*/device/gpu_busy_percent 2>/dev/null | head -1"]
        stdout: StdioCollector { onStreamFinished: gl.gpuPath = text.trim() }
    }
    // ---- activity: the processes using the most CPU or memory ---------------------------
    // procs.py runs only while the panel is open and prints the rows every 2 s, like btop.
    property var activity: []
    property int procCount: 0
    property string actSort: "cpu"          // or "mem"
    property string armed: ""               // the process whose Quit was clicked once
    property bool armedForce: false
    readonly property var actRows: {
        // Highest first (btop's "cpu direct"); idle processes by their average since they started.
        const rows = activity.slice();
        return (actSort === "mem" ? rows.sort((a, b) => b.mem - a.mem)
                                  : rows.sort((a, b) => (b.cpu - a.cpu) || (b.avg - a.avg))).slice(0, 6);
    }
    // One scale for every sparkline, so a busy process looks busier than an idle one (1 % at least).
    readonly property real actTop: Math.max(1, ...actRows.map(g => Math.max(...g.hist)))
    // The rows on screen, by key, kept in step with actRows by moves, inserts and removals, so
    // each row slides to its new place and keeps its hover (rebuilt, they'd jump every update).
    ListModel { id: actModel }
    property alias actModel: actModel
    readonly property var actByKey: {
        const m = {};
        for (const g of activity) m[g.key] = g;
        return m;
    }
    readonly property var actBlank: ({ key: "", pid: 0, name: "", app: "", cls: "", addr: "",
                                       cpu: 0, mem: 0, avg: 0, hist: [], quit: false })
    onActRowsChanged: {
        const want = actRows.map(g => g.key);
        for (let i = actModel.count - 1; i >= 0; i--)
            if (!want.includes(actModel.get(i).key)) actModel.remove(i);
        for (let i = 0; i < want.length; i++) {
            let j = i;
            while (j < actModel.count && actModel.get(j).key !== want[i]) j++;
            if (j === actModel.count) actModel.insert(i, { key: want[i] });
            else if (j !== i) actModel.move(j, i, 1);
        }
    }
    Process {
        running: gl.open
        command: ["python3", "-I", Quickshell.shellDir + "/procs.py"]
        stdout: SplitParser {
            onRead: line => {
                try { const d = JSON.parse(line); gl.activity = d.rows; gl.procCount = d.procs; } catch (e) {}
            }
        }
    }
    // White app marks (~/.config/tide/marks), by window class, desktop entry, app or process name.
    readonly property string marksDir: Quickshell.env("HOME") + "/.config/tide/marks"
    property var markIndex: ({})
    Process {
        running: gl.open                    // listed on each open, for marks added since
        command: ["ls", "-1", gl.marksDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const idx = {};
                for (const f of text.split("\n")) {
                    const m = f.match(/^(.+)\.(svg|png)$/);
                    if (m && (!idx[m[1].toLowerCase()] || m[2] === "svg")) idx[m[1].toLowerCase()] = f;
                }
                gl.markIndex = idx;
            }
        }
    }
    function actMark(g, entry) {
        for (const k of [g.cls, entry && entry.id, g.app, g.name]) {
            const f = k && markIndex[k.toLowerCase()];
            if (f) return "file://" + marksDir + "/" + f;
        }
        return "";
    }
    function memText(b) { return b >= 1e9 ? (b / 1e9).toFixed(1) + " GB" : Math.round(b / 1e6) + " MB"; }
    function focusGroup(g) {
        Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' + g.addr + '" })']);
        close();
    }
    // The first click arms Quit, a second within 3 s sends it to that process, as btop's
    // Terminate does: SIGTERM (it closes as if you quit it), or with Shift on either click SIGKILL.
    function quitProc(g, force) {
        if (armed !== g.key) { armed = g.key; armedForce = force; disarm.restart(); return; }
        Quickshell.execDetached(["kill", armedForce || force ? "-KILL" : "-TERM", String(g.pid)]);
        armed = "";
    }
    // The app's name beside the process's, when it says something more ("chrome · Google Chrome").
    function appLabel(g, entry) {
        const app = (entry && entry.name) || g.app, flat = s => s.toLowerCase().replace(/[^a-z0-9]/g, "");
        return app && flat(app) !== flat(g.name) ? app : "";
    }
    Timer { id: disarm; interval: 3000; onTriggered: gl.armed = "" }

    // The bar's load indicator: CPU and memory sparklines beside the clock, each in a faint
    // track (top 100 %, dotted 50 %). Drawn here at 2x into a small PNG (png.js); beside it
    // goes the image's path and a tooltip with the exact numbers, which Waybar's image
    // module (image#load) reads every 2 s. Both live in the runtime dir (tmpfs), so the
    // rewrites cost no disk.
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR")
    FileView { id: barFile; path: gl.runDir + "/tide-load.png"; atomicWrites: true; preload: false; printErrors: false }
    FileView { id: barTip; path: gl.runDir + "/tide-load.txt"; atomicWrites: true; preload: false; printErrors: false }
    property var barTracks: null            // the two tracks, drawn once
    function drawBar() {
        const S = 2, w = 26 * S, gap = 6 * S, H = 16 * S, W = 2 * w + gap;
        if (!barTracks) {
            barTracks = new Uint8Array(W * H * 4);
            paintTrack(barTracks, W, H, 0, w);
            paintTrack(barTracks, W, H, w + gap, w);
        }
        const px = new Uint8Array(barTracks);
        paintSpark(px, W, H, cpuHist, 0, w, cpu > 85 ? Tide.warn : Tide.accent);
        paintSpark(px, W, H, memHist, w + gap, w, mem > 90 ? Tide.warn : Tide.ok);
        barFile.setData(Png.encode(W, H, px));
        barTip.setText(barFile.path + "\nCPU " + Math.round(cpu) + "%  ·  Memory " + Math.round(mem) + "%");
    }
    // Paint colour (r, g, b, alpha 0-1) over the pixel at offset o (straight alpha).
    function over(px, o, r, g, b, a) {
        const da = px[o + 3] / 255, oa = a + da * (1 - a);
        if (oa <= 0) return;
        px[o] = Math.round((r * a + px[o] * da * (1 - a)) / oa);
        px[o + 1] = Math.round((g * a + px[o + 1] * da * (1 - a)) / oa);
        px[o + 2] = Math.round((b * a + px[o + 2] * da * (1 - a)) / oa);
        px[o + 3] = Math.round(oa * 255);
    }
    // A faint rounded box (fill 5 %, edge 10 % of the text colour) with a dotted hairline
    // at half height.
    function paintTrack(px, W, H, x0, w) {
        const fg = Tide.fg, r = Math.round(fg.r * 255), g = Math.round(fg.g * 255), b = Math.round(fg.b * 255);
        const rad = 5, cx0 = x0 + w / 2, cy0 = H / 2, hw = w / 2 - rad, hh = H / 2 - 1 - rad;
        for (let Y = 0; Y < H; Y++) for (let X = x0; X < x0 + w; X++) {
            const qx = Math.abs(X + 0.5 - cx0) - hw, qy = Math.abs(Y + 0.5 - cy0) - hh;
            const sd = Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - rad;
            const edge = 0.10 * Math.min(1, Math.max(0, 1.1 - Math.abs(sd)));
            const fill = 0.05 * Math.min(1, Math.max(0, 0.5 - sd));
            let a = edge + fill * (1 - edge);
            if (Y === H / 2 - 1 && X >= x0 + 5 && X < x0 + w - 5 && (X - x0 - 5) % 5 < 2) a = 0.13 + a * 0.87;
            if (a > 0) { const o = (Y * W + X) * 4; px[o] = r; px[o + 1] = g; px[o + 2] = b; px[o + 3] = Math.round(a * 255); }
        }
    }
    // A line (1.3 px at 1x, round ends) over a fill that fades out downwards, inset 2.5 px
    // (at 1x) inside its track; newest sample at the right, 30 samples across, 0-100 %.
    function paintSpark(px, W, H, v, track, tw, c) {
        if (v.length < 2) return;
        const inset = 5, x0 = track + inset, w = tw - 2 * inset, base = H - inset;
        const half = 1.3, step = w / 29, pts = [];
        for (let i = 0; i < v.length; i++)
            pts.push({ x: x0 + w - (v.length - 1 - i) * step, y: base - (H - 2 * inset) * Math.min(100, Math.max(0, v[i])) / 100 });
        const r = Math.round(c.r * 255), g = Math.round(c.g * 255), b = Math.round(c.b * 255);
        const left = pts[0].x, right = pts[pts.length - 1].x;
        for (let X = Math.max(0, Math.floor(left - 2)); X < Math.min(W, Math.ceil(right + 2)); X++) {
            const cx = X + 0.5;
            let k = 0;                              // the segment under this column
            while (k < pts.length - 2 && pts[k + 1].x < cx) k++;
            const s0 = pts[k], s1 = pts[k + 1];
            const yl = s0.y + (s1.y - s0.y) * Math.min(1, Math.max(0, (cx - s0.x) / (s1.x - s0.x)));
            const j0 = Math.max(0, k - 2), j1 = Math.min(pts.length - 1, k + 3);
            let top = H, bottom = 0;                // rows the nearby segments reach
            for (let j = j0; j <= j1; j++) { top = Math.min(top, pts[j].y); bottom = Math.max(bottom, pts[j].y); }
            for (let Y = Math.max(0, Math.floor(top - 2)); Y < H; Y++) {
                const cy = Y + 0.5;
                let d = 99;                         // distance to the line, nearby segments only
                if (cy < bottom + 2) for (let j = j0; j < j1; j++) {
                    const a = pts[j], e = pts[j + 1], dx = e.x - a.x, dy = e.y - a.y;
                    const t = Math.min(1, Math.max(0, ((cx - a.x) * dx + (cy - a.y) * dy) / (dx * dx + dy * dy)));
                    d = Math.min(d, Math.hypot(cx - a.x - t * dx, cy - a.y - t * dy));
                }
                const line = 0.85 * Math.min(1, Math.max(0, half + 0.5 - d));
                const fill = cx >= left && cx <= right && Y < base ? 0.35 * (1 - cy / H) * Math.min(1, Math.max(0, Y + 1 - yl)) : 0;
                const alpha = line + fill * (1 - line);
                if (alpha <= 0) continue;
                over(px, (Y * W + X) * 4, r, g, b, alpha);
            }
        }
    }
    function rate(b) {
        if (b < 1000) return Math.round(b) + " B/s";
        if (b < 1e6) return Math.round(b / 1e3) + " KB/s";
        if (b < 1e9) return (b / 1e6).toFixed(b < 1e7 ? 1 : 0) + " MB/s";
        return (b / 1e9).toFixed(1) + " GB/s";
    }
    Process {
        id: df
        command: ["df", "--output=pcent", "/"]
        stdout: StdioCollector { onStreamFinished: { const v = parseInt(text.split("\n")[1]); if (!isNaN(v)) gl.disk = v; } }
    }
    function upText() {
        const d = Math.floor(uptime / 86400), h = Math.floor(uptime % 86400 / 3600), m = Math.floor(uptime % 3600 / 60);
        if (d > 0) return "Up " + d + (d === 1 ? " day, " : " days, ") + h + " h";
        if (h > 0) return "Up " + h + " h " + m + " min";
        return "Up " + m + " min";
    }

    // ---- weather (Open-Meteo) ----------------------------------------------------------
    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/tide"
    property var place: null                // { name, lat, lon }
    property string unit: "fahrenheit"      // en_US; click the temperature for celsius
    property var wx: null                   // the last forecast
    property string wxError: ""
    property bool editing: false
    property real fetched: 0

    FileView {
        id: wxState
        path: gl.stateDir + "/weather.json"
        printErrors: false                  // no city set yet
        onLoaded: {
            try {
                const s = JSON.parse(text());
                if (s.unit) gl.unit = s.unit;
                if (s.lat !== undefined) { gl.place = { name: s.name, lat: s.lat, lon: s.lon }; gl.fetchWeather(); }
            } catch (e) {}
        }
    }
    function save() {
        const s = JSON.stringify(Object.assign({ unit: unit }, place || {}));
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$0" && printf "%s\\n" "$1" > "$0/weather.json"', stateDir, s]);
    }
    Timer { interval: 15 * 60000; running: gl.place !== null; repeat: true; onTriggered: gl.fetchWeather() }
    onOpenChanged: if (open && place && Date.now() - fetched > 10 * 60000) fetchWeather()

    function get(url, done, fail) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (x.status === 200) { try { done(JSON.parse(x.responseText)); return; } catch (e) {} }
            fail(x.status);
        };
        x.open("GET", url);
        x.send();
    }
    function fetchWeather() {
        if (!place) return;
        get("https://api.open-meteo.com/v1/forecast?latitude=" + place.lat + "&longitude=" + place.lon
            + "&current=temperature_2m,weather_code,is_day&hourly=temperature_2m,weather_code,is_day"
            + "&daily=temperature_2m_max,temperature_2m_min&forecast_days=2&timezone=auto&timeformat=unixtime"
            + "&temperature_unit=" + unit,
            (j) => { gl.wx = j; gl.wxError = ""; gl.fetched = Date.now(); },
            () => { gl.wxError = "Couldn't reach Open-Meteo"; });
    }

    // City search, as you type: "searching" while a request is out; then results, none, or an error
    property string query: ""
    property bool searching: false
    property var results: []
    property string searchError: ""
    property int picked: 0                  // highlighted result (arrow keys, Enter)
    property int seq: 0                     // drops answers to older queries
    Timer { id: searchDelay; interval: 300; onTriggered: gl.search() }
    function typed(t) {
        query = t.trim(); results = []; searchError = ""; picked = 0;
        searching = query.length >= 2;
        if (searching) searchDelay.restart(); else searchDelay.stop();
    }
    function search() {
        const q = query, n = ++seq;
        get("https://geocoding-api.open-meteo.com/v1/search?count=5&language=en&format=json&name=" + encodeURIComponent(q),
            (j) => { if (n !== gl.seq) return; gl.searching = false; gl.results = j.results || []; },
            () => { if (n !== gl.seq) return; gl.searching = false; gl.searchError = "Couldn't reach Open-Meteo. Check your connection."; });
    }
    function where(r) { return [r.admin1, r.country].filter(x => x && x !== r.name).join(", "); }
    function choose(r) {
        place = { name: r.name, lat: r.latitude, lon: r.longitude };
        wx = null; wxError = ""; editing = false;
        save(); fetchWeather();
    }
    property bool wantFocus: false
    function startEditing() { editing = true; typed(""); wantFocus = true; }
    function toggleUnit() { unit = unit === "fahrenheit" ? "celsius" : "fahrenheit"; save(); fetchWeather(); }

    // WMO weather codes
    function wxIcon(code, day) {
        if (code === 0 || code === 1) return day ? "sun" : "moon";
        if (code === 2) return day ? "cloud-sun" : "cloud-moon";
        if (code === 3) return "cloud";
        if (code === 45 || code === 48) return "cloud-fog";
        if (code >= 51 && code <= 57) return "cloud-drizzle";
        if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return "cloud-rain";
        if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "cloud-snow";
        if (code >= 95) return "cloud-lightning";
        return "cloud";
    }
    function wxText(code) {
        const t = { 0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Cloudy", 45: "Fog", 48: "Fog",
                    51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle", 56: "Freezing drizzle", 57: "Freezing drizzle",
                    61: "Light rain", 63: "Rain", 65: "Heavy rain", 66: "Freezing rain", 67: "Freezing rain",
                    71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains",
                    80: "Showers", 81: "Showers", 82: "Heavy showers", 85: "Snow showers", 86: "Snow showers",
                    95: "Thunderstorm", 96: "Thunderstorm, hail", 99: "Thunderstorm, hail" };
        return t[code] || "";
    }
    readonly property var hours: {
        if (!wx || !wx.hourly) return [];
        const h = wx.hourly, now = Date.now() / 1000, out = [];
        for (let i = 0; i < h.time.length && out.length < 5; i++) {
            if (h.time[i] <= now) continue;
            const d = new Date(h.time[i] * 1000);
            out.push({ label: Tide.hour(d), icon: wxIcon(h.weather_code[i], h.is_day[i]),
                       temp: Math.round(h.temperature_2m[i]) + "°" });
        }
        return out;
    }

    // ---- pieces ------------------------------------------------------------------------
    component Glyph: Text {
        property string name
        text: gl.glyph(name)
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
    component Card: Rectangle {
        radius: 14
        color: Qt.rgba(200/255, 235/255, 245/255, 0.07)
    }
    component Ring: Column {
        id: ring
        property real value
        property color tint
        property string icon
        property string label
        width: 76
        spacing: 6
        Item {
            width: 64; height: 64
            anchors.horizontalCenter: parent.horizontalCenter
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Qt.rgba(232/255, 246/255, 250/255, 0.1); strokeWidth: 5; fillColor: "transparent"
                    PathAngleArc { centerX: 32; centerY: 32; radiusX: 28; radiusY: 28; startAngle: 0; sweepAngle: 360 }
                }
                ShapePath {
                    strokeColor: ring.tint; strokeWidth: 5; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                    PathAngleArc { centerX: 32; centerY: 32; radiusX: 28; radiusY: 28; startAngle: -90
                                   sweepAngle: 360 * Math.max(0.005, Math.min(1, ring.value / 100))
                                   Behavior on sweepAngle { NumberAnimation { duration: Tide.slow; easing.type: Easing.OutCubic } } }
                }
            }
            Column {
                anchors.centerIn: parent
                Glyph { anchors.horizontalCenter: parent.horizontalCenter; name: ring.icon; color: Tide.dim; font.pixelSize: 12 }
                Label { text: Math.round(ring.value) + "%"; font.pixelSize: 12; font.weight: Font.DemiBold
                        font.features: { "tnum": 1 } }
            }
        }
        Label { anchors.horizontalCenter: parent.horizontalCenter; text: ring.label; color: Tide.dim; font.pixelSize: Tide.sizeSmall }
    }
    component NavButton: Rectangle {
        id: nb
        property string icon
        signal clicked()
        width: 26; height: 26; radius: 13
        color: nbMouse.containsMouse ? Tide.hilite : "transparent"
        Glyph { anchors.centerIn: parent; name: nb.icon; color: nbMouse.containsMouse ? Tide.fg : Tide.dim; font.pixelSize: 15 }
        MouseArea { id: nbMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: nb.clicked() }
    }

    // ---- window ------------------------------------------------------------------------
    PanelWindow {
        visible: gl.open || box.opacity > 0
        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Normal               // below the bar, which stays clickable
        color: "transparent"
        WlrLayershell.namespace: "tide-glance"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: gl.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None   // Esc works at once

        MouseArea { anchors.fill: parent; enabled: gl.open; onClicked: gl.close() }

        Rectangle {
            id: box
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: gl.open ? 8 : -2
            Behavior on anchors.topMargin { NumberAnimation { duration: Tide.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Tide.curve } }
            opacity: gl.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: gl.open ? Tide.normal : Tide.fast } }
            width: 640
            height: content.height + 36
            radius: Tide.radiusPanel
            color: Tide.glass
            border.color: Tide.edge
            border.width: 1
            focus: gl.open

            Keys.onEscapePressed: { if (gl.editing) gl.editing = false; else gl.close(); }
            MouseArea { anchors.fill: parent }           // clicks on the panel don't close it

            Column {
                id: content
                x: 18; y: 18
                width: box.width - 36
                spacing: 14

                Row {
                    width: parent.width
                    spacing: 18

                    // ------------------------------------------------------ calendar
                    Column {
                        id: cal
                        width: 268
                        spacing: 4
                        Item {
                            width: parent.width; height: 30
                            Label { x: 4; anchors.verticalCenter: parent.verticalCenter
                                    text: Qt.locale().standaloneMonthName(gl.shown.getMonth()) + " " + gl.shown.getFullYear()
                                    font.pixelSize: 15; font.weight: Font.DemiBold }
                            Label { anchors { right: navRow.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                    visible: gl.shift !== 0; text: "Today"; color: todayMouse.containsMouse ? Tide.fg : Tide.accent
                                    font.pixelSize: Tide.sizeSmall
                                    MouseArea { id: todayMouse; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor; onClicked: gl.shift = 0 } }
                            Row {
                                id: navRow
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                NavButton { icon: "chevron-left"; onClicked: gl.shift-- }
                                NavButton { icon: "chevron-right"; onClicked: gl.shift++ }
                            }
                        }
                        Grid {
                            columns: 7
                            WheelHandler { onWheel: (e) => { gl.shift += e.angleDelta.y > 0 ? -1 : 1; } }
                            Repeater {
                                model: gl.dayLetters
                                delegate: Label { required property string modelData
                                                  width: 268 / 7; height: 22; horizontalAlignment: Text.AlignHCenter
                                                  text: modelData; color: Tide.faint; font.pixelSize: 11; font.weight: Font.DemiBold }
                            }
                            Repeater {
                                model: gl.cells
                                delegate: Item {
                                    required property var modelData
                                    width: 268 / 7; height: 36
                                    Rectangle {
                                        anchors.centerIn: parent; width: 32; height: 32; radius: 16
                                        visible: modelData.today && modelData.inMonth
                                        color: Tide.accent
                                    }
                                    Rectangle {     // a day with events
                                        visible: modelData.busy && modelData.inMonth && !modelData.today
                                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 3 }
                                        width: 4; height: 4; radius: 2
                                        color: Tide.accent
                                    }
                                    Label {
                                        anchors.centerIn: parent
                                        text: modelData.day
                                        font.features: { "tnum": 1 }
                                        font.weight: modelData.today && modelData.inMonth ? Font.Bold : Font.Normal
                                        color: modelData.today && modelData.inMonth ? Tide.base
                                             : !modelData.inMonth ? Tide.faint
                                             : modelData.weekend ? Tide.soft : Tide.fg
                                    }
                                }
                            }
                        }

                        // next up
                        Item { width: 1; height: 6 }
                        Label { x: 4; text: "NEXT UP"; color: Tide.faint; font.pixelSize: 11; font.weight: Font.DemiBold
                                font.letterSpacing: 0.6 }
                        Label {
                            x: 4; width: parent.width - 8
                            visible: gl.nextUp.length === 0
                            wrapMode: Text.Wrap
                            text: !gl.agenda.configured ? "Add an iCal link to ~/.local/share/tide/calendars to see your events here."
                                  : gl.agenda.errors.length ? "Couldn't read a calendar: " + gl.agenda.errors[0]
                                  : "Nothing in the next few weeks"
                            color: Tide.dim; font.pixelSize: Tide.sizeSmall
                        }
                        Repeater {
                            model: gl.nextUp
                            delegate: Row {
                                required property var modelData
                                x: 4; width: cal.width - 8; spacing: 10
                                Rectangle { width: 3; height: evCol.height; radius: 1.5
                                            color: modelData.start <= Date.now() ? Tide.accent : Tide.accentLine }
                                Column {
                                    id: evCol
                                    width: parent.width - 13; spacing: 1
                                    Label { width: parent.width; text: modelData.title; elide: Text.ElideRight
                                            font.pixelSize: Tide.sizeSmall; font.weight: Font.Medium }
                                    Label { width: parent.width; elide: Text.ElideRight; color: Tide.dim; font.pixelSize: 11
                                            text: gl.whenText(modelData) + (modelData.location ? "  ·  " + modelData.location : "") }
                                }
                            }
                        }
                    }

                    // ------------------------------------------------------ weather and rings
                    Column {
                        width: parent.width - cal.width - 18
                        spacing: 12

                        Card {
                            width: parent.width
                            height: wxCol.height + 28
                            Column {
                                id: wxCol
                                x: 14; y: 14
                                width: parent.width - 28
                                spacing: 14

                                // no city yet, or changing it
                                Column {
                                    visible: gl.place === null || gl.editing
                                    width: parent.width
                                    spacing: 8
                                    Item {
                                        width: parent.width; height: 18
                                        Label { text: gl.place ? "Weather location" : "Weather"; font.weight: Font.DemiBold }
                                        Label { anchors.right: parent.right; visible: gl.place !== null; text: "Cancel"
                                                color: cancelMouse.containsMouse ? Tide.fg : Tide.accent; font.pixelSize: Tide.sizeSmall
                                                MouseArea { id: cancelMouse; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor; onClicked: gl.editing = false } }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 34; radius: Tide.radiusControl
                                        color: Tide.control; border.color: city.activeFocus ? Tide.accentLine : "transparent"
                                        Glyph {
                                            id: pin; x: 10; anchors.verticalCenter: parent.verticalCenter
                                            name: gl.searching ? "loader-circle" : "search"; color: Tide.dim; font.pixelSize: 14
                                            RotationAnimation on rotation { running: gl.searching; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
                                            onNameChanged: if (name !== "loader-circle") rotation = 0
                                        }
                                        TextInput {
                                            id: city
                                            anchors { left: pin.right; leftMargin: 8; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                            color: Tide.fg; selectionColor: Tide.accentLine; clip: true
                                            font { family: Tide.font; pixelSize: Tide.size }
                                            onTextEdited: gl.typed(text)
                                            onAccepted: {
                                                if (gl.results.length) gl.choose(gl.results[gl.picked]);
                                                else if (gl.query.length >= 1 && !gl.searching) { gl.searching = true; gl.search(); }
                                            }
                                            Keys.onDownPressed: gl.picked = Math.min(gl.results.length - 1, gl.picked + 1)
                                            Keys.onUpPressed: gl.picked = Math.max(0, gl.picked - 1)
                                            Keys.onEscapePressed: { if (gl.editing) gl.editing = false; else gl.close(); }
                                            Connections {
                                                target: gl
                                                function onWantFocusChanged() { if (gl.wantFocus) { city.text = ""; city.forceActiveFocus(); gl.wantFocus = false; } }
                                            }
                                            Text { visible: !city.text; text: "Search for a city"; color: Tide.faint; font: city.font
                                                   anchors.verticalCenter: parent.verticalCenter }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor
                                                        onPressed: (m) => { gl.editing = true; city.forceActiveFocus(); m.accepted = false; } }
                                        }
                                    }
                                    Label {     // what happened to the search
                                        x: 2; width: parent.width - 4; wrapMode: Text.Wrap
                                        visible: text !== ""
                                        color: gl.searchError ? Tide.warn : Tide.dim; font.pixelSize: Tide.sizeSmall
                                        text: gl.searchError ? gl.searchError
                                            : gl.searching ? "Searching…"
                                            : gl.query.length >= 2 && gl.results.length === 0 ? "No places match “" + gl.query + "”. Try a nearby city."
                                            : gl.query === "" ? "Forecasts come from Open-Meteo, a free weather service."
                                            : gl.query.length < 2 ? "Keep typing…" : ""
                                    }
                                    Column {
                                        visible: gl.results.length > 0
                                        width: parent.width
                                        spacing: 2
                                        Repeater {
                                            model: gl.results
                                            delegate: Rectangle {
                                                required property var modelData
                                                required property int index
                                                width: parent.width; height: 40; radius: Tide.radiusControl
                                                color: index === gl.picked ? Tide.hilite : "transparent"
                                                Glyph { id: rPin; x: 10; anchors.verticalCenter: parent.verticalCenter; name: "map-pin"
                                                        color: index === gl.picked ? Tide.accent : Tide.dim; font.pixelSize: 14 }
                                                Column {
                                                    anchors { left: rPin.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                                    Label { width: parent.width; text: modelData.name; font.weight: Font.Medium }
                                                    Label { width: parent.width; visible: text !== ""; text: gl.where(modelData); color: Tide.dim; font.pixelSize: 11 }
                                                }
                                                MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                            onEntered: gl.picked = index; onClicked: gl.choose(modelData) }
                                            }
                                        }
                                    }
                                }

                                // the forecast
                                Row {
                                    visible: gl.place !== null && !gl.editing
                                    width: parent.width
                                    spacing: 14
                                    Glyph {
                                        width: 48; height: 48
                                        name: gl.wx ? gl.wxIcon(gl.wx.current.weather_code, gl.wx.current.is_day) : "cloud"
                                        color: name === "sun" || name === "cloud-sun" ? Tide.warn : Tide.fg
                                        font.pixelSize: 40
                                    }
                                    Column {
                                        width: parent.width - 62
                                        Item {
                                            width: parent.width; height: 38
                                            Label {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: gl.wx ? Math.round(gl.wx.current.temperature_2m) + "°" : "–"
                                                font.pixelSize: 34; font.weight: Font.Light
                                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: gl.toggleUnit() }
                                            }
                                            Row {
                                                id: placeRow
                                                anchors { right: parent.right; top: parent.top }
                                                spacing: 4
                                                Label { anchors.verticalCenter: parent.verticalCenter; text: gl.place ? gl.place.name : ""
                                                        color: placeMouse.containsMouse ? Tide.fg : Tide.dim; font.pixelSize: 11 }
                                                Glyph { name: "pencil"; color: placeMouse.containsMouse ? Tide.fg : Tide.faint; font.pixelSize: 11 }
                                            }
                                            MouseArea { id: placeMouse; anchors.fill: placeRow; anchors.margins: -4; hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: gl.startEditing() }
                                        }
                                        Label {
                                            width: parent.width
                                            color: gl.wxError ? Tide.warn : Tide.soft; font.pixelSize: Tide.sizeSmall
                                            text: gl.wxError ? gl.wxError
                                                : gl.wx ? gl.wxText(gl.wx.current.weather_code) + " · H " + Math.round(gl.wx.daily.temperature_2m_max[0])
                                                          + "°  L " + Math.round(gl.wx.daily.temperature_2m_min[0]) + "°"
                                                : "Loading the forecast…"
                                        }
                                    }
                                }
                                Row {
                                    visible: gl.place !== null && !gl.editing && gl.hours.length > 0
                                    width: parent.width
                                    Repeater {
                                        model: gl.hours
                                        delegate: Column {
                                            required property var modelData
                                            width: wxCol.width / 5
                                            spacing: 6
                                            Label { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.label; color: Tide.dim; font.pixelSize: 11 }
                                            Glyph { anchors.horizontalCenter: parent.horizontalCenter; name: modelData.icon; font.pixelSize: 16 }
                                            Label { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.temp; font.pixelSize: Tide.sizeSmall }
                                        }
                                    }
                                }
                            }
                        }

                        Card {
                            width: parent.width
                            height: sys.height + 28
                            Column {
                                id: sys
                                x: 14; y: 14
                                width: parent.width - 28
                                spacing: 14
                                Row {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: Math.max(0, (sys.width - 4 * 76) / 3)
                                    Ring { value: gl.cpu; tint: gl.cpu > 85 ? Tide.warn : Tide.accent; icon: "cpu"; label: "CPU" }
                                    Ring { value: gl.gpu; tint: Tide.accent; icon: "gpu"; label: "GPU" }
                                    Ring { value: gl.mem; tint: gl.mem > 90 ? Tide.warn : Tide.ok; icon: "memory-stick"; label: "Memory" }
                                    Ring { value: gl.disk; tint: gl.disk > 90 ? Tide.crit : Tide.warn; icon: "hard-drive"; label: "Disk" }
                                }
                                Rectangle { width: parent.width; height: 1; color: Tide.line }
                                Item {      // network: rates now, and the last minute beside them
                                    width: parent.width; height: 30
                                    Canvas {
                                        anchors { left: netText.right; leftMargin: 14; right: parent.right; top: parent.top; bottom: parent.bottom }
                                        property var data: [gl.rxHist, gl.txHist]
                                        onDataChanged: requestPaint()
                                        onPaint: {
                                            const c = getContext("2d");
                                            c.reset();
                                            const top = Math.max(1, ...gl.rxHist, ...gl.txHist);
                                            const draw = (h, col) => {
                                                if (h.length < 2) return;
                                                c.beginPath();
                                                for (let i = 0; i < h.length; i++) {
                                                    const x = width - (h.length - 1 - i) * (width / 29), y = height - 2 - (height - 4) * h[i] / top;
                                                    if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
                                                }
                                                c.strokeStyle = col; c.lineWidth = 1.5; c.lineJoin = "round"; c.stroke();
                                            };
                                            draw(gl.txHist, Qt.rgba(245/255, 215/255, 122/255, 0.45));
                                            draw(gl.rxHist, Qt.rgba(111/255, 211/255, 238/255, 0.6));
                                        }
                                    }
                                    Row {
                                        id: netText
                                        x: 2; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        Label { anchors.verticalCenter: parent.verticalCenter; text: "Network"; color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                                        Item { width: 4; height: 1 }
                                        Glyph { anchors.verticalCenter: parent.verticalCenter; name: "arrow-down"; color: Tide.accent; font.pixelSize: 12 }
                                        Label { anchors.verticalCenter: parent.verticalCenter; text: gl.rate(gl.rx); font.pixelSize: Tide.sizeSmall; font.features: { "tnum": 1 } }
                                        Item { width: 4; height: 1 }
                                        Glyph { anchors.verticalCenter: parent.verticalCenter; name: "arrow-up"; color: Tide.warn; font.pixelSize: 12 }
                                        Label { anchors.verticalCenter: parent.verticalCenter; text: gl.rate(gl.tx); font.pixelSize: Tide.sizeSmall; font.features: { "tnum": 1 } }
                                    }
                                }
                            }
                        }
                    }
                }

                // ------------------------------------------------------ activity
                Card {
                    width: parent.width
                    height: act.height + 16
                    Column {
                        id: act
                        x: 10; y: 8
                        width: parent.width - 20
                        readonly property int colQuit: 62       // from the right: Quit, memory, CPU, sparkline
                        readonly property int colMem: 72
                        readonly property int colCpu: 56
                        readonly property int colSpark: 84

                        Item {      // header: click CPU or Memory to sort by it
                            width: parent.width; height: 28
                            Label { x: 8; anchors.verticalCenter: parent.verticalCenter; text: "Activity"; color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                            Label {
                                x: parent.width - act.colQuit - act.colMem - act.colCpu - 14 - act.colSpark
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Last minute"; color: Tide.dim; font.pixelSize: Tide.sizeSmall
                            }
                            Repeater {
                                model: [{ k: "cpu", t: "CPU", w: act.colCpu, r: act.colQuit + act.colMem },
                                        { k: "mem", t: "Memory", w: act.colMem, r: act.colQuit }]
                                delegate: Label {
                                    required property var modelData
                                    x: act.width - modelData.r - width
                                    width: modelData.w
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignRight
                                    text: modelData.t + (gl.actSort === modelData.k ? " ↓" : "")
                                    color: gl.actSort === modelData.k ? Tide.fg : (sortMouse.containsMouse ? Tide.soft : Tide.dim)
                                    font.pixelSize: Tide.sizeSmall
                                    MouseArea { id: sortMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: gl.actSort = parent.modelData.k }
                                }
                            }
                        }
                        Rectangle { width: parent.width; height: 1; color: Tide.line }
                        Item { width: 1; height: 4 }
                        Item {      // six rows, the height fixed so the panel doesn't jump
                            width: parent.width; height: 6 * 36
                            Label {
                                visible: gl.activity.length === 0
                                anchors.centerIn: parent
                                text: "Reading processes…"; color: Tide.dim; font.pixelSize: Tide.sizeSmall
                            }
                            ListView {  // rows slide to their new places instead of jumping
                                anchors.fill: parent
                                interactive: false
                                clip: true
                                model: gl.actModel
                                move: Transition { NumberAnimation { property: "y"; duration: 300; easing.type: Easing.OutCubic } }
                                moveDisplaced: Transition { NumberAnimation { property: "y"; duration: 300; easing.type: Easing.OutCubic } }
                                displaced: Transition { NumberAnimation { property: "y"; duration: 300; easing.type: Easing.OutCubic } }
                                add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 250 } }
                                remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 200 } }
                                delegate: Rectangle {
                                    id: ar
                                    required property string key
                                    readonly property var g: gl.actByKey[key] || gl.actBlank
                                    readonly property var entry: g.cls ? DesktopEntries.heuristicLookup(g.cls) : null
                                    readonly property string mark: gl.actMark(g, entry)
                                    readonly property bool hot: arMouse.containsMouse || quitMouse.containsMouse
                                    readonly property bool isArmed: gl.armed === g.key
                                    width: act.width; height: 36
                                    radius: Tide.radiusControl
                                    color: hot && g.addr ? Tide.hilite : hot ? Qt.rgba(200/255, 235/255, 245/255, 0.05) : "transparent"

                                    MouseArea {
                                        id: arMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: ar.g.addr ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: if (ar.g.addr) gl.focusGroup(ar.g)
                                    }
                                    Image {
                                        visible: ar.mark !== ""
                                        x: 8; anchors.verticalCenter: parent.verticalCenter
                                        width: 18; height: 18
                                        sourceSize { width: 54; height: 54 }
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true; mipmap: true
                                        source: ar.mark
                                    }
                                    Glyph {
                                        visible: ar.mark === ""
                                        x: 8; width: 18; anchors.verticalCenter: parent.verticalCenter
                                        name: ar.g.addr ? "app-window" : ["zsh", "bash", "sh", "fish"].includes(ar.g.app) ? "terminal" : "cog"
                                        color: Tide.dim; font.pixelSize: 15
                                    }
                                    Row {
                                        x: 36; anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        readonly property real room: spark.x - 36 - 12
                                        Label {
                                            id: arName
                                            width: Math.min(implicitWidth, parent.room)
                                            text: ar.g.name
                                            font.weight: Font.Medium
                                        }
                                        Label {
                                            id: arApp
                                            readonly property string app: gl.appLabel(ar.g, ar.entry)
                                            visible: app !== "" && parent.room - arName.implicitWidth > 40
                                            width: Math.min(implicitWidth, parent.room - arName.implicitWidth - 6)
                                            elide: Text.ElideRight
                                            text: "· " + app
                                            color: Tide.faint; font.pixelSize: Tide.sizeSmall
                                            anchors.baseline: arName.baseline
                                        }
                                    }
                                    Canvas {    // the last minute, newest on the right
                                        id: spark
                                        x: act.width - act.colQuit - act.colMem - act.colCpu - 14 - width
                                        width: act.colSpark; height: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        property var hist: ar.g.hist
                                        property real peak: gl.actTop
                                        onHistChanged: requestPaint()
                                        onPeakChanged: requestPaint()
                                        onPaint: {
                                            const c = getContext("2d");
                                            c.reset();
                                            if (hist.length < 2) return;
                                            c.beginPath();
                                            for (let i = 0; i < hist.length; i++) {
                                                const x = width - (hist.length - 1 - i) * (width / 29), y = height - 2 - (height - 4) * Math.min(1, hist[i] / peak);
                                                if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
                                            }
                                            c.strokeStyle = Qt.rgba(111/255, 211/255, 238/255, 0.7);
                                            c.lineWidth = 1.5; c.lineJoin = "round"; c.stroke();
                                        }
                                    }
                                    Label {
                                        x: act.width - act.colQuit - act.colMem - width; width: act.colCpu
                                        anchors.verticalCenter: parent.verticalCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: ar.g.cpu.toFixed(1) + "%"
                                        color: gl.actSort === "cpu" ? Tide.fg : Tide.soft
                                        font.pixelSize: Tide.sizeSmall; font.features: { "tnum": 1 }
                                    }
                                    Label {
                                        x: act.width - act.colQuit - width; width: act.colMem
                                        anchors.verticalCenter: parent.verticalCenter
                                        horizontalAlignment: Text.AlignRight
                                        text: gl.memText(ar.g.mem)
                                        color: gl.actSort === "mem" ? Tide.fg : Tide.soft
                                        font.pixelSize: Tide.sizeSmall; font.features: { "tnum": 1 }
                                    }
                                    Rectangle {     // Quit: on hover, for your own processes
                                        visible: ar.g.quit && (ar.hot || ar.isArmed)
                                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                        width: quitText.implicitWidth + 16; height: 22; radius: 6
                                        color: ar.isArmed ? Qt.rgba(245/255, 215/255, 122/255, 0.18)
                                             : quitMouse.containsMouse ? Qt.rgba(200/255, 235/255, 245/255, 0.18) : Tide.control
                                        Label {
                                            id: quitText
                                            anchors.centerIn: parent
                                            text: !ar.isArmed ? "Quit" : gl.armedForce ? "Force quit?" : "Quit?"
                                            color: ar.isArmed ? Tide.warn : Tide.fg
                                            font.pixelSize: 11
                                        }
                                        MouseArea {
                                            id: quitMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: m => gl.quitProc(ar.g, (m.modifiers & Qt.ShiftModifier) !== 0)
                                        }
                                    }
                                }
                            }
                        }
                        Item { width: 1; height: 4 }
                        Rectangle { width: parent.width; height: 1; color: Tide.line }
                        Item {
                            width: parent.width; height: 28
                            Label {
                                x: 8; anchors.verticalCenter: parent.verticalCenter
                                text: gl.procCount ? gl.procCount + " processes" : ""
                                color: Tide.dim; font.pixelSize: Tide.sizeSmall
                            }
                            Label {
                                anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                text: "Open btop"
                                color: btopMouse.containsMouse ? Tide.fg : Tide.accent
                                font.pixelSize: Tide.sizeSmall
                                MouseArea {
                                    id: btopMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { Quickshell.execDetached(["ghostty", "-e", "btop"]); gl.close(); }
                                }
                            }
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Tide.line }
                Item {
                    width: parent.width; height: 16
                    Label { x: 4; text: gl.today.toLocaleDateString(Qt.locale(), "dddd, MMMM d"); color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                    Label { anchors.right: parent.right; anchors.rightMargin: 4; text: gl.upText(); color: Tide.dim; font.pixelSize: Tide.sizeSmall }
                }
            }
        }
    }
}
