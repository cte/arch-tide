// Low-battery warnings, like macOS's and Windows' banners: one notification on battery at
// 20 %, then critical ones (they stay until dismissed, and show through Do Not Disturb) at
// 10 % and 5 %. Each replaces the last (same synchronous tag), and plugging in clears it.
// At 2 % UPower shuts the laptop down cleanly (CriticalPowerAction in /etc/UPower/UPower.conf
// is HybridSleep, which falls back to PowerOff here because there's no swap to hibernate to).

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

Scope {
    id: watch

    readonly property var levels: [20, 10, 5]
    readonly property var battery: UPower.displayDevice
    readonly property real pct: {
        const p = battery ? battery.percentage : 100;
        return p <= 1 ? p * 100 : p;
    }
    readonly property bool draining: !!battery && battery.isLaptopBattery
                                     && battery.state === UPowerDeviceState.Discharging
    property int warnedAt: 101          // the lowest level already warned about on this discharge
    property string shownId: ""         // the notification on screen, to close when plugged in

    readonly property string icon: Qt.resolvedUrl("icons/battery-low.png").toString().replace(/^file:\/\//, "")

    function duration(s) {
        const m = Math.round(s / 60);
        if (m < 60) return m + " min";
        return Math.floor(m / 60) + " h " + (m % 60) + " min";
    }

    function check() {
        if (!draining) {
            warnedAt = 101;
            if (shownId) {
                Quickshell.execDetached(["gdbus", "call", "--session", "--dest", "org.freedesktop.Notifications",
                    "--object-path", "/org/freedesktop/Notifications",
                    "--method", "org.freedesktop.Notifications.CloseNotification", shownId]);
                shownId = "";
            }
            return;
        }
        // The lowest level we're at or under, so starting Tide at 8 % warns once, about 10 %.
        const hit = levels.filter(l => pct <= l);
        if (!hit.length) return;
        const level = Math.min.apply(null, hit);
        if (level >= warnedAt) return;
        warnedAt = level;

        const left = battery.timeToEmpty > 0 ? " (about " + duration(battery.timeToEmpty) + ")" : "";
        const body = level >= 20 ? Math.round(pct) + " % left" + left + ". Plug in soon."
                   : level >= 10 ? Math.round(pct) + " % left" + left + ". Plug in now."
                   : Math.round(pct) + " % left. The laptop shuts down at 2 % unless it's plugged in.";
        send.command = ["notify-send", "-p", "-a", "Battery", "-i", icon,
                        "-u", level >= 20 ? "normal" : "critical",
                        "-h", "string:x-canonical-private-synchronous:battery",
                        level >= 20 ? "Battery low" : "Battery very low", body];
        send.running = true;
    }

    Process {
        id: send
        stdout: StdioCollector { onStreamFinished: watch.shownId = text.trim() }
    }

    onDrainingChanged: check()
    onPctChanged: check()
    Component.onCompleted: check()
}
