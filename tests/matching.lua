-- Exercise the default pattern after reset, independently of optional tools.
local api = vim.api
local config = require("todo-comments.config")
local highlight = require("todo-comments.highlight")
local search = require("todo-comments.search")
local todo = require("todo-comments")

vim.cmd("enew!")
local buf = api.nvim_get_current_buf()
local line = "local TODO = 'λ' -- TODO: keep"
local col = assert(line:find("TODO:", 1, true))
api.nvim_buf_set_lines(buf, 0, -1, false, { "", line, "-- FIXME: next", "-- NOTE: last" })
vim.bo[buf].filetype = "lua"
vim.treesitter.start(buf, "lua")
vim.treesitter.get_parser(buf, "lua"):parse()
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next()
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, col - 1 }))
assert(highlight.match("let TODO = 1") == nil)
assert(highlight.match("TODO: first TODO: last") == 13)

local function marks()
  return api.nvim_buf_get_extmarks(buf, config.ns, 0, -1, {})
end
local function signs()
  return vim.fn.sign_getplaced(buf, { group = "todo-signs" })[1].signs
end
highlight.highlight(buf, 0, 3)
assert(marks()[1][3] == col - 2) -- the wide style includes the preceding space
local before = signs()
assert(#before == 3)
api.nvim_buf_set_text(buf, 2, 3, 2, 8, { "ordinary" })
highlight.highlight(buf, 2, 2)
assert(vim.deep_equal(signs(), { before[1], before[3] }))

-- A syntax lookup for a continuation can invalidate this very row. Even
-- an unmatched line must stay dirty when its old text has been replaced.
api.nvim_buf_set_lines(buf, 0, -1, false, { "-- TODO: parent", "-- ordinary" })
local is_comment = highlight.is_comment
highlight.is_comment = function(_, row)
  if row == 1 then
    api.nvim_buf_set_lines(buf, 1, 2, false, { "-- FIXME: new" })
    return false
  end
  return true
end
highlight.highlight(buf, 0, 1)
highlight.is_comment = is_comment
assert(not highlight.state[buf].valid[1], "marked the replaced row clean")
-- Query the new text immediately, before the next screen redraw.
highlight.highlight(buf, 0, 1)
assert(#signs() == 2)

-- A jump immediately after an edit must skip the new string literal.
api.nvim_buf_set_lines(buf, 0, -1, false, { "", "local x = 'TODO: string'", "-- FIXME: jump" })
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next()
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 3, 3 }))
api.nvim_buf_set_lines(buf, 0, -1, false, { "-- TODO: first", "-- FIXME: second" })

