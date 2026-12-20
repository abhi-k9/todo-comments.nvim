-- Control process completion while exercising the real scheduled exit callback.
-- These cases also run without ripgrep installed.
local api = vim.api
local config = require("todo-comments.config")
local search = require("todo-comments.search")
local util = require("todo-comments.util")
local command, system = config.options.search.command, vim.system
local warn, err, process = util.warn, util.error, search.process
local messages, parsed = {}, 0
local function notify(message)
  messages[#messages + 1] = message
end
util.warn, util.error = notify, notify
search.process = function(...)
  parsed = parsed + 1
  return process(...)
end

local latest
config.options.search.command = vim.v.progpath
vim.system = function(_, _, on_exit)
  local job = { closing = false }
  function job:is_closing()
    return self.closing
  end
  function job:kill(signal)
    assert(not self.closing and not self.signal)
    self.signal = signal
  end
  function job:finish(text, signal, code)
    self.closing = true
    on_exit({ stdout = text and "a:1:1:TODO: " .. text or "", code = code or 0, signal = signal or 0 })
  end
  latest = job
  return job
end

local owner = api.nvim_get_current_win()
local opts = { open = false, current_buffer_only = true }
search.setloclist(opts)
local owner_job = latest
search.setqflist(opts)
local old_qf = latest
vim.cmd("vnew")
search.setloclist(opts)
local old_loc = latest
search.setqflist(opts)
local new_qf = latest
assert(old_qf.signal == "sigterm" and not old_loc.signal and not owner_job.signal)

-- This job has exited, but Neovim hasn't run its scheduled callback yet.
old_loc:finish("queued")
search.setloclist(opts)
assert(not old_loc.signal and not owner_job.signal and not new_qf.signal)
latest:finish("current")
new_qf:finish("quickfix")
old_qf:finish("stale", 15)
owner_job:finish("other")
local function flush()
  local flushed = false
  vim.schedule(function()
    flushed = true
  end)
  assert(vim.wait(1000, function()
    return flushed
  end))
end
flush()
assert(vim.fn.getqflist()[1].text == "TODO: quickfix")
assert(vim.fn.getloclist(0)[1].text == "TODO: current")
assert(vim.fn.getloclist(owner)[1].text == "TODO: other")
assert(#messages == 0 and parsed == 3)

-- Resetting list jobs leaves standalone searches, such as Trouble's, alone.
local standalone
local cancel = search.search(function(items)
  standalone = items[1].message
end, opts)
local direct = latest
search.setloclist(opts)
local location = latest
search.setqflist(opts)
search.cancel_lists()
assert(location.signal == "sigterm" and latest.signal == "sigterm" and not direct.signal)
direct:finish("standalone")
flush()
cancel()
assert(standalone == "standalone" and not direct.signal)

-- A process that failed completely must not push an empty list over useful
-- results. A partial failure still delivers matches, and code 1 means no hits.
local fields = { id = 0, nr = 0, changedtick = 0, items = 0 }
local qf, loc = vim.fn.getqflist(fields), vim.fn.getloclist(0, fields)
search.setqflist(opts)
latest:finish(nil, 0, 2)
search.setloclist(opts)
latest:finish(nil, 15)
flush()
assert(#messages == 2)
assert(vim.deep_equal(qf, vim.fn.getqflist(fields)))
assert(vim.deep_equal(loc, vim.fn.getloclist(0, fields)))
search.setqflist(opts)
latest:finish("partial", 0, 2)
search.setloclist(opts)
latest:finish(nil, 0, 1)
flush()
assert(#messages == 4 and vim.fn.getqflist()[1].text == "TODO: partial")
assert(#vim.fn.getloclist(0) == 0 and vim.fn.getloclist(0, fields).id ~= loc.id)
messages = {}

-- A missing replacement command cancels the queued job without reserving
-- a new history entry or changing the user's current list.
local before = vim.fn.getqflist({ id = 0, changedtick = 0, items = 0 })
search.setqflist(opts)
latest:finish("queued")
config.options.search.command = vim.fn.tempname() .. "/missing-rg"
search.setqflist(opts)
flush()
assert(#messages == 1 and messages[1]:find("was not found", 1, true))
assert(vim.deep_equal(before, vim.fn.getqflist({ id = 0, changedtick = 0, items = 0 })))

-- A failed spawn must not leave a stale cancellation handle.
config.options.search.command = vim.v.progpath
vim.system = function()
  error("spawn failed")
end
search.setqflist(opts)
search.cancel_lists()
assert(#messages == 2 and messages[2]:find("spawn failed", 1, true))
config.options.search.command, vim.system = command, system
util.warn, util.error, search.process = warn, err, process
vim.cmd("close!")
