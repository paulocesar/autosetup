-- Bootstrap lazy.nvim (plugin manager) and load every spec in lua/plugins/.

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
  local out = vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "--branch=stable",
    "https://github.com/folke/lazy.nvim.git",
    lazypath,
  })
  if vim.v.shell_error ~= 0 then
    vim.api.nvim_echo({
      { "Failed to clone lazy.nvim:\n", "ErrorMsg" },
      { out, "WarningMsg" },
    }, true, {})
    return
  end
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
  spec = { { import = "plugins" } },
  -- load plugins at startup, like vim-plug did
  defaults = { lazy = false },
  install = { colorscheme = { "default" } },
  checker = { enabled = false },
  change_detection = { notify = false },
})

-- lazy.nvim resets the runtimepath and guesses nvim's lib dir as <prefix>/lib64/nvim
-- whenever <prefix>/lib64 exists (it does on Debian amd64, for the dynamic loader),
-- dropping <prefix>/lib/nvim and the treesitter parsers bundled there (Debian's nvim
-- highlights Lua with them). Put the real one back.
local lib = vim.fn.fnamemodify(vim.fn.resolve(vim.v.progpath), ":p:h:h") .. "/lib/nvim"
if vim.uv.fs_stat(lib) and not vim.tbl_contains(vim.opt.rtp:get(), lib) then
  vim.opt.rtp:append(lib)
end
