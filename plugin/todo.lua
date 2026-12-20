-- Neovim sources plugin/ at startup. Load each command's backend on invocation
-- so registering the commands works even when optional pickers are absent.
if vim.fn.has("nvim-0.12") == 0 then
  return
end

local command = vim.api.nvim_create_user_command

local function search_options(cmd)
  -- Neovim already unescaped spaces within each argument.
  return require("todo-comments.config").search_options(cmd.fargs)
end

command("TodoQuickFix", function(cmd)
  require("todo-comments.search").setqflist(search_options(cmd))
end, { nargs = "*" })

command("TodoLocList", function(cmd)
  require("todo-comments.search").setloclist(search_options(cmd))
end, { nargs = "*" })

command("TodoFzfLua", function(cmd)
  require("todo-comments.fzf").todo(search_options(cmd))
end, { nargs = "*" })

-- These integrations have their own Ex argument parsers. Forward the original arguments.
command("TodoTelescope", "Telescope todo-comments todo <args>", { nargs = "*" })
command("TodoTrouble", "Trouble todo <args>", { nargs = "*" })
