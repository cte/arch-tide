// Wheel and touchpad scrolling for Tide's lists, at Tide's own speed: put one inside a
// Flickable and point it at it. Hyprland slows touchpad scrolling for every app
// (input.touchpad.scroll_factor 0.3, hypr/hyprland.lua), which browsers and GTK apps make up
// for themselves, and Qt's lists move exactly as far as the scroll says, so they crawled.
// Here a touchpad moves the list 3x as far, and a mouse wheel 60px a notch (a
// high-resolution wheel sends a fraction of a notch at a time), with no coasting after.
// The launcher shares this file (quickshell/launcher/WheelScroll.qml links here).
import QtQuick

WheelHandler {
    id: ws
    required property Flickable flick
    property real touchpad: 3
    property real notch: 60
    target: null
    onWheel: (e) => {
        const f = ws.flick;
        const dy = e.pixelDelta.y !== 0 ? e.pixelDelta.y * ws.touchpad : e.angleDelta.y / 120 * ws.notch;
        f.contentY = Math.max(0, Math.min(Math.max(0, f.contentHeight - f.height), f.contentY - dy));
    }
}
