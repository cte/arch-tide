-- Wispr Flow: starts it at login. Added by its installer, removed by its --uninstall.
hl.on("hyprland.start", function() hl.exec_cmd("\"/home/cte/.config/wispr-flow/hyprland-autostart\"") end)

-- Tide design tokens (colours, rounding, motion), shared with the bar, panels and lock screen.
-- Edit ~/.config/tide/tide.toml and run ~/.config/tide/apply.py --reload; never edit gen/ by hand.
local tide = dofile(os.getenv("HOME") .. "/.config/tide/gen/tide.lua")

-- Per-machine additions: hosts/<hostname>.lua, if there is one (see hosts/vega.lua).
-- It returns a table: hypridle (command to run instead of plain hypridle) and setup().
local host = {}
do
    local f = io.open("/etc/hostname")
    local name = f and f:read("l") or ""
    if f then f:close() end
    local chunk = loadfile(os.getenv("HOME") .. "/.config/hypr/hosts/" .. name .. ".lua")
    if chunk then host = chunk() or {} end
end

-- Tide's Hyprland config (Lua). Look comes from tide/gen/tide.lua (tide.toml), the app
-- switcher and drop-down terminal from appswitch.lua and dropdown.lua, and one machine's
-- own additions from hosts/<hostname>.lua. Options: https://wiki.hypr.land/configuring/


------------------
---- MONITORS ----
------------------

-- See https://wiki.hypr.land/configuring/core/monitors/
-- Laptop panel: native 2880x1920 @ 120Hz, 2x scale
local laptop = {
    output   = "eDP-1",
    mode     = "2880x1920@120",
    position = "0x0",
    scale    = 2,
    bitdepth = 10,   -- panel is native 10-bit: smooth faint gradients (shadows, blur) without banding
}
hl.monitor(laptop)

-- The lid, with another screen plugged in: closing it turns the laptop panel off, so windows
-- and the bar move to the other screen (logind doesn't suspend while docked); opening it turns
-- the panel back on. With no other screen, logind suspends as usual.
hl.bind("switch:on:Lid Switch", function()
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= laptop.output then
            hl.monitor({ output = laptop.output, disabled = true })
            return
        end
    end
end, { locked = true })
hl.bind("switch:off:Lid Switch", function() hl.monitor(laptop) end, { locked = true })

-- Anything else plugged in: sensible defaults, placed to the right
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})


---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
local terminal    = "ghostty"
local fileManager = "ghostty --title=Yazi -e yazi"  -- terminal file manager (Thunar removed)
-- App menu: Quickshell command palette (~/.config/quickshell/launcher). Super+Space sends it a
-- custom event (instant, no process start). Its app list follows ~/.config/quickshell/launcher/allowlist.
local menu        = hl.dsp.event("launcher\ttoggle")


-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/configuring/core/autostart/

-- Autostart necessary processes (like notifications daemons, status bars, etc.)
-- Or execute your favorite apps at launch like this:
--
hl.on("hyprland.start", function ()
    hl.exec_cmd("waybar")
    hl.exec_cmd("awww-daemon")              -- draws the wallpaper (with transitions)
    hl.exec_cmd("waypaper-daemon start")    -- Waypaper Engine: restores wallpaper, runs playlists
    hl.exec_cmd(host.hypridle or "hypridle")
    -- Night light (quick settings tile): warm from the start if it was left on
    hl.exec_cmd("hyprsunset $([ -e ~/.local/state/tide/nightlight ] && echo -t 4000 || echo -i)")
    hl.exec_cmd("~/.config/hypr/scripts/taildrop.py receive")   -- files from your other Tailscale devices land in Downloads
    hl.exec_cmd("systemctl --user start hyprpolkitagent")  -- password prompts for apps that need admin rights
    hl.exec_cmd("nm-applet --indicator")
    hl.exec_cmd("qs -c appswitch")          -- app switcher panel (~/.config/quickshell/appswitch)
    hl.exec_cmd("qs -c launcher")           -- app menu / command palette (~/.config/quickshell/launcher)
    -- quick settings, glance, notifications, OSD, power menu (~/.config/quickshell/tide);
    -- started again if it stops on its own (journalctl -t qs-keep says how it ended)
    hl.exec_cmd("~/.config/hypr/scripts/qs-keep.sh tide")
    hl.exec_cmd("qs -c overview")           -- Mission Control (~/.config/quickshell/overview)
    -- Clipboard history for the palette (Super+Shift+V). cliphist skips what password
    -- managers mark as sensitive.
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
end)


