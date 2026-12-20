#!/bin/sh
# The clock's click: open or close the glance panel (quickshell/tide/Glance.qml).
exec hyprctl dispatch 'hl.dsp.event("glance\ttoggle")'
