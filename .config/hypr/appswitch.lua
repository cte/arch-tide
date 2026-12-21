-- Mac-style Cmd+Tab app switcher for Hyprland.
--
-- With kb_options = "ctrl:swap_lalt_lctl", the key next to Space (physical Alt,
-- where Cmd sits on a Mac) sends Ctrl, so the switcher lives on CTRL + Tab:
--
--   hold Cmd-key, tap Tab     step through windows, most recently used first
--   ... + Shift+Tab or `      step backwards
--   ... + arrow keys          move the selection
--   ... + Escape              cancel, stay where you were
--   ... + W                   close the selected window (the list updates in place)
--   ... + Q                   close every window of the selected app
--   release the Cmd-key       switch to the selected app
--
-- Outside the switcher:
--   Cmd-key + `  (+ Shift)    the next (previous) window of the app you're in, like macOS
--   Cmd-key + M               minimize: the window goes to special:minimized, listed last in
--                             the switcher (dimmed, as "–"); picking it brings it back here
--
-- A quick Cmd+Tab tap jumps straight back to the previous app.
-- The app icons show in a Quickshell panel (~/.config/quickshell/appswitch).
--
-- Physical Ctrl + Tab now sends Alt + Tab; it is handed to the app as Ctrl + Tab,
-- so browser / terminal tab switching stays where it is on a Mac.

local M = {}

local POLL_MS   = 25    -- how often to check whether the Cmd-key is still held
local MAX_TICKS = 400   -- safety net: give up after ~10 s no matter what

local state = nil       -- { apps, index, ticks, note } while the switcher is open
local timer = nil

