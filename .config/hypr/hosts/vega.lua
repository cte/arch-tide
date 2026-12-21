-- vega: a desktop tower used through Sunshine/Moonlight, usually with no monitor attached.
-- Hyprland is started by ~/.config/systemd/user/hyprland-headless.service, not from tty1.
return {
    -- Seen inside Moonlight on another Tide desktop: workspace paging (Super+Alt+arrows) and the
    -- app switcher belong to that outer desktop, so they are not bound here.
    nested = true,

    -- Lock on request only. No idle lock, screen-off or suspend: a blanked virtual display
    -- can't be streamed, and there would be no way to wake it from the client.
    hypridle = "hypridle -c " .. os.getenv("HOME") .. "/.config/hypr/hosts/vega-hypridle.conf",

    setup = function()
        -- The virtual display Sunshine streams (sunshine.conf: output_name = HEADLESS-0).
        hl.monitor({ output = "HEADLESS-0", mode = "1920x1080@60", position = "0x0", scale = 1 })
        hl.on("hyprland.start", function()
            hl.exec_cmd(os.getenv("HOME") .. "/.config/hypr/hosts/vega-remote-desktop.sh")
        end)
    end,
}
