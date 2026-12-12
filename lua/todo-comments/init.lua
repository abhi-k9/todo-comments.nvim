-- Public Lua API used by plugin managers and keymaps.
local config = require("todo-comments.config")
local jump = require("todo-comments.jump")

local M = {}

M.setup = config.setup

--- Stop the old highlighter and reload only this plugin's modules with defaults.
function M.reset()
  M.disable()
  -- Scheduled callbacks from a previous configuration must not reopen lists.
  local search = package.loaded["todo-comments.search"]
  if search then
    search.cancel_lists()
  end
  for name in pairs(package.loaded) do
    if type(name) == "string" and (name == "todo-comments" or vim.startswith(name, "todo-comments.")) then
      package.loaded[name] = nil
    end
  end
  require("todo-comments").setup()
end

--- Clear buffer highlights and signs. Commands and jump mappings remain available.
function M.disable()
  require("todo-comments.highlight").stop()
end

function M.enable()
  require("todo-comments.highlight").start()
end

M.jump_prev = jump.prev
M.jump_next = jump.next

return M
