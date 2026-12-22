// Scrolling for Tide's lists: put one inside a Flickable and point it at it.
//   wheel   Hyprland slows touchpad scrolling for every app (input.touchpad.scroll_factor 0.3,
//           hypr/hyprland.lua), which browsers and GTK apps make up for themselves, while Qt's
//           lists move exactly as far as the scroll says. Here a touchpad moves the list 4x as
//           far, and a mouse wheel 120px a notch, as browsers do (a high-resolution wheel sends
//           a fraction of a notch at a time), with no coasting after.
//   bar     a scroll bar at the right edge while the list overflows: thin, wider under the
//           pointer; drag the thumb, or press above or below it to jump there. Keep `gutter`
//           px free at the list's right, so the bar doesn't cover anything you click.
//   drag    off: a Flickable lets you pull the list itself, as on a phone, the opposite way
//           to the bar (pull down, it scrolls up); desktop lists don't.
// The launcher shares this file (quickshell/launcher/Scroller.qml links here).
import QtQuick

Item {
    id: sc
    required property Flickable flick
    property real touchpad: 4
    property real notch: 120
    readonly property real range: Math.max(0, flick.contentHeight - flick.height)
    readonly property bool overflow: range > 1
    readonly property real gutter: overflow ? 12 : 0
    parent: flick                     // over the list, not scrolling with it
    anchors.fill: parent
    z: 10
    function scrollTo(y) { flick.contentY = Math.max(0, Math.min(range, y)); }
    Component.onCompleted: flick.interactive = false

    // A touchpad swipe comes in phases, with the distance in pixels; a mouse wheel has no
    // phase, and its pixel distance (Wayland gives one too) is tiny, so it goes by notches.
    // The direction is always the wheel's (angleDelta: positive is up).
    WheelHandler {
        target: null
        // any device: the default is mice only, and Qt on Wayland didn't count the mouse's wheel
        acceptedDevices: PointerDevice.AllDevices
        onWheel: (e) => {
            const a = e.angleDelta.y, px = e.pixelDelta.y;
            if (a === 0 && px === 0) return;
            const swipe = e.phase !== Qt.NoScrollPhase && px !== 0;
            const dir = a !== 0 ? Math.sign(a) : Math.sign(px);
            sc.scrollTo(sc.flick.contentY - dir * (swipe ? Math.abs(px) * sc.touchpad : Math.abs(a) / 120 * sc.notch));
        }
    }
    MouseArea {
        id: bar
        visible: sc.overflow
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 12                     // the gutter: easy to catch
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        property real grab: 0         // where in the thumb it was pressed
        function follow(y) { sc.scrollTo((y - grab) / Math.max(1, height - thumb.height) * sc.range); }
        onPressed: (m) => {
            grab = m.y >= thumb.y && m.y <= thumb.y + thumb.height ? m.y - thumb.y : thumb.height / 2;
            follow(m.y);
        }
        onPositionChanged: (m) => { if (pressed) follow(m.y); }
        Rectangle {
            id: thumb
            anchors.right: parent.right
            anchors.rightMargin: 1
            width: bar.containsMouse || bar.pressed ? 7 : 4
            radius: width / 2
            height: Math.max(28, bar.height * sc.flick.height / Math.max(1, sc.flick.contentHeight))
            y: (bar.height - height) * sc.flick.contentY / Math.max(1, sc.range)
            color: bar.pressed ? Tide.soft : bar.containsMouse ? Tide.dim : Tide.faint
        }
    }
}
