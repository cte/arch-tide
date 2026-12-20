-- Tide's colours, from ~/.config/tide/gen/tide.json (tide/apply.py writes it from tide.toml).
-- Without it, plain Mocha.
local function tide_overrides()
  local f = io.open(vim.fn.expand("~/.config/tide/gen/tide.json"))
  if not f then return {} end
  local ok, t = pcall(vim.json.decode, f:read("*a"))
  f:close()
  if not ok then return {} end
  local c, p, s = t.color, t.terminal.palette, t.shade   -- p: the terminal's 16, 1-based
  return {
    mocha = {
      -- syntax-only hues, no Tide token
      rosewater = "#f3d0c8", flamingo = "#f0b8b8", pink = "#e8a8e0", maroon = "#f497a3",
      peach = "#f2b880", teal = "#7fe0d6", sky = "#8fdcf0",
      -- the terminal palette and the shade ramp
      red = p[2], green = p[3], yellow = p[4], blue = p[5], mauve = p[6], sapphire = c.accent,
      lavender = p[13],
      text = c.fg, subtext1 = p[8], subtext0 = s.soft,
      overlay2 = s.quiet, overlay1 = s.subtle, overlay0 = p[9],
      surface2 = s.surface_hi, surface1 = s.line, surface0 = s.surface,
      base = c.window, mantle = s.mantle, crust = s.crust,
    },
  }
end

return {
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    opts = {
      flavour = "mocha",
      background = {
        dark = "mocha",
        light = "latte",
      },
      term_colors = true,
      -- Tide: let Ghostty's blurred glass show through, and recolour Mocha to match
      -- the desktop (same palette as Ghostty, Waybar, Starship).
      transparent_background = true,
      color_overrides = tide_overrides(),
      default_integrations = false,
      auto_integrations = false,
      integrations = {
        blink_cmp = { style = "bordered" },
        gitsigns = true,
        native_lsp = {
          enabled = true,
          underlines = {
            errors = { "underline" },
            hints = { "underline" },
            warnings = { "underline" },
            information = { "underline" },
          },
        },
        treesitter = true,
      },
      custom_highlights = function(colors)
        return {
          CursorLine = { bg = colors.mantle },
          FloatBorder = { fg = colors.surface2, bg = colors.mantle },
          FloatTitle = { fg = colors.lavender, bg = colors.mantle, style = { "bold" } },
          NormalFloat = { bg = colors.mantle },
          Pmenu = { bg = colors.mantle },
          PmenuSel = { bg = colors.surface0, style = { "bold" } },
          Visual = { bg = colors.surface0 },
          WinSeparator = { fg = colors.surface1 },
        }
      end,
    },
    config = function(_, opts)
      require("catppuccin").setup(opts)
      vim.cmd.colorscheme("catppuccin")
    end,
  },
}
