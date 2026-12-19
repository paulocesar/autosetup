-- Text editing helpers.
-- Commenting (gc / gcc) is built into Neovim, so tcomment_vim is not needed.
return {
  -- surround text with quotes, brackets, tags (ys / cs / ds, like vim-surround)
  {
    "kylechui/nvim-surround",
    version = "^4.0.0",
    lazy = false,
    opts = {},
    keys = {
      -- swap surrounding ' for "
      { "<leader>'", "cs'\"", remap = true, desc = "Change ' to \" around text" },
    },
  },
}
