-- Exercise the complete grep -> list -> file path. A truncated entry may
-- successfully open a different file, so check both the name and the contents.
local api = vim.api
local config = require("todo-comments.config")
local search = require("todo-comments.search")
local util = require("todo-comments.util")
local dir = vim.fn.tempname()
local elsewhere = vim.fn.tempname()
local names = { "control.lua", "a/same.lua", "b/same.lua", "λ $HOME % # [x].lua" }
if vim.fn.has("win32") == 0 then
  vim.list_extend(names, { "a:12:34:b.lua", "first\nsecond.lua", "cr\r\nlf.lua", "tab\t[x].lua" })
end

local expected = {}
for i, name in ipairs(names) do
  local path = dir .. "/" .. name
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local tag = i % 2 == 0 and "FIXME" or "TODO"
  local prefix = "-- " .. ("λ"):rep(i == 1 and 4096 or i) .. " "
  local line = prefix .. tag .. ": entry " .. i .. " at 10:20:30: UTC TODO: later"
  assert(vim.fn.writefile({ line }, path) == 0)
  expected[assert(vim.uv.fs_realpath(path))] = { line = line, col = #prefix + 1, tag = tag }
end
vim.fn.mkdir(elsewhere)
vim.fn.writefile({ "wrong file" }, elsewhere .. "/second.lua")
vim.cmd("tabnew")
local owner = api.nvim_get_current_win()
vim.cmd("vnew")
local other = api.nvim_get_current_win()
api.nvim_set_current_win(owner)
vim.cmd.tcd({ args = { dir } })
local function check(items, command)
  assert(#items == #names, ("got %d results, expected %d"):format(#items, #names))
  local seen = {}
  for i, item in ipairs(items) do
    vim.cmd("silent " .. command .. " " .. i)
    local path = api.nvim_buf_get_name(0)
    local key = vim.uv.fs_realpath(path)
    local target = expected[key]
    assert(target and not seen[key], vim.inspect(path))
    seen[key] = true
    assert(item.lnum == 1 and item.col == target.col and item.bufnr == api.nvim_get_current_buf())
    assert(api.nvim_get_current_line() == target.line)
    assert(api.nvim_win_get_cursor(0)[2] == target.col - 1)
    assert(item.text == target.line:sub(target.col))
  end
end

-- Switch both directory and window before any scheduled callback can run.
vim.fn.setqflist({}, "f")
vim.fn.setloclist(owner, {}, "f")
for _ = 1, 5 do
  search.setqflist({ open = false, keywords = "FIXME" })
end
search.setqflist({ open = false })
search.setloclist({ open = false })
vim.cmd.tcd({ args = { elsewhere } })
api.nvim_set_current_win(other)
assert(vim.wait(5000, function()
  return #vim.fn.getloclist(owner) > 0 and #vim.fn.getqflist() > 0
end))
assert(api.nvim_get_current_win() == other and #vim.fn.getloclist(other) == 0)
check(vim.fn.getqflist(), "cc")
api.nvim_set_current_win(owner)
check(vim.fn.getloclist(owner), "ll")

-- A custom argument list and an absolute executable path keep the same
-- binary framing, alias filter and original options across invocations.
local original = config.options.search
local opts = vim.deepcopy(original)
config.options.search = opts
opts.command = vim.fn.exepath("rg")
vim.list_extend(opts.args, { "--glob", "same.lua" })
local saved = vim.deepcopy(opts)
local matches
search.search(function(items)
  matches = items
end, { cwd = dir, keywords = "FIXME" })
assert(vim.wait(5000, function()
  return matches ~= nil
end))
assert(#matches == 1 and matches[1].tag == "FIX" and matches[1].text:find("entry 2", 1, true))
assert(vim.deep_equal(opts, saved))

-- Missing commands and partial failures have different outcomes. A custom
-- executable must receive its own arguments untouched, with no rg flags.
local errors, report = {}, util.error
util.error = function(message)
  errors[#errors + 1] = message
end
opts.command = dir .. "/absent"
assert(search.search(function()
  error("missing command delivered results")
end) == nil)
assert(#errors == 1 and errors[1]:find("was not found", 1, true))
local script = elsewhere .. "/custom.lua"
vim.fn.writefile({
  'assert(arg[1] == "custom flag" and arg[2]:find("TODO", 1, true))',
  'io.stdout:write("bad record\\ncustom.lua:3:4:-- TODO: 10:20:30: UTC\\n")',
  'io.stderr:write("partial failure")',
  "os.exit(2)",
}, script)
opts.command = vim.v.progpath
opts.args = { "-u", "NONE", "-i", "NONE", "-n", "--headless", "-l", script, "custom flag" }
matches = nil
search.search(function(items)
  matches = items
end, { cwd = dir })
assert(vim.wait(5000, function()
  return matches ~= nil
end))
assert(#errors == 2 and errors[2]:find("partial failure", 1, true), vim.inspect(errors))
assert(#matches == 1 and matches[1].filename == "custom.lua" and matches[1].message == "10:20:30: UTC")
config.options.search, util.error = original, report
vim.cmd("tabclose!")
vim.fn.delete(dir, "rf")
vim.fn.delete(elsewhere, "rf")
