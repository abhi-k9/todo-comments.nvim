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
api.nvim_buf_set_lines(buf, 3, 3, false, { "—TODO→" })
vim.cmd("syntax match Comment /^—TODO.*/")
highlight.highlight(buf, 3, 3)
local wide = api.nvim_buf_get_extmarks(buf, config.ns, { 3, 0 }, { 3, -1 }, { details = true })[1]
assert(wide[3] == 0 and wide[4].end_col == #"—TODO→")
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

if vim.fn.executable("rg") == 1 then
  dofile("tests/search.lua")
end

-- The search callback may arrive after the user has switched windows.
local search = require("todo-comments.search")
local deliver
search.search = function(cb)
  deliver = cb
end
local owner = api.nvim_get_current_win()
search.setloclist({ open = false })
vim.cmd("vnew")
deliver({ { bufnr = buf, lnum = 3, col = 1, text = "TODO" } })
assert(#vim.fn.getloclist(owner) == 1 and #vim.fn.getloclist(0) == 0)

-- A late result must not replace a newer list, even after the newer search
-- has completed. The two windows and quickfix each have independent requests.
search.setqflist({ open = false })
local old_qf = deliver
search.setloclist({ open = false })
local old_loc = deliver
search.setqflist({ open = false })
local new_qf = deliver
search.setloclist({ open = false })
local new_loc = deliver
api.nvim_win_call(owner, function()
  search.setloclist({ open = false })
end)
local function result(text)
  return { { bufnr = buf, lnum = 3, col = 1, text = text } }
end
new_qf(result("quickfix"))
old_qf(result("stale"))
new_loc(result("current"))
old_loc(result("stale"))
deliver(result("other"))
assert(vim.fn.getqflist()[1].text == "quickfix")
assert(vim.fn.getloclist(0)[1].text == "current")
assert(vim.fn.getloclist(owner)[1].text == "other")

-- A closed fold should cost one row. Opening it in another split must paint newly
-- exposed comments even when the cursor and the window's top line stay put.
todo.disable()
local folded = api.nvim_get_current_buf()
local lines = {}
for i = 1, 1000 do
  lines[i] = "ordinary text"
end
lines[2], lines[3] = "TODO: header", "  continuation"
lines[4], lines[1000] = "TODO: hidden", "TODO: after"
api.nvim_buf_set_lines(folded, 0, -1, false, lines)
vim.cmd("syntax match Comment /^TODO.*/")
vim.cmd("syntax match Comment /^  continuation/")
vim.cmd("2,999fold")
vim.cmd("normal! gg")
vim.cmd("redraw!")
todo.enable()
highlight._update()
local valid = highlight.state[folded].valid
assert(valid[0] and valid[1] and valid[999] and vim.tbl_count(valid) == 3)
vim.cmd("split")
vim.cmd("redraw!")
vim.wait(30)
vim.cmd("2foldopen")
vim.cmd("redraw")
vim.cmd("wincmd p")
assert(vim.fn.foldclosed(3) == 2)
assert(
  vim.wait(1000, function()
    return #api.nvim_buf_get_extmarks(folded, config.ns, { 3, 0 }, { 3, -1 }, {}) > 0
  end),
  "unfolding did not highlight the newly visible comment"
)
assert(not valid[500])
assert(#api.nvim_buf_get_extmarks(folded, config.ns, { 2, 0 }, { 2, -1 }, {}) > 0, "missing continuation")

-- Shorten a row after reading the snapshot but before painting its first extmark.
vim.cmd("syntax match Comment /^T$/")
local match = highlight.match
highlight.match = function(line)
  highlight.match = match
  api.nvim_buf_set_lines(folded, 1, 2, false, { "T" })
  return match(line)
end
highlight.highlight(folded, 1, 1)
assert(not valid[1])
assert(vim.wait(1000, function()
  return valid[1]
end))
assert(#api.nvim_buf_get_extmarks(folded, config.ns, { 1, 0 }, { 1, -1 }, {}) == 0)

-- Text and signs can be disabled independently. A per-keyword sign can still
-- opt in, and a filetype override applies to both rendering and jumps.
vim.cmd("new")
local note = api.nvim_get_current_buf()
api.nvim_buf_set_lines(note, 0, -1, false, { "Header", "TODO: in prose", "NOTE: no sign" })
vim.bo[note].filetype = "markdown"
todo.setup({
  signs = false,
  keywords = { TODO = { signs = true } },
  highlight = { enable = false, comments_only_ft_override = { markdown = false } },
})
local function signs()
  return vim.fn.sign_getplaced(note, { group = "todo-signs" })[1].signs
end
assert(vim.wait(1000, function()
  return #signs() == 1
end))
assert(signs()[1].lnum == 2 and #api.nvim_buf_get_extmarks(note, config.ns, 0, -1, {}) == 0)
vim.bo[note].filetype = "text"
assert(vim.wait(1000, function()
  return #signs() == 0
end))
todo.setup({ keywords = { TODO = { signs = false } } })
assert(vim.wait(1000, function()
  return not highlight.enabled
end))
vim.bo[note].filetype = "markdown"
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next()
assert(api.nvim_win_get_cursor(0)[1] == 2 and next(highlight.state) == nil)

-- Wrap across batch boundaries, using the configured spelling of an alias.
assert(highlight.match("fIxMe: default") == nil)
todo.setup({ highlight = { case_sensitive = false }, search = { wrap = true } })
assert(vim.wait(1000, function()
  return config.options.search.wrap
end))
local long = {}
for i = 1, 300 do
  long[i] = ""
end
long[1], long[129], long[300] = "fIxMe: first", "FIX: canonical", "  fixme: last"
api.nvim_buf_set_lines(note, 0, -1, false, long)
local filter = { keywords = { "fixMe" } }
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next(filter)
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 300, 2 }))
todo.jump_next(filter)
assert(api.nvim_win_get_cursor(0)[1] == 1)
todo.jump_prev(filter)
assert(api.nvim_win_get_cursor(0)[1] == 300)
todo.jump_prev(filter)
assert(api.nvim_win_get_cursor(0)[1] == 1)
assert(vim.deep_equal(filter, { keywords = { "fixMe" } }))
local warn = util.warn
local warned = false
util.warn = function()
  warned = true
end
todo.jump_prev({ wrap = false })
assert(warned and api.nvim_win_get_cursor(0)[1] == 1)
util.warn = warn
vim.cmd("TodoFzfLua keywords=FIXME")
assert(picker_opts.search == [[(?i)\b(FIXME):]])

-- Reset only this plugin, leaving unrelated modules and their state alone.
local other = {}
package.loaded["todo-comments-extra"] = other
package.loaded["todo-other"] = other
todo.reset()
local fresh = require("todo-comments.config")
assert(vim.wait(1000, function()
  return fresh.loaded
end))
assert(fresh ~= config and fresh.options.highlight.throttle == 200)
assert(not highlight.enabled and highlight.timer == nil)
assert(package.loaded["todo-comments-extra"] == other and package.loaded["todo-other"] == other)
package.loaded["todo-comments-extra"] = nil
package.loaded["todo-other"] = nil
dofile("tests/matching.lua")
assert(vim.v.errmsg == "", vim.v.errmsg)
