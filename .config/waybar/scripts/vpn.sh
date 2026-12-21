#!/usr/bin/env bash
# Tailscale's shield in the bar's app drawer: shown only while Tailscale is connected, with
# who's online in the tooltip. Quick settings signals Waybar (SIGRTMIN+13) when it turns
# Tailscale on or off; otherwise it checks every 30 s.
tailscale status --json 2>/dev/null | python3 -c '
import json, sys
try:
    s = json.load(sys.stdin)
except Exception:
    sys.exit()
if s.get("BackendState") != "Running":
    sys.exit()
peers = list((s.get("Peer") or {}).values())
online = sum(1 for p in peers if p.get("Online"))
tip = "Tailscale: connected\n%d of %d devices online" % (online, len(peers))
exit_node = next((p.get("HostName") for p in peers if p.get("ExitNode")), None)
if exit_node:
    tip += "\nTraffic goes through " + exit_node
tip += "\nClick to open quick settings"
print(json.dumps({"text": "", "class": "on", "tooltip": tip}))
'
