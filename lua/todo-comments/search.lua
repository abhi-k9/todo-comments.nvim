local Config = require("todo-comments.config")
local Highlight = require("todo-comments.highlight")
local Util = require("todo-comments.util")

local M = {}

--- Convert ripgrep's filename:line:column:text records into quickfix-compatible items.
--- Preserve the 1-based location from grep and the width of the original
--- spelling, even when an alias maps to a shorter tag in Trouble.
function M.process(lines, buf)
  local results = {}
  for _, line in ipairs(lines) do
    -- Stop at the first location, even if the comment itself contains e.g. a timestamp.
    local file, row, col, text = line:match("^(.-):(%d+):(%d+):(.*)$")
    if file then
      local item = {
        filename = not buf and file or nil,
        bufnr = buf,
        lnum = tonumber(row),
        col = tonumber(col),
        line = text,
      }

      local start, finish, tag = Highlight.search_match(text, item.col)

      if start then
        item.tag = tag
        item.end_col = finish
        item.text = vim.trim(text:sub(start))
        item.message = vim.trim(text:sub(finish):gsub("^%s*:", ""))
        table.insert(results, item)
      end
    end
  end
  return results
end

--- Search files or a snapshot of the invoking buffer. Deliver results on Neovim's main loop.
--- The returned function cancels this search only. Cancelled searches never call cb.
---@return fun()|nil cancel
function M.search(cb, opts)
  opts = opts or {}
  if not Config.loaded then
    Util.error("todo-comments isn't loaded. Did you run setup()?")
    return
  end

  local command = Config.options.search.command

  if vim.fn.executable(command) ~= 1 then
    Util.error(command .. " was not found on your path")
    return
  end

  local args = { command }
  vim.list_extend(args, Config.options.search.args)
  table.insert(args, Config.search_regex(opts.keywords))
  local buf, stdin
  if opts.current_buffer_only then
    -- A single write avoids queuing two libuv requests per line for large buffers.
    buf = vim.api.nvim_get_current_buf()
    stdin = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
    table.insert(args, "-")
  else
    -- Resolve the directory before an asynchronous search can outlive a :cd.
    table.insert(args, vim.fn.fnamemodify(opts.cwd or ".", ":p"))
  end

  local done = false
  local function on_exit(result)
    -- The process may already have exited when a newer request cancels it.
    -- Drop queued output before reporting errors or parsing a large result.
    if done then
      return
    end
    done = true
    if buf and not vim.api.nvim_buf_is_valid(buf) then
      return cb({})
    end
    -- ripgrep returns 1 for no matches and can return partial results on errors.
    if result.signal ~= 0 then
      Util.error(command .. " stopped by signal " .. result.signal)
    elseif result.code > 1 then
      Util.error(command .. " failed with code " .. result.code .. "\n" .. vim.trim(result.stderr or ""))
    elseif result.code == 1 and opts.disable_not_found_warnings ~= true then
      Util.warn("no todos found")
    end
    cb(M.process(vim.split(result.stdout or "", "\n", { plain = true, trimempty = true }), buf))
  end

  local ok, job = pcall(vim.system, args, { text = true, stdin = stdin }, vim.schedule_wrap(on_exit))
  if not ok then
    Util.error(tostring(job))
    return
  end

  return function()
    if done then
      return
    end
    done = true
    if not job:is_closing() then
      job:kill("sigterm")
    end
  end
end

-- Older callers can pass a single Ex-style option string. The current commands pass a table.
local function parse_opts(opts)
  if type(opts) ~= "string" then
    return opts
  end
  return {
    keywords = opts:match("keywords=(%S*)"),
    cwd = opts:match("cwd=(%S*)"),
    current_buffer_only = opts:match("current_buffer_only=(%S*)") == "true",
  }
end

function M.setqflist(opts)
  M.setlist(opts)
end

function M.setloclist(opts)
  M.setlist(opts, true)
end

-- Key 0 is the global quickfix list. Location lists are keyed by window ID.
-- Standalone searches (including Trouble) have independent lifetimes.
local pending = {} ---@type table<integer, fun()>

function M.cancel_lists()
  for _, cancel in pairs(pending) do
    cancel()
  end
  pending = {}
end

function M.setlist(opts, use_loclist)
  opts = parse_opts(opts) or {}
  -- Location lists belong to the invoking window, which may close or lose focus during the search.
  local owner = vim.api.nvim_get_current_win()
  local destination = use_loclist and owner or 0
  if pending[destination] then
    pending[destination]()
  end
  pending[destination] = M.search(function(results)
    pending[destination] = nil
    if use_loclist then
      if not vim.api.nvim_win_is_valid(owner) then
        return
      end
      vim.fn.setloclist(owner, {}, " ", { title = "Todo", id = "$", items = results })
    else
      vim.fn.setqflist({}, " ", { title = "Todo", id = "$", items = results })
    end
    if opts.open ~= false and #results > 0 then
      if not use_loclist then
        vim.cmd([[copen]])
      elseif owner == vim.api.nvim_get_current_win() then
        vim.cmd([[lopen]])
      else
        vim.api.nvim_win_call(owner, function()
          vim.cmd([[lopen]])
        end)
      end
    end
    local list = use_loclist and vim.fn.getloclist(owner, { winid = 0 }) or vim.fn.getqflist({ winid = 0 })
    if list.winid ~= 0 then
      Highlight.attach(list.winid, true)
    end
  end, opts)
end

return M
