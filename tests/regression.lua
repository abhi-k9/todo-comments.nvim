local api = vim.api
local config = require("todo-comments.config")
local highlight = require("todo-comments.highlight")
local todo = require("todo-comments")
local buf = api.nvim_get_current_buf()

-- The runner starts with -u NONE. Load the commands explicitly and wait for deferred setup.
vim.cmd("runtime plugin/todo.lua")
todo.setup({ highlight = { pattern = [[.*<(KEYWORDS)>]] } })
todo.setup({ highlight = { throttle = 5 } })
assert(vim.wait(1000, function()
  return config.loaded and config.options.highlight.throttle == 5
end))

-- Resolve linked theme colors and skip missing groups without creating them.
local util = require("todo-comments.util")
api.nvim_set_hl(0, "TodoTestColor", { fg = 0x123456 })
api.nvim_set_hl(0, "TodoTestLink", { link = "TodoTestColor" })
assert(util.get_hl("TodoTestLink").foreground == "#123456")
assert(util.get_hl("TodoTestMissing") == nil)
assert(vim.fn.hlexists("TodoTestMissing") == 0)

local function marks()
  return api.nvim_buf_get_extmarks(buf, config.ns, 0, -1, { details = true })
end

-- Make the whole line a keyword so a wide highlight has to clamp both extmark columns.
vim.cmd("syntax match Comment /^TODO.*/")
api.nvim_buf_set_lines(buf, 0, -1, false, { "", "local s = 'TODO'", "TODO" })
vim.cmd("redraw")
for _, style in ipairs({ "wide", "wide_bg", "wide_fg" }) do
  config.options.highlight.keyword = style
  highlight.highlight(buf, 0, 2)
  local first = marks()[1]
  assert(first and first[2] == 2 and first[3] == 0 and first[4].end_col == 4, style)
end
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next()
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 0 }), "jump skipped a comment or selected a string")

-- Re-enable without editing, then edit while disabled with a redraw pending.
for _ = 1, 2 do
  todo.disable()
  assert(#marks() == 0)
  todo.enable()
  assert(
    vim.wait(1000, function()
      return #marks() > 0
    end),
    "enable did not repaint"
  )
end
highlight.invalidate(buf, 0, -1)
todo.disable()
api.nvim_buf_set_lines(buf, 2, 3, false, { "TODO again" })
vim.wait(30)
assert(#marks() == 0 and next(highlight.state) == nil, "disabled highlighter processed an edit")
todo.enable()

-- Use the Lua parser bundled with Neovim to distinguish strings and comments.
vim.bo[buf].filetype = "lua"
api.nvim_buf_set_lines(buf, 0, -1, false, { "", "local s = 'TODO'", "-- TODO" })
vim.treesitter.start(buf, "lua")
vim.treesitter.get_parser(buf, "lua"):parse()
highlight.attach()
assert(not highlight.is_comment(buf, 1, 11) and highlight.is_comment(buf, 2, 3))
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next()
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 3 }))

-- Verify the Ex command and the direct Lua API at the picker boundary.
local picker_opts
package.loaded["fzf-lua.providers.grep"] = {
  grep = function(opts)
    picker_opts = opts
  end,
}
vim.cmd([[TodoFzfLua cwd=project\ with\ spaces keywords=FIXME,TODO]])
assert(picker_opts.cwd == "project with spaces")
assert(picker_opts.search == [[\b(FIXME|TODO):]])
require("todo-comments.fzf").todo({ keywords = { "WARN" } })
assert(picker_opts.search == [[\b(WARN):]])

local search = require("todo-comments.search")
-- Exercise the native asynchronous job without a plugin manager or picker.
if vim.fn.executable("rg") == 1 then
  local dir = vim.fn.tempname() .. " with spaces"
  local file = dir .. "/example.lua"
  assert(vim.fn.mkdir(dir) == 1)
  assert(vim.fn.writefile({ "-- FIXME: first", "-- TODO: second" }, file) == 0)
  local results
  search.search(function(items)
    results = items
  end, { cwd = dir, keywords = "FIXME" })
  local done = vim.wait(2000, function()
    return results ~= nil
  end)
  vim.fn.delete(file)
  vim.fn.delete(dir, "d")
  assert(done and #results == 1 and results[1].tag == "FIX" and results[1].message == "first")
end

-- The search callback may arrive after the user has switched windows.
local deliver
search.search = function(cb)
  deliver = cb
end
local owner = api.nvim_get_current_win()
search.setloclist({ open = false })
vim.cmd("vnew")
deliver({ { bufnr = buf, lnum = 3, col = 1, text = "TODO" } })
assert(#vim.fn.getloclist(owner) == 1 and #vim.fn.getloclist(0) == 0)

-- A reset must retire pending redraws and leave similarly named plugins loaded.
local other = {}
package.loaded["todo-other"] = other
todo.reset()
local fresh = require("todo-comments.config")
assert(vim.wait(1000, function()
  return fresh.loaded
end))
assert(fresh ~= config and not highlight.enabled and package.loaded["todo-other"] == other)
package.loaded["todo-other"] = nil
assert(vim.v.errmsg == "", vim.v.errmsg)
