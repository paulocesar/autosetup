-- User commands.

local exclude = " --exclude-dir=node_modules --exclude-dir=public"

-- :Gp <pattern> [path]  recursive grep, results in the quickfix list
vim.api.nvim_create_user_command("Gp", function(o)
  vim.cmd("grep -rn " .. o.args .. exclude)
  vim.cmd.copen()
end, { nargs = "+", desc = "Recursive grep" })

-- :Gpi <pattern> [path]  same, case-insensitive
vim.api.nvim_create_user_command("Gpi", function(o)
  vim.cmd("grep -rin " .. o.args .. exclude)
  vim.cmd.copen()
end, { nargs = "+", desc = "Recursive grep (ignore case)" })

-- lowercase aliases
vim.cmd.cabbrev("gp", "Gp")
vim.cmd.cabbrev("gpi", "Gpi")