-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/configuring/core/environment-variables/

-- Cursor from Tide's tokens (Phinger has no hyprcursor build, so Hyprland uses the XCursor files)
hl.env("XCURSOR_THEME", tide.cursor_theme)
hl.env("XCURSOR_SIZE", tostring(tide.cursor_size))
hl.env("HYPRCURSOR_THEME", tide.cursor_theme)
hl.env("HYPRCURSOR_SIZE", tostring(tide.cursor_size))


-----------------------
----- PERMISSIONS -----
-----------------------

-- See https://wiki.hypr.land/configuring/core/advanced-configuration/permissions/
-- Please note permission changes here require a Hyprland restart and are not applied on-the-fly
-- for security reasons

-- hl.config({
--   ecosystem = {
--     enforce_permissions = true,
--   },
-- })

-- hl.permission("/usr/(bin|local/bin)/grim", "screencopy", "allow")
-- hl.permission("/usr/(lib|libexec|lib64)/xdg-desktop-portal-hyprland", "screencopy", "allow")
-- hl.permission("/usr/(bin|local/bin)/hyprpm", "plugin", "allow")


-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Refer to https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        -- Tide theme: thin teal hairlines, tight gaps
        gaps_in  = 5,
        gaps_out = 12,

        border_size = 1,

        col = {
            active_border   = tide.active_border,
            inactive_border = tide.inactive_border,
        },

        -- Resize by dragging a window's edge (or the gap beside it), as on macOS.
        -- The border is only 1px, so the grab area reaches 15px out into the gaps.
        resize_on_border        = true,
        extend_border_grab_area = 15,

        -- Please see https://wiki.hypr.land/configuring/extra/tearing/ before you turn this on
        allow_tearing = false,

        layout = "dwindle",
    },

    decoration = {
        rounding       = tide.rounding,
        rounding_power = 2,

        -- Change transparency of focused and unfocused windows
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        -- Subtle shadow: just a hint of lift (22% black focused, 10% others)
        shadow = {
            enabled        = true,
            range          = 22,
            render_power   = 3,
            offset         = "0 2",
            color          = 0x38000000,
            color_inactive = 0x1a000000,
        },

        -- Frosted glass: strong blur, slightly darkened, a touch of grain
        blur = {
            enabled           = true,
            size              = 8,
            passes            = 3,
            noise             = 0.015,
            contrast          = 0.95,
            brightness        = 0.85,
            vibrancy          = 0.25,
            vibrancy_darkness = 0.2,
            popups            = true,
            new_optimizations = true,
        },
    },

    animations = {
        enabled = not tide.reduce_motion,   -- tide.toml [accessibility]
    },
})

-- Default curves and animations, see https://wiki.hypr.land/configuring/core/animations/
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })

-- Tide's one curve for everything that opens and closes (panels, palette, notifications, OSD)
hl.curve("tide",           { type = "bezier", points = { {tide.curve[1], tide.curve[2]}, {tide.curve[3], tide.curve[4]} } })

-- Default springs
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333 })

hl.animation({ leaf = "global",        enabled = true,  speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4.1,  spring = "easy",         style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 1.49, bezier = "linear",       style = "popin 87%" })
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 3.03, bezier = "quick" })
-- Layers (palette, notifications, OSD, power menu) and workspaces share Tide's timing:
-- open in tide.normal_ms, close in tide.fast_ms. Hyprland speed is in tenths of a second.
hl.animation({ leaf = "layers",        enabled = true,  speed = tide.normal_ms / 100, bezier = "tide" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = tide.normal_ms / 100, bezier = "tide", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = tide.fast_ms / 100,   bezier = "tide", style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = tide.normal_ms / 100, bezier = "tide" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = tide.fast_ms / 100,   bezier = "tide" })
hl.animation({ leaf = "workspaces",    enabled = true,  speed = tide.normal_ms / 100, bezier = "tide", style = "fade" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = tide.normal_ms / 100, bezier = "tide", style = "fade" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = tide.normal_ms / 100, bezier = "tide", style = "fade" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 7,    bezier = "quick" })

-- Ref https://wiki.hypr.land/configuring/core/rules/workspace-rules/
-- "Smart gaps" / "No gaps when only"
-- uncomment all if you wish to use that.
-- hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
-- hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
-- hl.window_rule({
--     name  = "no-gaps-wtv1",
--     match = { float = false, workspace = "w[tv1]" },
--     border_size = 0,
--     rounding    = 0,
-- })
-- hl.window_rule({
--     name  = "no-gaps-f1",
--     match = { float = false, workspace = "f[1]" },
--     border_size = 0,
--     rounding    = 0,
-- })

