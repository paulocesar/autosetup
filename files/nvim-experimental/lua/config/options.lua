-- Editor options.

-- leader is <space>; set before lazy.nvim so plugin mappings pick it up
vim.g.mapleader = " "
vim.g.maplocalleader = " "

local opt = vim.opt

-- reload files changed outside of nvim
opt.autoread = true

-- make backspace delete any character
opt.backspace = { "indent", "eol", "start" }

-- open new splits below / to the right
opt.splitbelow = true
opt.splitright = true

-- indentation: 2 spaces, tabs expanded
opt.smartindent = true
opt.tabstop = 2
opt.shiftwidth = 2
opt.softtabstop = 2
opt.expandtab = true

-- keep 10 lines visible above/below the cursor
opt.scrolloff = 10

-- line numbers and cursor position
opt.number = true
opt.ruler = true

-- search
opt.incsearch = true
opt.showmatch = true
opt.hlsearch = true
opt.ignorecase = true
opt.smartcase = true

-- swap / undo / backup files go to ~/.tmp (falls back to /tmp)
local tmp = vim.fn.expand("~/.tmp")
vim.fn.mkdir(tmp, "p")
opt.directory = { tmp .. "//", "/tmp//" }
opt.undodir = { tmp .. "//", "/tmp//" }
opt.backupdir = { tmp .. "//", "/tmp//" }

-- persistent undo history that survives closing the file
opt.undofile = true

-- 80-column guide
opt.colorcolumn = "81"

-- always show the status line
opt.laststatus = 2
