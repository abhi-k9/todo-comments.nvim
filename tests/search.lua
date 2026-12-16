-- Integration checks with the configured ripgrep arguments and no extra plugins.
local api = vim.api
local config = require("todo-comments.config")
local search = require("todo-comments.search")
local dir = vim.fn.tempname() .. " todo project"
local file = dir .. "/notes.txt"
local original_args = vim.deepcopy(config.options.search.args)
vim.fn.mkdir(dir)
vim.fn.writefile({ "TODO: recorded at 10:20:30: UTC", "FIXME: second", "HACK: third" }, file)

local function results(opts)
  local items
  search.search(function(matches)
    assert(not vim.in_fast_event())
    items = matches
  end, opts)
  assert(
    vim.wait(3000, function()
      return items ~= nil
    end),
    "search timed out"
  )
  return items
end

local items = results({ cwd = dir, keywords = "TODO,FIXME" })
assert(#items == 2 and items[1].filename == file and items[1].lnum == 1)
assert(items[1].text == "TODO: recorded at 10:20:30: UTC")
assert(items[2].tag == "FIX" and items[2].col == 1 and items[2].message == "second")
assert(#results({ cwd = dir, keywords = "NOTE", disable_not_found_warnings = true }) == 0)

-- Search a modified, unnamed buffer, then change windows before the callback.
vim.cmd("new")
local owner = api.nvim_get_current_win()
local buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, { "NOTE: unrelated", "  FIXME: unsaved" })
vim.cmd("TodoLocList current_buffer_only=true keywords=FIXME")
api.nvim_buf_set_lines(buf, 1, 2, false, { "NOTE: edit after the search started" })
vim.cmd("wincmd p")
local other = api.nvim_get_current_win()
assert(
  vim.wait(3000, function()
    return #vim.fn.getloclist(owner) == 1
  end),
  "location list did not fill"
)
local item = vim.fn.getloclist(owner)[1]
assert(item.bufnr == buf and item.lnum == 2 and item.col == 3 and item.text == "FIXME: unsaved")
assert(api.nvim_get_current_win() == other)
api.nvim_set_current_win(owner)
vim.cmd("lclose")
vim.cmd("close!")

vim.cmd("TodoQuickFix current_buffer_only=false cwd=" .. vim.fn.fnameescape(dir) .. " keywords=HACK")
assert(
  vim.wait(3000, function()
    return #vim.fn.getqflist() == 1
  end),
  "quickfix list did not fill"
)
assert(vim.fn.getqflist()[1].text == "HACK: third")
vim.cmd("cclose")
vim.fn.writefile({ "TODO: first FIXME: second", ("λ"):rep(210) .. " TODO: long" }, file)
items = results({ cwd = dir, keywords = "TODO" })
assert(#items == 2 and items[1].tag == "TODO" and items[1].text == "TODO: first FIXME: second")
assert(items[2].col == 422 and items[2].message == "long")
items = results({ cwd = dir, keywords = "FIXME" })
assert(#items == 1 and items[1].tag == "FIX" and items[1].col == 13 and items[1].end_col == 18)

vim.fn.writefile({ "fixMe: mixed", "FIX: separate", "fIxMe: second" }, file)
assert(#results({ cwd = dir, keywords = "FIXME", disable_not_found_warnings = true }) == 0)
require("todo-comments").setup({ highlight = { case_sensitive = false } })
assert(vim.wait(1000, function()
  return not config.options.highlight.case_sensitive
end))
items = results({ cwd = dir, keywords = "FixMe" })
assert(#items == 2 and items[1].tag == "FIX" and items[1].text == "fixMe: mixed" and items[2].lnum == 3)
require("todo-comments").setup({ highlight = { case_sensitive = true } })
assert(vim.wait(1000, function()
  return config.options.highlight.case_sensitive
end))
require("todo-comments").setup({ keywords = { TODO = { alt = { "C++", "CHECK?" } } } })
assert(vim.wait(1000, function()
  return config.keywords["C++"] == "TODO"
end))
vim.fn.writefile({ "C++: first", "CHECK?: second", "CHECK: ignore" }, file)
local filter = { "C++", "CHECK?" }
items = results({ cwd = dir, keywords = filter })
assert(#items == 2 and items[1].tag == "TODO" and items[2].message == "second")
assert(vim.deep_equal(filter, { "C++", "CHECK?" }))
assert(vim.deep_equal(config.options.search.args, original_args))
vim.fn.delete(dir, "rf")