-- See https://wiki.hypr.land/configuring/layouts/dwindle-layout/ for more
hl.config({
    dwindle = {
        preserve_split = true, -- You probably want this
    },
})

-- See https://wiki.hypr.land/configuring/layouts/master-layout/ for more
hl.config({
    master = {
        new_status = "master",
    },
})

-- See https://wiki.hypr.land/configuring/layouts/scrolling-layout/ for more
hl.config({
    scrolling = {
        fullscreen_on_one_column = true,
    },
})

----------------
----  MISC  ----
----------------

hl.config({
    misc = {
        force_default_wallpaper = 0,     -- No anime mascot wallpapers; awww draws the wallpaper
        disable_hyprland_logo   = true,
        focus_on_activate       = true,  -- let apps raise their window, e.g. when you click their notification
    },
})


----------------
---- LAYERS ----
----------------

hl.config({
    layers = {
        allow_new_top_layers_over_existing_fullscreen = true, -- Set to false to make newly mapped top layers render below existing covering fullscreen window
    },
})


---------------
---- INPUT ----
---------------

hl.config({
    input = {
        kb_layout  = "us",
        kb_variant = "",
        kb_model   = "",
        kb_options = "ctrl:swap_lalt_lctl", -- Left Alt <-> Left Ctrl (Mac-style)
        kb_rules   = "",

        -- Focus follows the pointer (1), or with click_to_focus in tide.toml [cursor], moves
        -- only on a click (2: the window under the pointer still gets scrolling).
        follow_mouse = tide.click_to_focus and 2 or 1,
        -- Focus follows the pointer only when it crosses into another window, not on every
        -- nudge, so the pointer can stay put when you switch windows from the keyboard.
        mouse_refocus = false,

        sensitivity = 0, -- -1.0 - 1.0, 0 means no modification.

        touchpad = {
            natural_scroll       = false, -- traditional (Mac with "Natural scrolling" off)
            scroll_factor        = 0.3,   -- scroll speed multiplier; lower = slower, 1.0 = default
            tap_to_click         = true,
            disable_while_typing = true,
            clickfinger_behavior = true, -- 2-finger click = right click, 3-finger = middle
        },
    },
    -- Never move the pointer: Alt+Tab, Super+arrows and workspace switches leave it
    -- where you left it (mouse_refocus above keeps focus from jumping back to it).
    cursor = {
        no_warps = true,
    },
})

hl.gesture({
    fingers = 3,
    direction = "horizontal",
    action = "workspace"
})
-- Mission Control (~/.config/quickshell/overview): swipe up with three fingers to open, down to close
hl.gesture({ fingers = 3, direction = "up",   action = function() hl.dispatch(hl.dsp.event("overview\topen")) end })
hl.gesture({ fingers = 3, direction = "down", action = function() hl.dispatch(hl.dsp.event("overview\tclose")) end })

-- Per-device config goes here, see https://wiki.hypr.land/configuring/core/devices/
-- (device names come from `hyprctl devices`)
hl.device({
    name          = "mx-anywhere-3s-mouse", -- Logitech MX Anywhere 3S (Bluetooth)
    sensitivity   = -0.5,                   -- -1.0 (slowest) .. 1.0 (fastest); 0 = default
    accel_profile = "adaptive",             -- "flat" = no acceleration
})


---------------------
---- KEYBINDINGS ----
---------------------

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

