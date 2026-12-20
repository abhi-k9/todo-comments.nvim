-- Public Lua API used by plugin managers and keymaps.
local config = require("todo-comments.config")
local jump = require("todo-comments.jump")

local M = {}

M.setup = config.setup

--- Restore defaults without orphaning picker references or buffer observers.
function M.reset()
  M.disable()
  -- Scheduled callbacks from a previous configuration must not reopen lists.
  local search = package.loaded["todo-comments.search"]
  if search then
    search.cancel_lists()
  end
  config.reset()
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
