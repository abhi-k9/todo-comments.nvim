-- Neovim sources plugin/ at startup. Load each command's backend on invocation
-- so registering the commands works even when optional pickers are absent.
if vim.fn.has("nvim-0.12") == 0 then
  return
end

local command = vim.api.nvim_create_user_command

local function search_options(args)
  -- Neovim has already split fargs and unescaped spaces in directory names.
  local opts = {}
  for _, arg in ipairs(args) do
    local key, value = arg:match("^([%w_]+)=(.*)$")
    if key == "cwd" or key == "keywords" then
      opts[key] = value
    elseif key == "current_buffer_only" then
      opts.current_buffer_only = value == "true"
    elseif key == "open" then
      opts.open = value ~= "false"
    end
  end
  return opts
end

command("TodoQuickFix", function(cmd)
  require("todo-comments.search").setqflist(search_options(cmd.fargs))
end, { nargs = "*" })

command("TodoLocList", function(cmd)
  require("todo-comments.search").setloclist(search_options(cmd.fargs))
end, { nargs = "*" })

command("TodoFzfLua", function(cmd)
  require("todo-comments.fzf").todo(search_options(cmd.fargs))
end, { nargs = "*" })

-- These integrations have their own Ex argument parsers. Forward the original arguments.
command("TodoTelescope", "Telescope todo-comments todo <args>", { nargs = "*" })
command("TodoTrouble", "Trouble todo <args>", { nargs = "*" })