-- Example binds, see https://wiki.hypr.land/configuring/core/binds/ for more
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + C", hl.dsp.window.close())
hl.bind(mainMod .. " + M", hl.dsp.event("power\ttoggle"))   -- the power menu (log out, restart, ...), not an instant exit
-- The power key opens it too: logind ignores the short press (tide/system/logind-tide.conf);
-- holding it still forces the machine off. On the lock screen it puts the machine to sleep.
hl.bind("XF86PowerOff", hl.dsp.exec_cmd("~/.config/hypr/scripts/power-key.sh"), { locked = true })
-- The bar's two other panels, like Windows' Win+A and Win+N
hl.bind(mainMod .. " + A", hl.dsp.event("quick\ttoggle"))    -- quick settings
hl.bind(mainMod .. " + N", hl.dsp.event("glance\ttoggle"))   -- calendar: the month, weather, today's events
-- Notifications from the keyboard: dismiss or open the newest banner, Do not disturb
hl.bind(mainMod .. " + BACKSPACE", hl.dsp.exec_cmd("qs -c tide ipc call notifications dismissNewest"))
hl.bind(mainMod .. " + RETURN", hl.dsp.exec_cmd("qs -c tide ipc call notifications activateNewest"))
hl.bind(mainMod .. " + SHIFT + D", hl.dsp.exec_cmd("qs -c tide ipc call notifications dnd"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager))
-- Float (toggle); a window that starts floating is centred rather than left where its tile was
hl.bind(mainMod .. " + V", function()
    hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
    local w = hl.get_active_window()
    if w and w.floating then hl.dispatch(hl.dsp.window.center()) end
end)
-- Screen zoom (around the pointer): Super+= in, Super+- out, Super+Shift+- back to normal
local zoom = 1
local function setZoom(z)
    zoom = math.max(1, math.min(z, 10))
    if zoom < 1.05 then zoom = 1 end
    hl.config({ cursor = { zoom_factor = zoom } })
end
hl.bind(mainMod .. " + equal",         function() setZoom(zoom * 1.4) end, { repeating = true })
hl.bind(mainMod .. " + minus",         function() setZoom(zoom / 1.4) end, { repeating = true })
hl.bind(mainMod .. " + SHIFT + minus", function() setZoom(1) end)
hl.bind(mainMod .. " + SHIFT + C", hl.dsp.window.center())                                   -- centre a floating window
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))  -- maximize, bar stays
-- Resize from the keyboard: Super+R, then arrows or H/J/K/L (Shift: bigger steps); Enter or Esc ends it
hl.bind(mainMod .. " + R", function()
    hl.dispatch(hl.dsp.submap("resize"))
    hl.dispatch(hl.dsp.exec_cmd("notify-send -e -u low -a Resize -h string:x-canonical-private-synchronous:resize 'Resizing' 'Arrows or H J K L resize, Shift for bigger steps. Enter or Esc when done.'"))
end)
hl.define_submap("resize", function()
    local keys = { left = { -1, 0 }, right = { 1, 0 }, up = { 0, -1 }, down = { 0, 1 },
                   h = { -1, 0 }, l = { 1, 0 }, k = { 0, -1 }, j = { 0, 1 } }
    for key, d in pairs(keys) do
        hl.bind(key,              hl.dsp.window.resize({ x = d[1] * 40,  y = d[2] * 40,  relative = true }), { repeating = true })
        hl.bind("SHIFT + " .. key, hl.dsp.window.resize({ x = d[1] * 160, y = d[2] * 160, relative = true }), { repeating = true })
    end
    for _, key in ipairs({ "Return", "Escape", "SUPER + R" }) do
        hl.bind(key, function()
            hl.dispatch(hl.dsp.submap("reset"))
            hl.dispatch(hl.dsp.exec_cmd("qs -c tide ipc call notifications dismissTag resize"))
        end)
    end
end)
hl.bind(mainMod .. " + SPACE", menu)
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.event("launcher\tclipboard"))  -- palette on the clipboard history
hl.bind(mainMod .. " + period", hl.dsp.event("launcher\temoji"))          -- emoji, symbols and kaomoji
hl.bind(mainMod .. " + SHIFT + N", hl.dsp.event("launcher\twsname"))      -- name the workspace you're on
hl.bind(mainMod .. " + SHIFT + X", hl.dsp.exec_cmd("~/.config/hypr/scripts/pick-color.sh"))  -- colour picker
hl.bind(mainMod .. " + ALT + up", hl.dsp.event("overview\ttoggle"))      -- Mission Control (ALT = key labelled Ctrl)
hl.bind(mainMod .. " + ALT + down", hl.dsp.event("overview\tclose"))     -- ...and back out of it
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + T", hl.dsp.layout("togglesplit"))    -- dwindle only (was SUPER+J)
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen())
hl.bind(mainMod .. " + Escape", hl.dsp.exec_cmd("loginctl lock-session")) -- lock (hypridle runs hyprlock)
hl.bind(mainMod .. " + SHIFT + Escape", hl.dsp.exec_cmd("systemctl suspend")) -- sleep (hypridle locks first)

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))
-- ...and with Shift, move the window that way
for _, dir in ipairs({ "left", "right", "up", "down" }) do
    hl.bind(mainMod .. " + SHIFT + " .. dir, hl.dsp.window.move({ direction = dir }))
end

