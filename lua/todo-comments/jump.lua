local config = require("todo-comments.config")
local highlight = require("todo-comments.highlight")
local util = require("todo-comments.util")

local M = {}

--- Scan adjacent rows in bounded batches. A wrapped search never visits a row twice.
---@param up boolean
---@param opts? {keywords?: string[], wrap?: boolean}
local function jump(up, opts)
  opts = opts or {}
  local win = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_get_current_buf()
  local comments_only = highlight.comments_only(buf)
  local cursor = vim.api.nvim_win_get_cursor(win)[1]
  local count = vim.api.nvim_buf_line_count(buf)
  local step = up and -1 or 1
  local wrap = opts.wrap
  if wrap == nil then
    wrap = config.options.search.wrap
  end

  local allowed
  if opts.keywords and #opts.keywords > 0 then
    allowed = {}
    for _, kw in ipairs(opts.keywords) do
      allowed[config.spelling(kw)] = true
    end
  end

  local function scan(from, to)
    local batch = 128
    for first = from, to, step * batch do
      local last = up and math.max(first - batch + 1, to) or math.min(first + batch - 1, to)
      local low = math.min(first, last)
      local lines = vim.api.nvim_buf_get_lines(buf, low - 1, math.max(first, last), false)
      for row = first, last, step do
        local ok, start, _, kw = pcall(highlight.match, lines[row - low + 1])
        if ok and start and (not allowed or allowed[kw]) then
          if not comments_only or highlight.is_comment(buf, row - 1, start - 1) then
            vim.api.nvim_win_set_cursor(win, { row, start - 1 })
            return true
          end
        end
      end
    end
    return false
  end

  if scan(cursor + step, up and 1 or count) then
    return
  end
  if wrap and scan(up and count or 1, cursor - step) then
    return
  end
  util.warn("No more todo comments to jump to")
end

function M.next(opts)
  jump(false, opts)
end

function M.prev(opts)
  jump(true, opts)
end

return M
