-- Workspace names (optional). The launcher's "Name this workspace" sets one for the
-- workspace you're on (scripts/wsname.py); the overview shows it under the miniature.
-- Names live in ~/.local/state/tide/workspace-names ("3<TAB>Mail" lines, outside the repo)
-- and become workspace rules here, so a workspace that empties and is removed comes back
-- with its name.
local M = {}

function M.setup()
    local f = io.open(os.getenv("HOME") .. "/.local/state/tide/workspace-names", "r")
    if not f then return end
    for line in f:lines() do
        local id, name = line:match("^(%d+)\t(.+)$")
        if id then hl.workspace_rule({ workspace = id, default_name = name }) end
    end
    f:close()
end

return M
