-- Autocommands.

local group = vim.api.nvim_create_augroup("user_config", { clear = true })
local autocmd = vim.api.nvim_create_autocmd

-- strip trailing whitespace on save (keeping the cursor where it was)
autocmd("BufWritePre", {
  group = group,
  pattern = "*",
  callback = function()
    local view = vim.fn.winsaveview()
    vim.cmd([[keeppatterns %s/\s\+$//e]])
    vim.fn.winrestview(view)
  end,
})

-- format XML with xmllint when using =
autocmd("FileType", {
  group = group,
  pattern = "xml",
  callback = function()
    vim.opt_local.equalprg = "xmllint --format --recover - 2>/dev/null"
  end,
})

-- The modern config highlights *.html as EJS (vim-jst). Here treesitter highlights
-- *.html as HTML and *.ejs with the embedded_template parser (lua/plugins/languages.lua).
vim.filetype.add({ extension = { ejs = "embedded_template" } })
