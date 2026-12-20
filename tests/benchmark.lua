-- Run manually from the checkout with nvim -u NONE -i NONE -n -l tests/benchmark.lua.
-- Report timings without turning machine-dependent numbers into CI assertions.
vim.opt.rtp:prepend(".")
local api = vim.api
local config = require("todo-comments.config")
local highlight = require("todo-comments.highlight")
local todo = require("todo-comments")
local buf = api.nvim_get_current_buf()

local function measure(label, run)
  local samples = {}
  for i = 1, 5 do
    collectgarbage()
    local start = vim.uv.hrtime()
    run()
    samples[i] = (vim.uv.hrtime() - start) / 1e6
  end
  table.sort(samples)
  print(("%s (median of 5) %.2f ms"):format(label, samples[3]))
end

todo.setup({ highlight = { comments_only = false, throttle = 10000, multiline = false } })
-- Older checkouts schedule setup on the next event loop turn.
assert(vim.wait(1000, function()
  return config.loaded
end))

-- Compare a cheap rejection with lines that need the full keyword pattern.
local lines = {}
for _, expr in ipairs({ "get_value", "object:get_value" }) do
  for i = 1, 19999 do
    lines[i] = "local value = " .. expr .. "(" .. i .. ") -- ordinary text"
  end
  lines[20000] = "-- TODO: found"
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  measure("Jump across 20,000 lines containing " .. expr, function()
    api.nvim_win_set_cursor(0, { 1, 0 })
    todo.jump_next()
    assert(api.nvim_win_get_cursor(0)[1] == #lines)
  end)
end

lines = {}
for i = 1, 5000 do
  lines[i] = "TODO: " .. i
end
api.nvim_buf_set_lines(buf, 0, -1, false, lines)
highlight.highlight(buf, 0, #lines - 1)
measure("20 single-row redraws among 5,000 signs", function()
  for row = 1, 20 do
    highlight.highlight(buf, row, row)
  end
end)
assert(#vim.fn.sign_getplaced(buf, { group = "todo-signs" })[1].signs == #lines)

-- A project can have hundreds of visited buffers and only one visible window.
for _ = 1, 500 do
  api.nvim_set_current_buf(api.nvim_create_buf(true, false))
  highlight.attach()
end
api.nvim_set_current_buf(buf)
vim.cmd("redraw")
highlight._update()
assert(vim.tbl_count(highlight.state) >= 501)
measure("100 redraw checks with 500 hidden buffers", function()
  for _ = 1, 100 do
    highlight._update()
  end
end)
todo.disable()
