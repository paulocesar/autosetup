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

-- highlight .html files as EJS templates
autocmd({ "BufNewFile", "BufRead" }, {
  group = group,
  pattern = "*.html",
  callback = function()
    vim.opt_local.syntax = "jst"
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
