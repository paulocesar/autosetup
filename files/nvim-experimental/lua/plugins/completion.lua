-- Completion popup (new: the old config had completion turned off).
-- <C-space> opens it, <C-n>/<C-p> move, <C-y> accepts, <C-e> closes.
return {
  "saghen/blink.cmp",
  version = "1.*", -- release tags ship a prebuilt fuzzy matcher
  opts = {
    keymap = { preset = "default" },
    completion = { documentation = { auto_show = false } },
    sources = { default = { "lsp", "path", "snippets", "buffer" } },
    fuzzy = { implementation = "prefer_rust_with_warning" },
  },
}
