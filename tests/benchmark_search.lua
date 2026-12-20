-- Run from the plugin root with a separate checkout of the old revision.
-- Each sample gets a fresh Neovim process. Both revisions read the same files.
local fn, uv = vim.fn, vim.uv
local function elapsed(start)
  return (uv.hrtime() - start) / 1e6
end

-- Keep process capture and parsed items local so neither is retained while
-- measuring the independent end-to-end command and resident memory.
local function decode(dir, count, config, search)
  local args = { "rg" }
  local nul = config.is_ripgrep and config.is_ripgrep()
  if nul then
    table.insert(args, "--null")
  end
  vim.list_extend(args, config.options.search.args)
  vim.list_extend(args, { config.search_regex(), fn.fnamemodify(dir, ":p") })
  local start = uv.hrtime()
  local result = vim.system(args, { text = not nul }):wait()
  local process = elapsed(start)
  assert(result.code == 0, result.stderr)
  local output = result.stdout
  local bytes = #output
  collectgarbage()
  collectgarbage("stop")
  local before = collectgarbage("count")
  start = uv.hrtime()
  local items = search.process(nul and output or vim.split(output, "\n", { plain = true, trimempty = true }))
  local parse = elapsed(start)
  local heap = (collectgarbage("count") - before) / 1024
  collectgarbage("restart")
  assert(#items == count)
  return process, parse, heap, bytes
end

local function sample(dir, count)
  vim.opt.rtp:prepend(".")
  local config = require("todo-comments.config")
  local search = require("todo-comments.search")
  require("todo-comments").setup({ signs = false, highlight = { enable = false } })
  assert(vim.wait(1000, function()
    return config.loaded
  end))

  local process, parse, heap, bytes = decode(dir, count, config, search)
  collectgarbage()

  local start = uv.hrtime()
  search.setqflist({ cwd = dir, open = false })
  assert(vim.wait(15000, function()
    return fn.getqflist({ size = 0 }).size == count
  end, 1))
  local quickfix = elapsed(start)
  local rss = uv.resident_set_memory() / 1048576
  local cancel = assert(search.search(function()
    error("cancelled callback ran")
  end, { cwd = dir }))
  start = uv.hrtime()
  cancel()
  local stop = elapsed(start)
  vim.wait(10)
  io.write(vim.json.encode({ process, parse, quickfix, heap, rss, stop, bytes }))
end

if arg[1] == "--sample" then
  return sample(arg[2], tonumber(arg[3]))
end

local baseline = assert(arg[1], "pass the path to a baseline checkout")
local rounds = tonumber(arg[2]) or 9
local script = fn.fnamemodify("tests/benchmark_search.lua", ":p")
local function run(cwd, dir, count)
  local cmd = { vim.v.progpath, "-u", "NONE", "-n", "-i", "NONE", "-l", script, "--sample", dir, tostring(count) }
  local r = vim.system(cmd, { cwd = cwd }):wait(30000)
  assert(r.code == 0, r.stderr)
  return vim.json.decode(r.stdout)
end

for _, size in ipairs({ { 4, 5 }, { 80, 20 }, { 400, 50 } }) do
  local dir = fn.tempname()
  fn.mkdir(dir)
  for file = 1, size[1] do
    local lines = {}
    for row = 1, size[2] do
      for _ = 1, 4 do
        lines[#lines + 1] = "local line = 42"
      end
      local tag = row % 2 == 0 and "TODO" or "FIXME"
      local tail = row % 3 == 0 and " NOTE: detail" or ""
      lines[#lines + 1] = ("-- λ %s: item %d %d 10:20:30: UTC%s"):format(tag, file, row, tail)
    end
    assert(fn.writefile(lines, dir .. ("/file%04d.lua"):format(file)) == 0)
  end
  local count = size[1] * size[2]
  -- Warm both checkouts, then alternate which one runs first in each pair.
  local roots = { baseline, "." }
  for round = 0, rounds do
    for j = 1, 2 do
      local id = (round + j - 1) % 2 + 1
      local values = run(roots[id], dir, count)
      if round > 0 then
        io.write(vim.json.encode({ matches = count, round = round, checkout = id, values = values }), "\n")
      end
    end
  end
  fn.delete(dir, "rf")
end
