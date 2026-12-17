-- Run real ripgrep, but hold its output until after the user's next action.
-- A scheduled sentinel observes completion even when the callback does nothing.
local api, fn = vim.api, vim.fn
local search = require("todo-comments.search")
local dir = fn.tempname()
local file = dir .. "/sample.lua"
local line = "-- λ TODO: first FIXME: later"
fn.mkdir(dir)
fn.writefile({ line }, file)
vim.cmd("tabnew")
local owner = api.nvim_get_current_win()

local function delay(start)
  local system, job, deliver = vim.system
  vim.system = function(args, opts, on_exit)
    job, deliver = system(args, opts), on_exit
    return job
  end
  local ok, err = pcall(start)
  vim.system = system
  assert(ok, err)
  local result = job:wait(5000)
  assert(result.code == 0, result.stderr)
  return function()
    deliver(result)
    local done = false
    vim.schedule(function()
      done = true
    end)
    assert(vim.wait(1000, function()
      return done
    end))
  end
end

local function focus()
  return { api.nvim_get_current_tabpage(), api.nvim_get_current_win(), api.nvim_list_wins() }
end

for _, loc in ipairs({ false, true }) do
  local command = loc and "TodoLocList" or "TodoQuickFix"
  local older = loc and "lolder" or "colder"
  local function get(what)
    return loc and fn.getloclist(owner, what) or fn.getqflist(what)
  end
  local function put(action, title)
    local opts = { title = title, items = { { text = title } } }
    if loc then
      fn.setloclist(owner, {}, action, opts)
    else
      fn.setqflist({}, action, opts)
    end
  end
  local function start()
    return delay(function()
      vim.cmd(command .. " cwd=" .. fn.fnameescape(dir) .. " keywords=FIXME")
    end)
  end
  local function history()
    local lists = { get({ id = 0 }) }
    for i = 1, get({ nr = "$" }).nr do
      lists[#lists + 1] = get({ nr = i, id = 0, title = 0, changedtick = 0, items = 0 })
    end
    return lists
  end
  local function unchanged(finish)
    local before, windows = history(), focus()
    finish()
    assert(vim.deep_equal(before, history()), command .. " changed another list")
    assert(vim.deep_equal(windows, focus()), command .. " changed the layout")
  end

  put("f")
  local finish = start()
  vim.cmd("tabnew")
  local windows = focus()
  finish()
  assert(vim.deep_equal(windows, focus()), command .. " opened after a tab switch")
  local item = get({ items = 0 }).items[1]
  assert(api.nvim_buf_get_name(item.bufnr) == file and item.text == "FIXME: later")
  assert(item.col == line:find("FIXME", 1, true))
  if loc then
    assert(#fn.getloclist(0) == 0)
  end
  vim.cmd("tabclose")

  finish = start()
  vim.cmd("vnew")
  windows = focus()
  finish()
  assert(vim.deep_equal(windows, focus()) and get({ size = 0 }).size == 1)
  vim.cmd("close")

  -- No placeholder at launch. Even a background search must respect a
  -- competing writer that created the first list, or edited it in place.
  put("f")
  finish = start()
  assert(get({ id = 0 }).id == 0)
  put(" ", "Compiler")
  unchanged(finish)
  for _, action in ipairs({ "r", "a", " " }) do
    finish = delay(function()
      search.setlist({ cwd = dir, open = false }, loc)
    end)
    put(action, "Compiler")
    unchanged(finish)
  end

  finish = start()
  vim.cmd("silent " .. older)
  unchanged(finish)
  finish = start()
  put(" ", "Build")
  vim.cmd("silent " .. older)
  unchanged(finish)

  -- Starting from an older entry must preserve the forward history.
  local last = get({ nr = "$", id = 0 })
  finish = delay(function()
    vim.cmd(command .. " cwd=" .. fn.fnameescape(dir) .. " open=false")
  end)
  windows = focus()
  finish()
  assert(vim.deep_equal(windows, focus()))
  assert(get({ nr = 0 }).nr == last.nr + 1 and get({ nr = last.nr, id = 0 }).id == last.id)
  assert(get({ items = 0 }).items[1].text == "TODO: first FIXME: later")

  -- Closing the list from the original window should keep it closed.
  vim.cmd(loc and "lopen" or "copen")
  api.nvim_set_current_win(owner)
  finish = start()
  vim.cmd(loc and "lclose" or "cclose")
  windows = focus()
  finish()
  assert(vim.deep_equal(windows, focus()) and get({ items = 0 }).items[1].text == "FIXME: later")

  -- Switching buffers in place keeps the snapshot useful. Wiping its
  -- target, on the other hand, must not publish a spurious empty list.
  local scratch = api.nvim_create_buf(true, false)
  api.nvim_buf_set_lines(scratch, 0, -1, false, { "-- TODO: draft" })
  local function snapshot()
    api.nvim_set_current_buf(scratch)
    return delay(function()
      vim.cmd(command .. " current_buffer_only=true")
    end)
  end
  finish = snapshot()
  vim.cmd("hide enew")
  windows = focus()
  finish()
  assert(vim.deep_equal(windows, focus()) and get({ items = 0 }).items[1].bufnr == scratch)
  finish = snapshot()
  vim.cmd("hide enew")
  api.nvim_buf_delete(scratch, { force = true })
  unchanged(finish)

  finish = start()
  put("f")
  unchanged(finish)
end

-- A location-list view and its file window share a destination. Releasing
-- the earlier callback first must leave the newer request in charge.
fn.setloclist(owner, { { text = "initial" } })
vim.cmd("lopen")
local first = delay(function()
  search.setloclist({ cwd = dir, open = false, keywords = "TODO" })
end)
api.nvim_set_current_win(owner)
local second = delay(function()
  search.setloclist({ cwd = dir, open = false, keywords = "FIXME" })
end)
first()
second()
assert(fn.getloclist(owner)[1].text == "FIXME: later")
vim.cmd("lclose")

vim.cmd("vnew")
local closed = delay(function()
  search.setloclist({ cwd = dir })
end)
local global = delay(function()
  search.setqflist({ cwd = dir })
end)
vim.cmd("close")
local windows = focus()
closed()
global()
assert(fn.getqflist()[1].text == "TODO: first FIXME: later")
assert(vim.deep_equal(windows, focus()) and fn.getloclist(owner)[1].text == "FIXME: later")

vim.cmd("tabclose!")
fn.setqflist({}, "f")
fn.delete(dir, "rf")
