-- Status line with a buffer tabline (replaces vim-airline + its tabline).
-- Plain ASCII, so it needs no Nerd Font and works with notermguicolors.
return {
  "nvim-lualine/lualine.nvim",
  opts = {
    options = {
      theme = vim.o.background == "light" and "papercolor_light" or "papercolor_dark",
      icons_enabled = false,
      component_separators = "|",
      section_separators = "",
    },
    tabline = {
      lualine_a = { { "buffers", mode = 2 } }, -- name + buffer number, for <count><leader>b
    },
  },
}
