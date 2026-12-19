-- Syntax highlighting with treesitter (replaces vim-javascript, vim-es6, vim-jsx,
-- vim-jst and rust.vim). Parsers are compiled with the tree-sitter CLI and a C
-- compiler, both installed by setup.sh.

local parsers = {
  "bash",
  "css",
  "embedded_template", -- EJS
  "go",
  "gomod",
  "html",
  "javascript", -- also parses JSX
  "json",
  "lua",
  "markdown",
  "markdown_inline",
  "rust",
  "tsx",
  "typescript",
  "vim",
  "vimdoc",
  "xml",
  "yaml",
}

return {
  "nvim-treesitter/nvim-treesitter",
  branch = "main",
  lazy = false,
  build = ":TSUpdate",
  config = function()
    local ts = require("nvim-treesitter")
    -- not the default ~/.local/share/nvim/site: Debian's Neovim 0.10 (modern mode)
    -- reads that too, and these parsers are built for a newer Neovim
    ts.setup({ install_dir = vim.fn.stdpath("data") .. "/treesitter" })

    -- install the parsers above and wait (setup.sh runs this headless)
    vim.api.nvim_create_user_command("TSInstallConfigured", function()
      ts.install(parsers):wait(300000)
    end, { desc = "Install the configured treesitter parsers" })

    -- start treesitter highlighting for any filetype that has a parser
    vim.api.nvim_create_autocmd("FileType", {
      group = vim.api.nvim_create_augroup("user_treesitter", { clear = true }),
      callback = function(args)
        pcall(vim.treesitter.start, args.buf)
      end,
    })
  end,
}
