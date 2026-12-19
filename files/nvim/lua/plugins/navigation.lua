-- Moving around: tmux panes, file tree, fuzzy file finder.
return {
  -- C-h/j/k/l moves between nvim splits and tmux panes (pairs with ~/.tmux.conf)
  { "christoomey/vim-tmux-navigator" },

  {
    "preservim/nerdtree",
    lazy = false, -- its startup autocmds must exist before VimEnter
    keys = {
      { "<C-t>", "<cmd>NERDTreeToggle<CR>", desc = "Toggle NERDTree" },
    },
    config = function()
      local group = vim.api.nvim_create_augroup("user_nerdtree", { clear = true })

      -- open NERDTree when nvim starts with a single directory argument
      vim.api.nvim_create_autocmd("StdinReadPre", {
        group = group,
        callback = function()
          vim.g.user_std_in = true
        end,
      })
      vim.api.nvim_create_autocmd("VimEnter", {
        group = group,
        callback = function()
          local args = vim.fn.argv()
          if #args == 1 and vim.fn.isdirectory(args[1]) == 1 and not vim.g.user_std_in then
            vim.cmd("NERDTree " .. vim.fn.fnameescape(args[1]))
            vim.cmd("wincmd p")
            vim.cmd("enew")
            vim.cmd("cd " .. vim.fn.fnameescape(args[1]))
          end
        end,
      })

      -- quit nvim when NERDTree is the only window left in the only tab
      vim.api.nvim_create_autocmd("BufEnter", {
        group = group,
        callback = function()
          if
            vim.fn.tabpagenr("$") == 1
            and vim.fn.winnr("$") == 1
            and vim.fn.exists("b:NERDTree") == 1
            and vim.fn.eval("b:NERDTree.isTabTree()") == 1
          then
            vim.cmd("quit")
          end
        end,
      })
    end,
  },

  {
    "ctrlpvim/ctrlp.vim",
    init = function()
      vim.g.ctrlp_custom_ignore = [[node_modules\|DS_Store\|.git]]
    end,
  },
}
