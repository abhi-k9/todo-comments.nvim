local Config = require("todo-comments.config")
local Highlight = require("todo-comments.highlight")
local Util = require("todo-comments.util")

local M = {}

-- Both formats report one-based byte positions. Keep the width of the actual
-- spelling for Trouble, even when an alias maps to a shorter primary tag.
local function add(results, buf, file, row, col, text)
  row, col = tonumber(row), tonumber(col)
  if not file or file == "" or not row or row < 1 or row > 2147483647 or not col or col < 1 or col > #text then
    return
  end
  local start, finish, tag = Highlight.search_match(text, col)
  if start then
    local item = {
      lnum = row,
      col = col,
      line = text,
      tag = tag,
      end_col = finish,
      text = vim.trim(text:sub(start)),
      message = vim.trim(text:sub(finish):gsub("^%s*:", "")),
    }
    -- Each item has exactly one target. Keep the table to eight fields even
    -- for project searches that can produce tens of thousands of entries.
    if buf then
      item.bufnr = buf
    else
      item.filename = file
    end
    results[#results + 1] = item
  end
end

--- Raw ripgrep output uses path NUL row:column:text LF. Never split the path
--- on LF or infer its end from digits. Custom commands still supply vimgrep lines.
---@param output string|string[]
function M.process(output, buf)
  local results = {}
  if type(output) == "table" then
    for _, line in ipairs(output) do
      -- The first location leaves timestamps in the comment intact.
      add(results, buf, line:match("^(.-):(%d+):(%d+):(.*)$"))
    end
    return results
  end

  local pos = 1
  while pos <= #output do
    local sep = output:find("\0", pos, true)
    if not sep then
      break
    end
    -- Advance past a malformed record even if its coordinates cannot be read.
    local eol = output:find("\n", sep + 1, true) or #output + 1
    local row, col, start = output:match("^(%d+):(%d+):()", sep + 1)
    if start then
      local last = output:byte(eol - 1) == 13 and eol - 2 or eol - 1
      add(results, buf, output:sub(pos, sep - 1), row, col, output:sub(start, last))
    end
    pos = eol + 1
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
  local nul = Config.is_ripgrep()
  if nul then
    args[#args + 1] = "--null"
  end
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
    local output = result.stdout or ""
    cb(M.process(nul and output or vim.split(output, "\n", { plain = true, trimempty = true }), buf))
  end

  -- Text mode normalizes CRLF even inside a filename. Strip CR only on the payload.
  local ok, job = pcall(vim.system, args, { text = not nul, stdin = stdin }, vim.schedule_wrap(on_exit))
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
    open = opts:match("open=(%S*)") ~= "false",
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

local function getlist(owner, what)
  return owner and vim.fn.getloclist(owner, what) or vim.fn.getqflist(what)
end

-- An ID detects selection changes, a tick detects edits to the same list.
-- Also check the tail in case someone pushed a list and navigated back.
-- Read only metadata, regardless of the number of matches in either list.
local function list_state(owner)
  local current = getlist(owner, { id = 0, changedtick = 0, winid = 0 })
  local last = getlist(owner, { nr = "$", id = 0, changedtick = 0 })
  return { current.id, current.changedtick, last.id, last.changedtick }, current.winid
end

function M.setlist(opts, use_loclist)
  opts = parse_opts(opts) or {}
  local api = vim.api
  local win, tab, buf = api.nvim_get_current_win(), api.nvim_get_current_tabpage(), api.nvim_get_current_buf()
  local owner
  if use_loclist then
    -- A location-list window and its file window share one history and one pending job.
    local filewin = vim.fn.getloclist(win, { filewinid = 0 }).filewinid
    owner = filewin ~= 0 and filewin or win
  end
  local destination = owner or 0
  if pending[destination] then
    pending[destination]()
  end
  local before, view = list_state(owner)
  local cancel
  cancel = M.search(function(results)
    if pending[destination] ~= cancel then
      return
    end
    pending[destination] = nil
    if owner and not api.nvim_win_is_valid(owner) then
      return
    end
    if opts.current_buffer_only and not api.nvim_buf_is_valid(buf) then
      return
    end
    local now, current_view = list_state(owner)
    if not vim.deep_equal(before, now) then
      return
    end

    -- Appending at the end preserves newer entries when browsing older lists.
    local list = { title = "Todo", nr = "$", items = results }
    if owner then
      vim.fn.setloclist(owner, {}, " ", list)
    else
      vim.fn.setqflist({}, " ", list)
    end
    -- Publishing an unchanged destination is safe in the background. Opening
    -- it requires the original focus and must respect a manually closed view.
    if
      opts.open ~= false
      and #results > 0
      and tab == api.nvim_get_current_tabpage()
      and win == api.nvim_get_current_win()
      and buf == api.nvim_get_current_buf()
      and view == current_view
    then
      vim.cmd(owner and "lopen" or "copen")
    end
    local winid = getlist(owner, { winid = 0 }).winid
    if winid and winid ~= 0 then
      Highlight.attach(winid, true)
    end
  end, opts)
  pending[destination] = cancel
end

return M
