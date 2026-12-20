-- Drop-down terminal: Super+` slides a Ghostty window down from under the bar, over
-- whatever is on screen; the same key slides it away again.
--
-- It lives on Hyprland's special workspace "dropdown", so hiding it only hides the
-- workspace: the shell keeps running, with its history and any running command intact.
-- The first press (or the first after the terminal was closed) starts a new one.
-- Cmd+Tab leaves it out (see appswitch.lua): it has its own key.

local M = {}

M.CLASS = "tide.dropdown"   -- Ghostty's --class: its own app ID, so rules can find it

function M.setup(mainMod)
    -- Showing the workspace while it is empty starts the terminal on it
    hl.workspace_rule({
        workspace        = "special:dropdown",
        on_created_empty = "ghostty --class=" .. M.CLASS,
    })

    -- 70% of the screen wide, a bit under half its height, centred 8px below the 40px bar
    hl.window_rule({
        name  = "dropdown-terminal",
        match = { class = "^tide\\.dropdown$" },

        float     = true,
        size      = "(monitor_w*0.7) (monitor_h*0.46)",
        move      = "(monitor_w*0.15) 48",
        workspace = "special:dropdown",
    })

    -- Slide down from the bar while fading in (and back up while fading out). The distance is
    -- a share of the screen height; negative makes it come from above, positive from below.
    -- Speed is in tenths of a second: 4.5 in (a soft ease-out, so the motion stays visible
    -- instead of finishing in the first few frames), 3 out (eases in and out).
    hl.curve("dropdown", { type = "bezier", points = { {0.33, 1}, {0.68, 1} } })   -- ease-out cubic
    hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 4.5,
                   bezier = "dropdown",       style = "slidefadevert -20%" })
    hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 3,
                   bezier = "easeInOutCubic", style = "slidefadevert -20%" })

    hl.bind(mainMod .. " + grave", hl.dsp.workspace.toggle_special("dropdown"))
end

return M
