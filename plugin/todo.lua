local command = vim.api.nvim_create_user_command

local function search_options(args)
  local opts = {}
  for _, arg in ipairs(args) do
    local key, value = arg:match("^(%w+)=(.*)$")
    if key == "cwd" or key == "keywords" then
      opts[key] = value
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

command("TodoTelescope", "Telescope todo-comments todo <args>", { nargs = "*" })
command("TodoTrouble", "Trouble todo <args>", { nargs = "*" })