-- Entering an excluded filetype clears both namespaces. An edit while
-- excluded must not prevent reattachment when the filetype changes back.
todo.setup({ highlight = { throttle = 5, exclude = { "text" }, comments_only = false } })
assert(vim.wait(1000, function()
  return config.options.highlight.throttle == 5 and #signs() == 2
end))
vim.bo[buf].filetype = "text"
assert(#marks() == 0 and #signs() == 0)
api.nvim_buf_set_lines(buf, 0, -1, false, { "TODO: changed" })
assert(not highlight.state[buf])
vim.bo[buf].filetype = "lua"
assert(vim.wait(1000, function()
  return #marks() > 0 and #signs() == 1
end))

-- Grep supplies a byte column, even for long lines and non-ASCII prefixes.
local long = ("λ"):rep(210) .. " "
local items = search.process({
  "a:1:1:TODO: first FIX: second",
  "a:2:" .. (#long + 1) .. ":" .. long .. "FIXME: long",
  "a:3:1:NOTE without colon",
})
assert(#items == 3 and items[1].tag == "TODO" and items[1].message == "first FIX: second")
assert(items[2].tag == "FIX" and items[2].end_col == #long + 6 and items[2].message == "long")
assert(items[3].message == "without colon")
assert(not highlight.match(long .. "FIXME: long"))

-- Drive and UNC prefixes are part of the filename. Malformed numeric
-- fields must not consume the next result, even without a final newline.
local raw = table.concat({
  [[C:\a:12:34:b.lua]] .. "\0" .. "1:1:TODO: 10:20:30: UTC\r\n",
  "bad\0no coordinates\n",
  "bad\0" .. "0:0:TODO: invalid\n",
  [[\\server\share\c.lua]] .. "\0" .. "2:4:-- FIXME: second",
})
local parsed = search.process(raw)
assert(#parsed == 2 and parsed[1].filename == [[C:\a:12:34:b.lua]] and parsed[1].line == "TODO: 10:20:30: UTC")
assert(parsed[2].filename == [[\\server\share\c.lua]] and parsed[2].lnum == 2 and parsed[2].col == 4)

-- An explicit keyword takes precedence over an alias with the same spelling.
-- Alias punctuation is literal, including characters special to Vim or Lua.
todo.setup({ keywords = { BUG = { icon = "B", alt = { "C++", "Q%", "CHECK?" } } } })
assert(config.keywords.BUG == "BUG")
for _, spelling in ipairs({ "C++", "Q%", "CHECK?" }) do
  local start, finish, kw = highlight.match("-- " .. spelling .. ": yes")
  assert(start == 4 and finish == 4 + #spelling and kw == spelling)
end
assert(not highlight.match("CHECK: no"))
assert(config.search_regex({ "C++" }) == [[\b(C\+\+):]])
assert(config.search_regex({ "Q%" }) == [[\b(Q%):]])

-- A custom first capture can include a prefix around the keyword.
todo.setup({ highlight = { pattern = { [[.*\@(KEYWORDS)\s*:]], [[.*(#(KEYWORDS))\s*:]] } } })
assert(#config.hl_regex == 2)
assert(highlight.match("TODO @TODO: later") == 7)
local start, finish, kw = highlight.match(" #FIXME: nested")
assert(start == 2 and finish == 8 and kw == "FIXME")

-- The first capture is the span. A nested prefix group must not be used as
-- the keyword, and a repeated span in a string must not steal the jump.
todo.setup({ highlight = { pattern = [[.*((#|\@)(KEYWORDS))\s*:]], comments_only = true } })
assert(config.options.highlight.comments_only)
local repeated = "local s = 'λ #FIXME: skip' -- #FIXME: selected"
local expected = assert(repeated:find("#FIXME: selected", 1, true))
start, finish, kw = highlight.match(repeated)
assert(start == expected and finish == expected + 6 and kw == "FIXME")
api.nvim_buf_set_lines(buf, 0, -1, false, { "", repeated })
vim.treesitter.start(buf, "lua")
vim.treesitter.get_parser(buf, "lua"):parse()
api.nvim_win_set_cursor(0, { 1, 0 })
todo.jump_next({ keywords = { "FIXME" } })
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 2, expected - 1 }))
highlight.highlight(buf, 0, 1)
assert(marks()[1][3] == expected - 2 and signs()[1].name == "todo-sign-FIX")
local prefixed_item = search.process({ "a:1:4:-- #FIXME: target @TODO: later" })[1]
assert(
  prefixed_item.tag == "FIX" and prefixed_item.end_col == 10 and prefixed_item.text == "#FIXME: target @TODO: later"
)

-- Escapes, non-capturing groups and character classes can contain opening
-- parentheses before the first capture. Explicit match boundaries may follow it.
local prefixed = "λ (#FIXME earlier -- (#FIXME: chosen"
for _, pattern in ipairs({
  [[.*\((#(FIXME))\s*:]],
  [[.*[()](#(FIXME))\s*:]],
  [[.*%(\(|\))(#(FIXME))\s*:]],
  [[.*\zs(#(FIXME))\ze\s*:]],
  [[.*(#(FIXME))\s*:\zs.*]],
}) do
  assert(highlight.match(prefixed, pattern) == prefixed:find("#FIXME:", 1, true), pattern)
end
assert(highlight.match("#TODO: first #TODO: last", [[(#(TODO))\s*:]]) == 1)
assert(select(3, highlight.match("FIXME: message", [[(FIXME):\s*(.*)]])) == "FIXME")

todo.setup({ merge_keywords = false, keywords = { CUSTOM = { icon = "C" } } })
todo.setup({ search = { wrap = true } })
assert(config.options.search.wrap)
assert(vim.deep_equal(config.keywords, { CUSTOM = "CUSTOM" }))
todo.setup({ merge_keywords = true })
assert(config.keywords.TODO and config.keywords.CUSTOM)
todo.disable()
