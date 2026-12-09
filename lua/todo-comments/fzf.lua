local Config = require("todo-comments.config")
local Grep = require("fzf-lua.providers.grep")

local M = {}

---@param opts? {keywords?: string|string[], cwd?: string}
function M.todo(opts)
  opts = vim.tbl_extend("force", {
    no_esc = true,
    multiline = true,
  }, opts or {})
  -- Pass the alternation to grep verbatim even when a caller supplies its own escaping option.
  opts.no_esc = true
  opts.search = Config.search_regex(opts.keywords)
  return Grep.grep(opts)
end

return M
