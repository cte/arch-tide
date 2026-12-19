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
      color_overrides = {
        mocha = {
          rosewater = "#f3d0c8", flamingo = "#f0b8b8", pink = "#e8a8e0", mauve = "#c3a6f5",
          red = "#ff7a8a", maroon = "#f497a3", peach = "#f2b880", yellow = "#f5d77a",
          green = "#8fe3c0", teal = "#7fe0d6", sky = "#8fdcf0", sapphire = "#6fd3ee",
          blue = "#6fa8ee", lavender = "#9cc4f5",
          text = "#e8f6fa", subtext1 = "#c8dde4", subtext0 = "#a9c3cb",
          overlay2 = "#7aa0ab", overlay1 = "#5f8794", overlay0 = "#4b6b75",
          surface2 = "#2e5966", surface1 = "#1f4250", surface0 = "#13303a",
          base = "#07161d", mantle = "#0b1d24", crust = "#061217",
        },
      },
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
