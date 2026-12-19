-- Status bar and colorscheme tooling.
return {
  {
    "vim-airline/vim-airline",
    dependencies = { "vim-airline/vim-airline-themes" },
    init = function()
      vim.g.airline_theme = "papercolor"
      vim.g["airline#extensions#tabline#enabled"] = 1
      vim.g["airline#extensions#tabline#left_sep"] = " "
      vim.g["airline#extensions#tabline#left_alt_sep"] = "|"
    end,
  },

  -- preview colorschemes before choosing one
  { "mnishz/colorscheme-preview.vim" },

  -- Copilot (disabled)
  -- { "github/copilot.vim" },
}
