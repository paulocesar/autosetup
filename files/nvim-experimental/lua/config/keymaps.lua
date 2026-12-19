-- General key mappings (plugin mappings live with their plugin spec).

local map = vim.keymap.set

-- <count><leader>b jumps to buffer <count>; without a count, the alternate buffer
map("n", "<leader>b", function()
  return ":<C-u>b" .. (vim.v.count > 0 and vim.v.count or "#") .. "<CR>"
end, { expr = true, desc = "Go to buffer [count]" })

-- next / previous buffer
map("", "<leader>l", ":bnext<CR>", { desc = "Next buffer" })
map("", "<leader>h", ":bprevious<CR>", { desc = "Previous buffer" })

-- close the current buffer but keep the window layout
map("", "<leader>q", ":bp<bar>sp<bar>bn<bar>bd<CR>", { desc = "Close buffer, keep window" })

-- re-sync syntax highlighting from the start of the file
map("", "<leader>s", ":syntax sync fromstart<CR>", { desc = "Refresh syntax highlight" })

-- clear search highlight
map("n", "<leader><space>", ":nohlsearch<CR>", { desc = "Clear search highlight" })
