#!/bin/sh
# Open or close a page of the glance panel (quickshell/tide/Glance.qml):
#   glance.sh          the calendar (the clock's click)
#   glance.sh system   the system rings and processes (the graphs' click)
#   glance.sh meeting  the calendar, from the next meeting (the bar lights the meeting, not the clock)
exec hyprctl dispatch "hl.dsp.event(\"glance\\t${1:-toggle}\")"
