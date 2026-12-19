-- Moving around: tmux panes, file tree, fuzzy finder.
return {
  -- C-h/j/k/l moves between nvim splits and tmux panes (pairs with ~/.tmux.conf)
  { "christoomey/vim-tmux-navigator" },

  -- file tree (replaces NERDTree)
  {
    "nvim-tree/nvim-tree.lua",
    lazy = false, -- its startup autocmds must exist before VimEnter
    keys = {
      { "<C-t>", "<cmd>NvimTreeToggle<CR>", desc = "Toggle file tree" },
    },
    init = function()
      -- nvim-tree replaces netrw
      vim.g.loaded_netrw = 1
      vim.g.loaded_netrwPlugin = 1
    end,
    config = function()
      require("nvim-tree").setup({
        -- netrw is disabled (init above), so there is nothing to hijack; hijacking would
        -- run `silent! autocmd! FileExplorer *` and leave E216 in v:errmsg
        disable_netrw = true,
        hijack_netrw = false,
        hijack_directories = { enable = false }, -- handled by the VimEnter autocmd below
        renderer = {
          -- plain ASCII: no Nerd Font needed
          icons = {
            show = { file = false, folder = false, folder_arrow = true, git = false },
            glyphs = { folder = { arrow_closed = "+", arrow_open = "-" } },
          },
        },
      })

      local group = vim.api.nvim_create_augroup("user_nvim_tree", { clear = true })

      -- `nvim <dir>`: cd into it, open the tree and an empty buffer next to it
      vim.api.nvim_create_autocmd("VimEnter", {
        group = group,
        callback = function(data)
          if vim.fn.isdirectory(data.file) ~= 1 then
            return
          end
          vim.cmd.enew()
          vim.cmd.bwipeout(data.buf)
          vim.cmd.cd(vim.fn.fnameescape(data.file))
          require("nvim-tree.api").tree.open({ focus = false })
        end,
      })

      -- quit nvim when the tree would be the only window left
      vim.api.nvim_create_autocmd("QuitPre", {
        group = group,
        callback = function()
          local tree_wins, other = {}, 0
          for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
            local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w))
            if name:match("NvimTree_") then
              table.insert(tree_wins, w)
            elseif vim.api.nvim_win_get_config(w).relative == "" then
              other = other + 1
            end
          end
          if other == 1 and vim.fn.tabpagenr("$") == 1 then
            for _, w in ipairs(tree_wins) do
              vim.api.nvim_win_close(w, true)
            end
          end
        end,
      })
    end,
  },

  -- fuzzy finder (replaces ctrlp and colorscheme-preview)
  {
    "nvim-telescope/telescope.nvim",
    dependencies = { "nvim-lua/plenary.nvim" },
    lazy = false,
    keys = {
      { "<C-p>", "<cmd>Telescope find_files<CR>", desc = "Find files" },
      { "<leader>g", "<cmd>Telescope live_grep<CR>", desc = "Grep in files" },
    },
    opts = {
      defaults = {
        file_ignore_patterns = { "node_modules", "%.DS_Store", "%.git/" },
      },
      pickers = {
        find_files = { hidden = true },
        -- :Telescope colorscheme previews schemes as you move
        colorscheme = { enable_preview = true },
      },
    },
  },
}
