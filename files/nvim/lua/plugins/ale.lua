-- ALE: asynchronous linting, fixing and code navigation.
return {
  "dense-analysis/ale",
  lazy = false, -- lint from startup, not only after the first key press
  init = function()
    -- ALE reads these when it loads, so they are set in `init`
    vim.g.ale_fixers = {
      javascript = { "eslint" },
      javascriptreact = { "eslint" },
      typescript = { "eslint" },
      typescriptreact = { "eslint" },
    }
    vim.g.ale_completion_enabled = 0
    vim.g.ale_completion_autoimport = 0
  end,
  keys = {
    -- find source references
    { "<leader>d", "<cmd>ALEGoToDefinition<CR>", desc = "Go to definition" },
    { "<leader>r", "<cmd>ALEFindReferences<CR>", desc = "Find references" },
    { "<leader>i", "<cmd>ALEGoToImplementation<CR>", desc = "Go to implementation" },
    -- navigate between errors
    { "<leader>k", "<Plug>(ale_previous_wrap)", desc = "Previous ALE error" },
    { "<leader>j", "<Plug>(ale_next_wrap)", desc = "Next ALE error" },
  },
}
