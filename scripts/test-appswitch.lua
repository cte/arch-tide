-- Replays app-switcher scenarios against ~/.config/hypr/appswitch.lua with a fake Hyprland:
--   lua ~/arch-tide/scripts/test-appswitch.lua

-- Fake just enough of Hyprland's Lua API to drive appswitch.lua
local wins, active, handlers, timers, held, emitted = {}, nil, {}, {}, false, nil
local function W(addr, class, ws) return { address = addr, class = class, workspace = { id = ws, name = tostring(ws) }, mapped = true, at = { x = 0, y = 0 } } end
local function byAddress(sel) local addr = sel:match("^address:(.+)$"); for _, w in ipairs(wins) do if w.address == addr then return w end end end
local A, B, C = W("a", "google-chrome", 1), W("b", "com.mitchellh.ghostty", 1), W("c", "com.anthropic.Claude", 2)
wins = { A, B, C }
local history = {}            -- Hyprland's focus history (most recent first), like follow_mouse makes it
local function setFocus(w)    -- what Hyprland does on any focus change
    for i, x in ipairs(history) do if x == w then table.remove(history, i) break end end
    table.insert(history, 1, w)
    for i, x in ipairs(history) do x.focus_history_id = i - 1 end
    active = w
    for _, h in ipairs(handlers["window.active"] or {}) do h(w, nil) end
end
hl = {
    get_windows = function() return wins end,
    get_active_window = function() return active end,
    get_active_workspace = function() return active and active.workspace or { id = 1 } end,
    on = function(ev, f) handlers[ev] = handlers[ev] or {}; table.insert(handlers[ev], f) end,
    timer = function(f, o) local t = { f = f, on = false, every = o.timeout, acc = 0 }; function t:set_enabled(v) self.on = v; if v then self.acc = 0 end end; table.insert(timers, t); return t end,
    dispatch = function(d)
        if not d then return end
        if d.focus then setFocus(d.focus)
        elseif d.event then emitted = d.event
        elseif d.close then
            for i, w in ipairs(wins) do if w == d.close then table.remove(wins, i) break end end
        elseif d.move then
            local w = byAddress(d.move.window); local ws = d.move.workspace
            if type(ws) == "string" then w.workspace = { id = -99, name = ws } else w.workspace = { id = ws, name = tostring(ws) } end
        end
    end,
    dsp = { event = function(s) return { event = s } end, focus = function(o) return { focus = o.window } end, submap = function() return {} end,
            window = { close = function(o) return { close = byAddress(o.window) } end, move = function(o) return { move = o } end } },
    is_key_down = function() return held end,
    notification = {},
}
local function advance(ms)
    for _ = 1, ms // 25 do
        for _, t in ipairs(timers) do
            if t.on then t.acc = t.acc + 25; if t.acc >= t.every then t.acc = 0; t.f() end end
        end
    end
end
package.path = os.getenv("HOME") .. "/.config/hypr/?.lua;" .. package.path
local sw = require("appswitch")
local function highlighted()
    local f = {}; for x in (emitted .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = x end
    return f[5 + (tonumber(f[3]) - 1) * 5]
end
local function highlightedWs()  -- class@workspace of the highlighted row
    local f = {}; for x in (emitted .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = x end
    local i = (tonumber(f[3]) - 1) * 5
    return f[5 + i] .. "@" .. f[8 + i]
end
local function rows()            -- how many rows the panel shows
    local n = 0; for _ in emitted:gmatch("\t") do n = n + 1 end
    return (n - 3) // 5
end
local function altTab()        -- tap: press, then release on the next poll
    held = true; sw.start(1); local h = highlighted(); held = false; advance(50); return h
end
local function check(label, got, want) print((got == want and "ok   " or "FAIL ") .. label .. ": highlighted " .. tostring(got) .. (got == want and "" or ", wanted " .. want)) end

setFocus(B); advance(1000)                   -- in the terminal a while
setFocus(A); advance(1000)                   -- then the browser
check("on browser, previous terminal", altTab(), "com.mitchellh.ghostty")
check("now on", active.class, "com.mitchellh.ghostty")
advance(1000)
check("back again", altTab(), "google-chrome")
-- the pointer crosses Claude's window on the way (focus_follows_mouse), then back to the browser
setFocus(C); advance(200); setFocus(A); advance(1000)
check("after the pointer crossed Claude", altTab(), "com.mitchellh.ghostty")
-- stale history: focus lands, but Hyprland's history still says the old app is most recent
advance(1000); history = { A, B, C }; for i, x in ipairs(history) do x.focus_history_id = i - 1 end; active = B
check("history lagging behind focus", altTab(), "google-chrome")
-- nothing focused (empty workspace): go to the last app used
advance(1000); active = nil
check("on an empty workspace", altTab(), "google-chrome")
-- the same app on two workspaces: a row for each, and Alt+Tab goes between them
local D = W("d", "com.mitchellh.ghostty", 3)
table.insert(wins, D)
advance(1000); setFocus(B); advance(1000); setFocus(D); advance(1000)
held = true; sw.start(1); local n = rows(); local h = highlightedWs(); held = false; advance(50)
check("Ghostty on 1 and 3 are two rows", n, 4)
check("on Ghostty (3), previous Ghostty (1)", h, "com.mitchellh.ghostty@1")
advance(1000)
held = true; sw.start(1); h = highlightedWs(); held = false; advance(50)
check("and back to Ghostty (3)", h, "com.mitchellh.ghostty@3")
-- two more Ghosttys on workspace 3: one row each, and Alt+Tab goes between windows
local E, F = W("e", "com.mitchellh.ghostty", 3), W("f", "com.mitchellh.ghostty", 3)
table.insert(wins, E); table.insert(wins, F)
advance(1000); setFocus(E); advance(1000); setFocus(F); advance(1000)
held = true; sw.start(1); n = rows(); h = highlighted(); held = false; advance(50)
check("three Ghosttys on 3 are three rows", n, 6)
check("on one Ghostty, previous is another Ghostty", active.address, "e")
-- Cmd + `: the app's windows in turn (workspace, then position), wrapping round
advance(1000); setFocus(F); advance(1000)
local order = {}
for _ = 1, 4 do sw.cycle(1); order[#order + 1] = active.address end
check("Cmd+` goes round the Ghosttys", table.concat(order, ","), "b,d,e,f")
-- minimize: off to special:minimized, listed last as "–", and a quick tap skips it
setFocus(A); advance(1000); sw.minimize()
check("minimized", A.workspace.name, "special:minimized")
setFocus(C); advance(1000)
check("a quick tap skips the minimized window", altTab(), "com.mitchellh.ghostty")
-- picking it from the switcher brings it back to the current workspace
held = true; sw.start(1); sw.select(rows()); local last = highlightedWs(); held = false; advance(50)
check("minimized row is listed last, as –", last, "google-chrome@–")
check("and picking it brings it here", A.workspace.id, active.workspace.id)
-- Cmd + W in the switcher closes the selected window and keeps the switcher open
advance(1000)
held = true; sw.start(1); local before = rows(); sw.closeSelected(false); local after = rows(); held = false; advance(50)
check("Cmd+W closes one row", before - after, 1)
