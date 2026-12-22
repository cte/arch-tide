#!/bin/sh
# Open or close a page of the glance panel (quickshell/tide/Glance.qml):
#   glance.sh          the calendar (the clock's click)
#   glance.sh system   the system rings and processes (the graphs' click)
#   glance.sh meeting  the agenda: today's events, with Join (the next meeting's click)
#   glance.sh music    what's playing, with its controls (the music icon's click)
exec hyprctl dispatch "hl.dsp.event(\"glance\\t${1:-toggle}\")"