-- "com.mitchellh.ghostty" -> "Ghostty", "google-chrome" -> "Google Chrome",
-- "chat.supersonic.app" -> "Supersonic" (generic last parts like "app" are skipped).
-- Only a fallback: the panel prefers the app's own name from its desktop entry.
local GENERIC = { app = true, desktop = true, client = true, bin = true }
local function pretty(class)
    local parts = {}
    for p in class:gmatch("[^%.]+") do parts[#parts + 1] = p end
    local name = parts[#parts] or class
    for i = #parts, 1, -1 do
        if not GENERIC[parts[i]:lower()] then name = parts[i]; break end
    end
    name = name:gsub("[-_]", " ")
    return (name:gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end))
end

-- ---- What "recently used" means -----------------------------------------------------
-- Hyprland's own focus history also counts windows the pointer merely crosses
-- (follow_mouse = 1) and apps that grab focus (focus_on_activate), so it can put an app
-- you never chose ahead of the one you were in. The switcher keeps its own: a window
-- counts as used once it has kept focus for SETTLE_MS, or at once when picked here.
-- Windows not seen since the config loaded fall back to Hyprland's history.
local SETTLE_MS = 600
local SETTLE_TICK = 100
local used = {}         -- window address -> use number (higher = more recent)
local uses = 0
local pending = nil     -- { address, ticks }: the newly focused window, until it settles
local settleTimer = nil

local function touch(address)
    uses = uses + 1
    used[address] = uses
end

local function settleTick()
    local w = hl.get_active_window()
    if not pending or not w or w.address ~= pending.address then
        pending = nil
        if settleTimer then settleTimer:set_enabled(false) end
        return
    end
    pending.ticks = pending.ticks + 1
    if pending.ticks * SETTLE_TICK >= SETTLE_MS then
        touch(pending.address)
        pending = nil
        settleTimer:set_enabled(false)
    end
end

local function focused(w)
    if not w or not w.address then return end
    pending = { address = w.address, ticks = 0 }
    -- Created on first use, not at config load: `Hyprland --verify-config` crashes on hl.timer.
    settleTimer = settleTimer or hl.timer(settleTick, { timeout = SETTLE_TICK, type = "repeat" })
    settleTimer:set_enabled(true)
end

-- One entry per window (three Ghosttys are three rows, told apart by their titles),
-- most recently used first. The window you're on always comes first.
function M.apps()
    local active = hl.get_active_window()
    local wins = {}
    for _, w in ipairs(hl.get_windows({ mapped = true })) do
        -- Pinned windows are on every workspace, so there's nothing to switch to; this also
        -- skips overlays like Wispr Flow's status pill, which can't take focus anyway.
        -- The drop-down terminal (dropdown.lua) has its own key, so it isn't listed either.
        if not w.hidden and not w.pinned and w.class ~= "" and w.class ~= "tide.dropdown" then
            wins[#wins + 1] = w
        end
    end
    local function before(a, b)
        local aa, ba = active and a.address == active.address, active and b.address == active.address
        if aa ~= ba then return aa end
        local au, bu = used[a.address], used[b.address]
        if au and bu then return au > bu end
        if au or bu then return au ~= nil end
        local ah, bh = a.focus_history_id, b.focus_history_id
        ah = (ah == nil or ah < 0) and math.huge or ah
        bh = (bh == nil or bh < 0) and math.huge or bh
        return ah < bh
    end
    table.sort(wins, before)

    local apps = {}
    for _, w in ipairs(wins) do
        apps[#apps + 1] = { name = pretty(w.class), window = w }
    end
    local onApp = active ~= nil and apps[1] ~= nil and apps[1].window.address == active.address
    return apps, onApp
end

-- The panel is drawn by Quickshell (~/.config/quickshell/appswitch/shell.qml). It listens on
-- Hyprland's event socket for "custom>>appswitch\t..." lines sent through hl.dsp.event:
--   appswitch \t show \t <selected index, 1-based> \t <current workspace>
--             \t <class> \t <name> \t <title> \t <workspace> \t <address> \t <class> ...   (apps grouped by workspace;
--             the address lets the panel show a picture of the selected window)
--   appswitch \t hide
-- Set M.notify = true to get the old text pop-up instead (e.g. if Quickshell isn't running).
M.notify = false

local function emit(...)
    hl.dispatch(hl.dsp.event(table.concat({ "appswitch", ... }, "\t")))
end

local function render()
    if M.notify then
        local parts = {}
        for i, app in ipairs(state.apps) do
            parts[#parts + 1] = (i == state.index) and ("[ " .. app.name .. " ]") or app.name
        end
        local text = table.concat(parts, "    ")
        if state.note and state.note:is_alive() then
            state.note:set_text(text)
        else
            state.note = hl.notification.create({ text = text, timeout = 10000 })
        end
        return
    end
    local fields = { "show", tostring(state.index), state.current }
    for _, app in ipairs(state.apps) do
        fields[#fields + 1] = app.window.class
        fields[#fields + 1] = app.name
        fields[#fields + 1] = ((app.window.title or ""):gsub("[\t\r\n]", " "))
        fields[#fields + 1] = app.wslabel
        fields[#fields + 1] = app.window.address or ""
    end
    emit(table.unpack(fields))
end

local function step(by)
    if not state then return end
    local n = #state.apps
    state.index = ((state.index - 1 + by) % n) + 1
    render()
end

local function close()
    if timer then timer:set_enabled(false) end
    if state and state.note and state.note:is_alive() then state.note:dismiss() end
    if state and not M.notify then emit("hide") end
    state = nil
    hl.dispatch(hl.dsp.submap("reset"))
end

local MINIMIZED = "special:minimized"
local function isMinimized(w) return w.workspace ~= nil and w.workspace.name == MINIMIZED end

local function commit()
    local app = state and state.apps[state.index]
    close()
    if app then
        touch(app.window.address)              -- chosen on purpose: used, no waiting
        pending = nil
        if isMinimized(app.window) then        -- bring a minimized window back to this workspace
            local aws = hl.get_active_workspace()
            if aws and aws.id then
                pcall(function() hl.dispatch(hl.dsp.window.move({ workspace = aws.id, window = "address:" .. app.window.address })) end)
            end
        end
        pcall(function() hl.dispatch(hl.dsp.focus({ window = app.window })) end)
    end
end

-- Cmd + W / Cmd + Q in the switcher: close the selected window, or all of its app's, and
-- take them out of the list without closing the switcher.
local function closeSelected(wholeApp)
    if not state then return end
    local sel = state.apps[state.index]
    if not sel then return end
    local keep = {}
    for i, app in ipairs(state.apps) do
        local hit = app == sel or (wholeApp and app.window.class == sel.window.class)
        if hit then
            pcall(function() hl.dispatch(hl.dsp.window.close({ window = "address:" .. app.window.address })) end)
        else
            keep[#keep + 1] = app
        end
        if hit and i < state.index then state.index = state.index - 1 end
    end
    state.apps = keep
    if #keep == 0 then return close() end
    state.index = math.min(state.index, #keep)
    render()
end

-- Cmd + `: the app's windows in a steady order (workspace, then position), so repeated
-- presses go round all of them; minimized ones and other apps are skipped.
function M.cycle(by)
    local a = hl.get_active_window()
    if not a or a.class == "" then return end
    local same = {}
    for _, w in ipairs(hl.get_windows({ mapped = true })) do
        if w.class == a.class and not w.hidden and not w.pinned and w.workspace and w.workspace.id > 0 then
            same[#same + 1] = w
        end
    end
    if #same < 2 then return end
    table.sort(same, function(x, y)
        if x.workspace.id ~= y.workspace.id then return x.workspace.id < y.workspace.id end
        if x.at.y ~= y.at.y then return x.at.y < y.at.y end
        if x.at.x ~= y.at.x then return x.at.x < y.at.x end
        return x.address < y.address
    end)
    local i = 1
    for k, w in ipairs(same) do if w.address == a.address then i = k end end
    local target = same[((i - 1 + by) % #same) + 1]
    touch(target.address)
    hl.dispatch(hl.dsp.focus({ window = target }))
end

function M.minimize()
    local a = hl.get_active_window()
    if not a or a.class == "" or isMinimized(a) then return end
    hl.dispatch(hl.dsp.window.move({ workspace = MINIMIZED, follow = false, window = "address:" .. a.address }))
end

-- Mouse, from the Quickshell panel (rows are 1-based): hovering a row selects it,
-- clicking switches to it. Ignored once the switcher has closed.
function M.select(i)
    if state and state.apps[i] and state.index ~= i then state.index = i; render() end
end

function M.pick(i)
    if state and state.apps[i] then state.index = i; commit() end
end

-- True while the Cmd-position key is down. Checking both names covers either
-- way Hyprland resolves them around the Ctrl/Alt swap.
function M.held()
    return hl.is_key_down("Control_L") or hl.is_key_down("Alt_L") or hl.is_key_down("Control_R")
end

local function tick()
    if not state then return end
    state.ticks = state.ticks + 1
    if not M.held() or state.ticks > MAX_TICKS then commit() end
end

-- Workspace sort key and label: regular workspaces by number, special ones last as "·".
local function wsinfo(win)
    local ws = win.workspace
    local id = ws and ws.id or 0
    if ws and ws.name == "special:minimized" then return 999, "–" end   -- after the workspaces
    if id < 0 then return 1000 - id, "·" end
    return id, tostring(id)
end

function M.start(by)
    if state then return step(by) end
    local mru, onApp = M.apps()                 -- the app you're on, then most recently used
    if #mru < (onApp and 2 or 1) then return end

    -- The panel lists apps grouped by workspace (most recent first within one) ...
    local apps = {}
    for i, app in ipairs(mru) do
        app.rank = i
        app.wskey, app.wslabel = wsinfo(app.window)
        apps[i] = app
    end
    table.sort(apps, function(a, b)
        if a.wskey ~= b.wskey then return a.wskey < b.wskey end
        return a.rank < b.rank
    end)
    -- ... but the first press still lands on the app you used before this one
    -- (Shift: the least recent), so a quick Cmd+Tab jumps straight back. With no app
    -- focused (an empty workspace, the drop-down terminal) it lands on the last one used.
    local live = {}                             -- a quick tap never restores a minimized window
    for _, app in ipairs(mru) do if not isMinimized(app.window) then live[#live + 1] = app end end
    if #live == 0 then live = mru end
    local target = (by >= 0) and (onApp and live[2] or live[1]) or live[#live]
    target = target or mru[#mru]
    local index = 1
    for i, app in ipairs(apps) do if app == target then index = i end end
    local current = ""                          -- the workspace you're on, for the panel
    local aws = hl.get_active_workspace()
    if aws and aws.id then current = aws.id < 0 and "·" or tostring(aws.id) end

    state = { apps = apps, index = index, ticks = 0, current = current }
    -- Created on first use, not at config load: `Hyprland --verify-config` crashes on hl.timer.
    timer = timer or hl.timer(tick, { timeout = POLL_MS, type = "repeat" })
    timer:set_enabled(true)          -- the timer always ends the switcher, so start it first
    hl.dispatch(hl.dsp.submap("appswitch"))
    render()
end

function M.setup()
    -- dont_inhibit throughout: the switcher works even while an app captures shortcuts
    -- (Moonlight showing another machine), so you can always switch away from it.
    hl.bind("CTRL + Tab",         function() M.start(1) end,  { desc = "App switcher: next app", dont_inhibit = true })
    hl.bind("CTRL + SHIFT + Tab", function() M.start(-1) end, { desc = "App switcher: previous app", dont_inhibit = true })

    -- Blur behind the Quickshell panel (its layer namespace is "appswitch").
    hl.layer_rule({
        name         = "appswitch-blur",
        match        = { namespace = "^appswitch$" },
        blur         = true,
        ignore_alpha = 0.05,
    })

    hl.define_submap("appswitch", function()
        hl.bind("CTRL + W",           function() closeSelected(false) end, { dont_inhibit = true })
        hl.bind("CTRL + Q",           function() closeSelected(true) end,  { dont_inhibit = true })
        hl.bind("CTRL + Tab",         function() step(1) end,  { repeating = true, dont_inhibit = true })
        hl.bind("CTRL + SHIFT + Tab", function() step(-1) end, { repeating = true, dont_inhibit = true })
        hl.bind("CTRL + grave",       function() step(-1) end, { repeating = true, dont_inhibit = true })

        -- Arrow keys move the selection, with or without the Cmd-key still held.
        for _, mods in ipairs({ "CTRL + ", "" }) do
            hl.bind(mods .. "left",   function() step(-1) end, { repeating = true, dont_inhibit = true })
            hl.bind(mods .. "right",  function() step(1) end,  { repeating = true, dont_inhibit = true })
            hl.bind(mods .. "up",     function() step(-1) end, { repeating = true, dont_inhibit = true })
            hl.bind(mods .. "down",   function() step(1) end,  { repeating = true, dont_inhibit = true })
            hl.bind(mods .. "Return", commit, { dont_inhibit = true })
        end


        hl.bind("CTRL + Escape",      close, { dont_inhibit = true })
        hl.bind("Escape",             close, { dont_inhibit = true })
    end)

    hl.bind("CTRL + grave",         function() M.cycle(1) end,  { desc = "Next window of this app" })
    hl.bind("CTRL + SHIFT + grave", function() M.cycle(-1) end, { desc = "Previous window of this app" })
    hl.bind("CTRL + M",             M.minimize,                 { desc = "Minimize" })

    -- Physical Ctrl + Tab arrives as Alt + Tab after the swap: pass it on as Ctrl + Tab.
    hl.bind("ALT + Tab",         hl.dsp.send_shortcut({ mods = "CTRL",       key = "Tab" }))
    hl.bind("ALT + SHIFT + Tab", hl.dsp.send_shortcut({ mods = "CTRL SHIFT", key = "Tab" }))
end

-- Track focus for the switcher's own "recently used" order (see above).
hl.on("window.active", function(w) if not state then focused(w) end end)

M.cancel = close   -- for testing from `hyprctl repl`
M.closeSelected = closeSelected

return M