-- Vim-style: SUPER + H/J/K/L to focus, SUPER + SHIFT + H/J/K/L to move the window
local vimDirs = { H = "left", J = "down", K = "up", L = "right" }
for key, dir in pairs(vimDirs) do
    hl.bind(mainMod .. " + " .. key,           hl.dsp.focus({ direction = dir }))
    hl.bind(mainMod .. " + SHIFT + " .. key,   hl.dsp.window.move({ direction = dir }))
end

-- Switch workspaces with mainMod + [0-9]
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,             hl.dsp.focus({ workspace = i}))
    hl.bind(mainMod .. " + SHIFT + " .. key,     hl.dsp.window.move({ workspace = i }))
end

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Step to the next/previous workspace by number, like Ctrl+Arrow between Spaces on a Mac.
-- It walks the dashes Waybar shows (1-5 always, more when used), empty ones included, and
-- stops at either end. With Shift it takes the active window along, and may go one past the
-- last dash so a window can move onto a fresh workspace (never past 10).
-- With Ctrl and Alt swapped (kb_options above), ALT here is the key labelled Ctrl.
local function stepTarget(current, delta, take, ids)
    local last = 5                               -- matches waybar's persistent-workspaces
    for _, id in ipairs(ids) do
        if id > last and id <= 10 then last = id end
    end
    if take then last = math.min(last + 1, 10) end
    local target = current + delta
    if current < 1 or target < 1 or target > last then return nil end
    return target
end
local function step(delta, take)
    return function()
        local ids = {}
        for _, ws in ipairs(hl.get_workspaces()) do ids[#ids + 1] = ws.id end
        local target = stepTarget(hl.get_active_workspace().id, delta, take, ids)
        if not target then return end
        if take then
            hl.dispatch(hl.dsp.window.move({ workspace = target }))
        else
            hl.dispatch(hl.dsp.focus({ workspace = target }))
        end
    end
end
-- dont_inhibit: these still work while an app captures shortcuts (Moonlight showing another
-- machine), so paging never gets stuck on its workspace. A desktop that is viewed that way
-- (host.nested, see hosts/vega.lua) leaves them to the outer desktop.
if not host.nested then
    local through = { dont_inhibit = true }
    hl.bind(mainMod .. " + ALT + right",         step(1, false),  through)
    hl.bind(mainMod .. " + ALT + left",          step(-1, false), through)
    hl.bind(mainMod .. " + ALT + SHIFT + right", step(1, true),   through)
    hl.bind(mainMod .. " + ALT + SHIFT + left",  step(-1, true),  through)
end

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true })   -- no repeat: holding it would flip mute on and off
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true })
-- Brightness: change it, then tell the Tide pop-up (~/.config/quickshell/tide/Osd.qml) to show it.
-- (Volume needs no event: the pop-up follows PipeWire directly.)
local function brightness(step)
    return function()
        hl.exec_cmd("brightnessctl -e4 -n2 set " .. step .. " >/dev/null && hyprctl dispatch 'hl.dsp.event(\"osd\\tbrightness\")'")
    end
