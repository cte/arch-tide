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
    -- Hyprland creates the workspace when it is first shown, and again after the terminal was
    -- closed. If it is empty, start the terminal on it, at 80x24. (It isn't empty when the
    -- terminal's own window created it: hidden again before the window had appeared.)
    -- Ghostty doesn't count its padding (ghostty/config) in the size it is asked for, so
    -- 4 columns and 2 rows are added to make room for it.
    hl.on("workspace.created", function(ws)
        if ws.name == "special:dropdown" and ws.is_empty then
            hl.exec_cmd("ghostty --class=" .. M.CLASS .. " --window-width=84 --window-height=26")
        end
    end)

    -- Centred, 8px below the 40px bar; Ghostty picks the size (above)
    hl.window_rule({
        name  = "dropdown-terminal",
        match = { class = "^tide\\.dropdown$" },

        float     = true,
        move      = "((monitor_w-window_w)/2) 48",
        workspace = "special:dropdown",
    })

    -- Slide down a short way from the bar while fading in, and back up while fading out.
    -- The distance is a share of the screen height (negative: from above). Speed is in tenths
    -- of a second; in eases out softly, so the motion doesn't finish in the first few frames.
    hl.curve("dropdown", { type = "bezier", points = { {0.33, 1}, {0.68, 1} } })   -- ease-out cubic
    hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 3.2,
                   bezier = "dropdown",       style = "slidefadevert -10%" })
    hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 2.2,
                   bezier = "easeInOutCubic", style = "slidefadevert -10%" })

    -- No dimming of the rest of the screen while it is open: fading the dim repaints (and
    -- re-blurs) the whole 2880x1920 screen on every frame of the slide, which can make it stutter.
    hl.config({ decoration = { dim_special = 0 } })

    hl.bind(mainMod .. " + grave", hl.dsp.workspace.toggle_special("dropdown"))
end

return M
