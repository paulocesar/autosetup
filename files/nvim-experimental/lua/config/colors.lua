-- Colorscheme and highlight overrides (256-color terminal palette).

vim.opt.termguicolors = false
vim.cmd.colorscheme("default")

-- Like :highlight, change only the given attributes and keep the rest of the group.
local function hl(name, attrs)
  local current = vim.api.nvim_get_hl(0, { name = name, link = false })
  vim.api.nvim_set_hl(0, name, vim.tbl_extend("force", current, attrs))
end

local function apply()
  hl("ColorColumn", { ctermbg = "gray", ctermfg = "red" })
  hl("Search", { ctermfg = "white" })
  hl("Visual", { ctermfg = "white" })
  hl("Pmenu", { ctermbg = "black", ctermfg = "white", bold = true })
  hl("PmenuSel", { ctermbg = "white", ctermfg = "black" })
end

apply()

-- keep the overrides when switching colorschemes (e.g. with colorscheme-preview)
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("user_colors", { clear = true }),
  callback = apply,
})
