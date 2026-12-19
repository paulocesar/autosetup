-- Text editing helpers.
return {
  -- comment lines (gc / gcc)
  { "tomtom/tcomment_vim" },

  -- surround text with quotes, brackets, tags
  {
    "tpope/vim-surround",
    lazy = false,
    keys = {
      -- swap surrounding ' for "
      { "<leader>'", "cs'\"", remap = true, desc = "Change ' to \" around text" },
    },
  },
}
