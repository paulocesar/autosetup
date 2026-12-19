-- Neovim entry point. Each concern lives in its own module under lua/config/;
-- plugin specs live under lua/plugins/ and are loaded by lazy.nvim.

require("config.options") -- must come first: sets <leader> before any mapping
require("config.lazy") -- bootstrap lazy.nvim and load lua/plugins/*
require("config.keymaps")
require("config.autocmds")
require("config.commands")
require("config.colors")
