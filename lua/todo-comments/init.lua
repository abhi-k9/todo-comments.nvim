-- Public Lua API used by plugin managers and keymaps.
local config = require("todo-comments.config")
local jump = require("todo-comments.jump")

local M = {}

M.setup = config.setup

--- Reload the Lua modules and run setup with defaults (requires Plenary).
function M.reset()
  require("plenary.reload").reload_module("todo")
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
