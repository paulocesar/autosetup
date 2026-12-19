-- Language servers through Neovim's built-in LSP client (replaces ALE).
--   :Mason              install servers, e.g. typescript-language-server, eslint-lsp,
--                       gopls, lua-language-server, html/css/json-lsp, lemminx
--                       (some need npm or go)
--   :LspEslintFixAll    eslint --fix for the buffer (what :ALEFix did)
-- Servers installed with mason start automatically; ones already on PATH
-- (e.g. gopls from `go install`, rust-analyzer from rustup) are enabled below.

-- servers to enable when their command is on PATH
local on_path = {
  "ts_ls", -- JavaScript, TypeScript, JSX (typescript-language-server)
  "eslint", -- vscode-eslint-language-server
  "gopls", -- Go
  "lua_ls", -- Lua (lua-language-server)
  "html", -- vscode-html-language-server
  "cssls", -- vscode-css-language-server
  "jsonls", -- vscode-json-language-server
  "lemminx", -- XML
  "rust_analyzer",
}

return {
  {
    "neovim/nvim-lspconfig",
    lazy = false,
    keys = {
      -- find source references
      { "<leader>d", vim.lsp.buf.definition, desc = "Go to definition" },
      { "<leader>r", vim.lsp.buf.references, desc = "Find references" },
      { "<leader>i", vim.lsp.buf.implementation, desc = "Go to implementation" },
      -- navigate between errors (wraps around the buffer)
      {
        "<leader>k",
        function()
          vim.diagnostic.jump({ count = -1, float = true })
        end,
        desc = "Previous diagnostic",
      },
      {
        "<leader>j",
        function()
          vim.diagnostic.jump({ count = 1, float = true })
        end,
        desc = "Next diagnostic",
      },
    },
    config = function()
      -- show problems inline and in the sign column, like ALE
      vim.diagnostic.config({ virtual_text = true, signs = true, severity_sort = true })

      for _, name in ipairs(on_path) do
        local cmd = (vim.lsp.config[name] or {}).cmd
        if type(cmd) == "table" and vim.fn.executable(cmd[1]) == 1 then
          vim.lsp.enable(name)
        end
      end
    end,
  },

  { "mason-org/mason.nvim", opts = {} },

  {
    "mason-org/mason-lspconfig.nvim",
    dependencies = { "mason-org/mason.nvim", "neovim/nvim-lspconfig" },
    opts = {}, -- enables every server installed with :Mason
  },
}
