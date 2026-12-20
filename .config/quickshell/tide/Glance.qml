// Glance: the panel under the bar's clock (Waybar custom/clock, on click).
//   calendar   this month, today in the accent colour; ‹ › change month, the wheel too
//   weather    now, today's high and low, and the next 5 hours, from Open-Meteo (free, no key).
//              The city is set in the panel (geocoded by Open-Meteo) and kept, with °F/°C,
//              in ~/.local/state/tide/weather.json, outside the repo. Click the temperature
//              to switch °F/°C. Refreshed every 15 minutes while the shell runs.
//   rings      battery, CPU, memory and disk (/), read every 2 s while open
//   footer     the date, and how long the machine has been up
// Toggle: Hyprland custom event "glance\ttoggle" (waybar/scripts/glance.sh), or
//         qs -c tide ipc call glance toggle

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Wayland

Scope {
    id: gl

    property bool open: false
    property date today: new Date()
    property int shift: 0                  // months from this one
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + shift, 1)

    function toggle() { if (open) close(); else { today = new Date(); shift = 0; editing = false; readStats(); open = true; } }
    function close() { open = false; editing = false; }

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
        "map-pin": 0xE111, "pencil": 0xE1F9, "search": 0xE151
    })
    function glyph(name) { return String.fromCodePoint(ic[name] || ic["cloud"]); }

    // ---- calendar ----------------------------------------------------------------------
    readonly property var cells: {          // 6 weeks from the Sunday on or before the 1st
        const first = shown, start = new Date(first.getFullYear(), first.getMonth(), 1 - first.getDay());
        const weeks = Math.ceil((first.getDay() + new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()) / 7);
        const out = [];
        for (let i = 0; i < weeks * 7; i++) {
            const d = new Date(start.getFullYear(), start.getMonth(), start.getDate() + i);
            out.push({ day: d.getDate(), inMonth: d.getMonth() === first.getMonth(), weekend: i % 7 === 0 || i % 7 === 6,
                       today: d.toDateString() === today.toDateString() });
        }
        return out;
    }
    Timer {     // roll over at midnight while open
        interval: 60000; running: gl.open; repeat: true
        onTriggered: { const d = new Date(); if (d.toDateString() !== gl.today.toDateString()) gl.today = d; }
    }

    // ---- system ------------------------------------------------------------------------
    readonly property var battery: UPower.displayDevice
    readonly property real batteryPct: {
        const p = battery ? battery.percentage : 0;
        return p <= 1 ? p * 100 : p;
    }
    readonly property bool charging: battery && battery.state === UPowerDeviceState.Charging
    property real cpu: 0
    property real mem: 0
    property real disk: 0
    property real uptime: 0
    property var lastCpu: null

    function readStats() { stat.reload(); meminfo.reload(); up.reload(); df.running = true; }
    Timer { interval: 2000; running: gl.open; repeat: true; onTriggered: gl.readStats() }

    FileView {
        id: stat; path: "/proc/stat"
        onLoaded: {
            const f = text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
            const idle = f[3] + (f[4] || 0), total = f.reduce((a, b) => a + b, 0);
            if (gl.lastCpu && total > gl.lastCpu.total)
                gl.cpu = 100 * (1 - (idle - gl.lastCpu.idle) / (total - gl.lastCpu.total));
            gl.lastCpu = { idle: idle, total: total };
        }
    }
    FileView {
        id: meminfo; path: "/proc/meminfo"
        onLoaded: {
            const m = {};
            for (const l of text().split("\n")) { const p = l.split(/:\s+/); if (p.length > 1) m[p[0]] = parseInt(p[1]); }
            if (m.MemTotal) gl.mem = 100 * (1 - m.MemAvailable / m.MemTotal);
        }
    }
    FileView { id: up; path: "/proc/uptime"; onLoaded: gl.uptime = parseFloat(text()) }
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

    function get(url, done) {
        const x = new XMLHttpRequest();
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (x.status === 200) { try { done(JSON.parse(x.responseText)); return; } catch (e) {} }
            gl.wxError = "Weather unavailable";
        };
        x.open("GET", url);
        x.send();
    }
    function fetchWeather() {
        if (!place) return;
        get("https://api.open-meteo.com/v1/forecast?latitude=" + place.lat + "&longitude=" + place.lon
            + "&current=temperature_2m,weather_code,is_day&hourly=temperature_2m,weather_code,is_day"
            + "&daily=temperature_2m_max,temperature_2m_min&forecast_days=2&timezone=auto&timeformat=unixtime"
            + "&temperature_unit=" + unit, (j) => { gl.wx = j; gl.wxError = ""; gl.fetched = Date.now(); });
    }
    function setCity(name) {
        name = name.trim();
        if (!name) return;
        get("https://geocoding-api.open-meteo.com/v1/search?count=1&language=en&format=json&name=" + encodeURIComponent(name), (j) => {
            const r = j.results && j.results[0];
            if (!r) { gl.wxError = "Couldn't find “" + name + "”"; return; }
            gl.place = { name: r.name, lat: r.latitude, lon: r.longitude };
            gl.editing = false; gl.wxError = "";
            gl.save(); gl.fetchWeather();
        });
    }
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
            const d = new Date(h.time[i] * 1000), hr = d.getHours();
            out.push({ label: (hr % 12 || 12) + (hr < 12 ? " AM" : " PM"), icon: wxIcon(h.weather_code[i], h.is_day[i]),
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
        WlrLayershell.keyboardFocus: gl.open ? (gl.editing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand) : WlrKeyboardFocus.None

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
                                model: ["S", "M", "T", "W", "T", "F", "S"]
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
                                    Label { text: gl.place ? "Change the weather's city" : "Weather"; font.weight: Font.DemiBold }
                                    Label { width: parent.width; wrapMode: Text.Wrap; color: Tide.soft; font.pixelSize: Tide.sizeSmall
                                            text: "Type a city for the forecast. It's looked up with Open-Meteo, a free weather service." }
                                    Rectangle {
                                        width: parent.width; height: 34; radius: Tide.radiusControl
                                        color: Tide.control; border.color: city.activeFocus ? Tide.accentLine : "transparent"
                                        Glyph { id: pin; x: 10; anchors.verticalCenter: parent.verticalCenter; name: "map-pin"; color: Tide.dim; font.pixelSize: 14 }
                                        TextInput {
                                            id: city
                                            anchors { left: pin.right; leftMargin: 8; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                            color: Tide.fg; selectionColor: Tide.accentLine; clip: true
                                            font { family: Tide.font; pixelSize: Tide.size }
                                            onAccepted: gl.setCity(text)
                                            Keys.onEscapePressed: { if (gl.editing) gl.editing = false; else gl.close(); }
                                            Text { visible: !city.text; text: "City, e.g. Lisbon"; color: Tide.faint; font: city.font
                                                   anchors.verticalCenter: parent.verticalCenter }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.IBeamCursor
                                                        onPressed: (m) => { gl.editing = true; city.forceActiveFocus(); m.accepted = false; } }
                                        }
                                    }
                                    Label { visible: gl.wxError !== ""; text: gl.wxError; color: Tide.warn; font.pixelSize: Tide.sizeSmall }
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
                                                        onClicked: { city.text = ""; gl.editing = true; city.forceActiveFocus(); } }
                                        }
                                        Label {
                                            width: parent.width
                                            color: gl.wxError ? Tide.warn : Tide.soft; font.pixelSize: Tide.sizeSmall
                                            text: gl.wxError ? gl.wxError
                                                : gl.wx ? gl.wxText(gl.wx.current.weather_code) + " · H " + Math.round(gl.wx.daily.temperature_2m_max[0])
                                                          + "°  L " + Math.round(gl.wx.daily.temperature_2m_min[0]) + "°"
                                                : "Loading…"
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
                            height: rings.height + 28
                            Row {
                                id: rings
                                y: 14
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: Math.max(0, (parent.width - 28 - 4 * 76) / 3)
                                Ring { value: gl.batteryPct; tint: gl.charging ? Tide.accent : gl.batteryPct < 15 ? Tide.crit : Tide.fg
                                       icon: gl.charging ? "battery-charging" : "battery-medium"; label: "Battery" }
                                Ring { value: gl.cpu; tint: Tide.accent; icon: "cpu"; label: "CPU" }
                                Ring { value: gl.mem; tint: Tide.ok; icon: "memory-stick"; label: "Memory" }
                                Ring { value: gl.disk; tint: Tide.warn; icon: "hard-drive"; label: "Disk" }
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