end
hl.bind("XF86MonBrightnessUp",   brightness("5%+"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", brightness("5%-"), { locked = true, repeating = true })
-- With Shift: 1% steps, for fine adjustment
hl.bind("SHIFT + XF86MonBrightnessUp",   brightness("1%+"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86MonBrightnessDown", brightness("1%-"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 1%+"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-"),      { locked = true, repeating = true })

-- Screenshots (hyprshot): saved to ~/Pictures/Screenshots and copied to the clipboard
-- Screenshots are saved and copied; the notification offers Open, Annotate, Show in Files, Delete
local function shot(mode)   -- (hyprshot takes everything after -- as the command)
    return hl.dsp.exec_cmd("hyprshot -s -m " .. mode .. " -o ~/Pictures/Screenshots -- ~/.config/hypr/scripts/saved-notify.sh")
end
hl.bind("Print",                    shot("region"))
hl.bind("SHIFT + Print",            shot("window"))
hl.bind(mainMod .. " + Print",      shot("output"))
hl.bind(mainMod .. " + SHIFT + P",  shot("region")) -- for keyboards without Print
hl.bind(mainMod .. " + SHIFT + R",  hl.dsp.exec_cmd("~/.config/hypr/scripts/record.sh"))   -- record the screen (again: stop)
hl.bind(mainMod .. " + SHIFT + T",  hl.dsp.exec_cmd("~/.config/hypr/scripts/ocr.sh"))      -- copy the text in a region
hl.bind("CTRL + SHIFT + 5",          hl.dsp.event("capture\ttoggle"))                 -- capture bar (Cmd+Shift+5 on a Mac)

-- Wallpapers (Waypaper Engine + awww). With a playlist running these step through
-- the playlist; otherwise random picks from all images and arrows walk history.
local wallpaper = "~/.config/hypr/scripts/wallpaper.sh"
hl.bind(mainMod .. " + W",           hl.dsp.exec_cmd(wallpaper .. " random"))
hl.bind(mainMod .. " + SHIFT + W",   hl.dsp.exec_cmd("waypaper-engine run"))   -- open the gallery
-- (CTRL here is the key labelled Alt, since the two are swapped)
hl.bind(mainMod .. " + CTRL + left",  hl.dsp.exec_cmd(wallpaper .. " prev"))
hl.bind(mainMod .. " + CTRL + right", hl.dsp.exec_cmd(wallpaper .. " next"))

-- Mac-style Cmd+Tab app switcher, see appswitch.lua (not on a nested desktop: the outer one switches)
if not host.nested then require("appswitch").setup() end

-- Drop-down terminal on Super+`, see dropdown.lua
require("dropdown").setup(mainMod)
require("wsnames").setup()          -- workspace names from the launcher (wsnames.lua)

-- Requires playerctl
-- Media keys; then the pop-up shows the track that's on (quickshell/tide/Osd.qml)
local function media(cmd, what)
    return hl.dsp.exec_cmd("playerctl " .. cmd .. " && hyprctl dispatch 'hl.dsp.event(\"osd\\tmedia\\t" .. what .. "\")'")
end
hl.bind("XF86AudioNext",  media("next", "next"),         { locked = true })
hl.bind("XF86AudioPause", media("play-pause", "play"),   { locked = true })
hl.bind("XF86AudioPlay",  media("play-pause", "play"),   { locked = true })
hl.bind("XF86AudioPrev",  media("previous", "previous"), { locked = true })


--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/configuring/core/rules/

-- Example window rules that are useful

hl.window_rule({
    -- Ignore maximize requests from all apps. You'll probably like this.
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})

hl.window_rule({
    -- Fix some dragging issues with XWayland
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- Layer rules also return a handle.
-- local overlayLayerRule = hl.layer_rule({
--     name  = "no-anim-overlay",
--     match = { namespace = "^my-overlay$" },
--     no_anim = true,
-- })
-- overlayLayerRule:set_enabled(false)

-- Frosted-glass blur behind the bar (and its tooltips and menus).
-- ignore_alpha skips near-transparent pixels, so clear areas don't blur.
hl.layer_rule({
    name         = "blur-waybar",
    match        = { namespace = "^waybar$" },
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.3,
})
-- Mission Control is never unmapped: closed, it waits on the background layer, and order = 1
-- keeps it under the wallpaper there (a higher order is further back); opening raises it to
-- the overlay layer. It does all its own animation, so Hyprland adds none.
-- Not blurred here either: it is opaque and blurs the wallpaper itself, once. (Blurring the
-- screen behind it every frame held it to 24-40 fps.)
hl.layer_rule({
    name         = "overview",
    match        = { namespace = "^overview$" },
    no_anim      = true,
    order        = 1,
})
hl.layer_rule({
    name         = "blur-palette",
    match        = { namespace = "^launcher$" },
    blur         = true,
    ignore_alpha = 0.3,
})
hl.layer_rule({
    name         = "blur-tide-popups",               -- volume pill, power menu, quick settings, notifications, glance, capture bar
    match        = { namespace = "^tide-(osd|power|quick|notes|glance|capture|countdown)$" },
    blur         = true,
    ignore_alpha = 0.3,
})

-- Hyprland-run windowrule
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },

    move  = "20 monitor_h-120",
    float = true,
})

hl.window_rule({
    -- Wispr Flow's status pill: no border, shadow or blur, and never takes focus
    name  = "wispr-flow-status-pill",
    match = { class = "^wispr-flow$", title = "^(Status|Flow Status Indicator)$" },

    decorate    = false,
    border_size = 0,
    no_shadow   = true,
    no_blur     = true,
    no_focus    = true,
})

-- Don't stretch XWayland apps on the 2x screen (that's what makes them pixelated).
-- Apps that can scale themselves (e.g. Wispr Flow with --force-device-scale-factor=2) render sharp instead.
hl.config({
    xwayland = {
        force_zero_scaling = true,
    },
})

-- This machine's own additions, last so they can override anything above.
if host.setup then host.setup() end
