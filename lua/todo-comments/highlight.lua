local Config = require("todo-comments.config")

local M = {}
M.enabled = false
-- Buffer callbacks live until detach. The redraw cache only lives while enabled.
M.bufs = {} ---@type table<number, boolean>
-- A valid row stores its active multiline match, or true if it has no continuation.
---@alias TodoMatch {kw: string, start: integer}
---@type table<number, {valid: table<number, true|TodoMatch>}>
M.state = {}

-- A parser can outlive a stop/start cycle. Register its callbacks only once.
local watched_trees = setmetatable({}, { __mode = "k" })

-- Place a zero-width assertion at the first capture without renumbering groups.
local function mark_capture(regex, marker)
  -- In very-magic mode \( is literal, %( opens a non-capturing group and
  -- parentheses inside a character class do not open groups.
  regex = regex:gsub("\\z[se]", "")
  local i, in_class = 1, false
  while i <= #regex do
    local ch = regex:sub(i, i)
    if ch == "\\" or (not in_class and regex:sub(i, i + 1) == "%(") then
      i = i + 1
    elseif ch == "[" then
      in_class = true
    elseif ch == "]" then
      in_class = false
    elseif not in_class and ch == "(" then
      return regex:sub(1, i - 1) .. marker .. regex:sub(i)
    end
    i = i + 1
  end
end

-- matchlist() returns the text of a capture, without its position. Only ask
-- Vim to locate the span again when it occurs more than once on the line.
local function capture_start(text, regex, span)
  local first = text:find(span, 1, true)
  if text:find(span, first + 1, true) then
    local marked = mark_capture(regex, [[\zs]])
    if marked then
      local ok, col = pcall(vim.fn.match, text, marked)
      if ok and col >= 0 and text:sub(col + 1, col + #span) == span then
        return col + 1
      end
    end
  end
  return first
end

--- Return 1-based byte offsets (finish exclusive) into the original line.
--- The first capture supplies the span. The first recognized capture names the keyword.
---@param col? integer Require the capture to start at this ripgrep byte column.
---@return number? start, number? finish, string? kw
function M.match(str, patterns, col)
  local max_line_len = Config.options.highlight.max_line_len

  if not col and max_line_len and #str > max_line_len then
    return
  end

  if not patterns and Config.requires_colon and not str:find(":", 1, true) then
    return
  end

  patterns = patterns or Config.hl_regex
  if type(patterns) ~= "table" then
    patterns = { patterns }
  end

  local flags = Config.options.highlight.case_sensitive and [[\v\C]] or [[\v\c]]
  for _, pattern in ipairs(patterns) do
    if type(pattern) == "string" then
      local regex = flags .. pattern
      if col then
        regex = mark_capture(regex, "%" .. col .. "c")
      end
      local captures = regex and vim.fn.matchlist(str, regex)
      local span = captures and captures[2]
      if span and span ~= "" then
        for i = 2, #captures do
          local kw = Config.spelling(captures[i])
          if Config.keywords[kw] then
            local start = col or capture_start(str, regex, span)
            return start, start + #span, kw
          end
        end
      end
    else
      local start, finish = pattern:match_str(str)
      if start and start < finish and (not col or start + 1 == col) then
        local kw = Config.spelling(str:sub(start + 1, finish))
        if Config.keywords[kw] then
          return start + 1, finish + 1, kw
        end
      end
    end
  end
end

--- A grep result already identifies the match. Use its 1-based byte column so
--- another keyword on the line cannot change the result's tag or displayed text.
---@return number? start, number? finish, string? tag Canonical keyword for rendering
function M.search_match(text, col)
  col = tonumber(col)
  if col and col > 0 then
    local _, length = Config.search_keyword:match_str(text:sub(col))
    if length and length > 0 then
      local tag = Config.keywords[Config.spelling(text:sub(col, col + length - 1))]
      if tag then
        return col, col + length, tag
      end
    end
    -- A prefix such as # can be part of the outer capture. Constrain it to
    -- the grep column so a greedy pattern cannot select a later marker.
    local start, finish, kw = M.match(text, nil, col)
    if start then
      return start, finish, Config.keywords[kw]
    end
  end
  -- The search expression may include context before the highlight span.
  local start, finish, kw = M.match(text)
  if Config.keywords[kw] then
    return start, finish, Config.keywords[kw]
  end
end

--- Resolve once per scan. List windows contain search results without source syntax.
function M.comments_only(buf)
  if M.is_quickfix(buf) then
    return false
  end
  local hl = Config.options.highlight
  local override = hl.comments_only_ft_override[vim.bo[buf].filetype]
  if override ~= nil then
    return override
  end
  return hl.comments_only
end

--- Check a zero-based byte position using Tree-sitter or Vim syntax.
---@return boolean
function M.is_comment(buf, row, col)
  local ts = vim.treesitter
  local highlighter = ts.highlighter.active[buf]
  if highlighter then
    local captures
    if ts.get_captures then
      captures = ts.get_captures(buf, { row, col })
    else
      -- The 0.12 helper reads the last parsed tree. Match the range refresh
      -- in 0.13 so a jump or redraw right after an edit sees the new text.
      highlighter.tree:parse({ row, col, row, col + 1 })
      captures = ts.get_captures_at_pos(buf, row, col)
    end
    for _, c in ipairs(captures) do
      if c.capture == "comment" or c.capture:match("^comment%.") then
        return true
      end
    end
    return false
  else
    -- synstack() reads the current window and accepts 1-based rows and columns.
    -- A filetype's syntax group can inherit Comment through a highlight link.
    local win = vim.fn.bufwinid(buf)
    return win ~= -1
      and vim.api.nvim_win_call(win, function()
        for _, i1 in ipairs(vim.fn.synstack(row + 1, col + 1)) do
          local i2 = vim.fn.synIDtrans(i1)
          local n1 = vim.fn.synIDattr(i1, "name")
          local n2 = vim.fn.synIDattr(i2, "name")
          if n1 == "Comment" or n2 == "Comment" then
            return true
          end
        end
        return false
      end)
  end
end

local groups = { fg = "TodoFg", bg = "TodoBg", wide = "TodoBg", wide_bg = "TodoBg", wide_fg = "TodoFg" }

local function add_highlight(buf, row, kw, style, from, to)
  if not groups[style] or from >= to then
    return
  end
  vim.api.nvim_buf_set_extmark(buf, Config.ns, row, from, {
    end_col = to,
    hl_group = groups[style] .. kw,
    priority = 500,
  })
end

-- Extmarks use zero-based byte columns and an exclusive end. Wide styles
-- include the adjacent codepoints, which may each occupy several bytes.
local function paint(buf, row, line, kw, start, finish, continuation)
  local hl = Config.options.highlight
  if not continuation then
    add_highlight(buf, row, kw, hl.before, 0, start)
    local left, right = start, finish
    if hl.keyword == "wide" or hl.keyword == "wide_bg" or hl.keyword == "wide_fg" then
      if left > 0 then
        left = left - 1 + vim.str_utf_start(line, left)
      end
      if right < #line then
        right = right + 1 + vim.str_utf_end(line, right + 1)
      end
    end
    add_highlight(buf, row, kw, hl.keyword, left, right)
  end
  add_highlight(buf, row, kw, hl.after, finish, #line)
end

function M.get_state(buf)
  if not M.state[buf] then
    M.state[buf] = { valid = {} }
  end
  return M.state[buf]
end

---@param buf number
function M.invalidate(buf, first, last)
  local state = M.state[buf]
  if not state then
    return
  end
  local count = vim.api.nvim_buf_line_count(buf)
  if first == 0 and (last == -1 or last >= count - 1) then
    state.valid = {}
  else
    -- Changing a keyword can also change which surrounding lines count as continuations.
    first = math.max(first - Config.options.highlight.multiline_context, 0)
    last = math.min(last + Config.options.highlight.multiline_context, count - 1)
    for i = first, last do
      state.valid[i] = nil
    end
  end
  M.update()
end

--- Coalesce edits, parser events and scrolling into one redraw on Neovim's main loop.
function M.update()
  if M.enabled and not M.timer:is_active() then
    M.timer:start(Config.options.highlight.throttle, 0, vim.schedule_wrap(M._update))
  end
end

function M._update()
  if vim.fn.getcmdwintype() ~= "" then
    return
  end
  -- Walk windows once. Hidden buffers keep their dirty rows until shown again.
  local buffers = {} ---@type table<number, table<number, boolean>>
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    local state = M.state[buf]
    if state then
      vim.api.nvim_win_call(win, function()
        -- Splits can overlap and have different folds. Include each visible header once.
        local row = vim.fn.line("w0") - 1
        local limit = vim.fn.line("w$")
        while row < limit do
          if not state.valid[row] then
            buffers[buf] = buffers[buf] or {}
            buffers[buf][row] = true
          end
          row = math.max(row + 1, vim.fn.foldclosedend(row + 1))
        end
      end)
    end
  end

  for buf, todo in pairs(buffers) do
    -- Paint adjacent rows together so multiline matching can carry across the range.
    local dirty = vim.tbl_keys(todo)
    table.sort(dirty)
    local i = 1
    while i <= #dirty do
      local first = dirty[i]
      while dirty[i + 1] == dirty[i] + 1 do
        i = i + 1
      end
      local last = dirty[i]
      M.highlight(buf, first, last)
      i = i + 1
    end
  end
end

-- Clear both namespaces over the same half-open range. Enumerating all signs
-- made the cost of a single edit grow with the number of todos in the buffer.
local function clear(buf, first, stop)
  vim.api.nvim_buf_clear_namespace(buf, Config.ns, first, stop)
  vim.api.nvim_buf_clear_namespace(buf, Config.sign_ns, first, stop)
end

--- Rebuild extmarks and signs for the inclusive, zero-based row range [first, last].
function M.highlight(buf, first, last)
  if not vim.api.nvim_buf_is_loaded(buf) then
    return
  end
  clear(buf, first, last + 1)

  local hl = Config.options.highlight
  local comments_only = M.comments_only(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, first, last + 1, false)

  -- Unfolding or scrolling can reveal a continuation after an already painted header.
  local valid = M.state[buf] and M.state[buf].valid
  local previous = valid and valid[first - 1]
  local last_match = type(previous) == "table" and previous or nil

  for l, line in ipairs(lines) do
    local ok, start, finish, kw = pcall(M.match, line)
    local lnum = first + l - 1

    if ok and start then
      ---@cast kw string
      if comments_only and not M.is_comment(buf, lnum, start - 1) then
        kw = nil
      elseif hl.enable and hl.multiline then
        last_match = { kw = kw, start = start }
      end
    end

    local is_multiline = false

    -- A continuation inherits the previous keyword's text style at the same byte column.
    if not kw and last_match then
      if M.is_comment(buf, lnum, last_match.start - 1) and line:find(hl.multiline_pattern, last_match.start) then
        kw = last_match.kw
        start = last_match.start
        finish = start
        is_multiline = true
      else
        last_match = nil
      end
    end

    if kw then
      kw = Config.keywords[kw] or kw
    end

    -- An intervening edit invalidates the snapshot. The edit callback schedules
    -- a fresh pass, so leave the remaining rows dirty instead of painting stale offsets.
    -- A continuation lookup can change the buffer even without a match.
    if not vim.api.nvim_buf_is_loaded(buf) or tick ~= vim.api.nvim_buf_get_changedtick(buf) then
      return
    end
    local opts = Config.options.keywords[kw]
    if opts then
      if hl.enable then
        paint(buf, lnum, line, kw, start - 1, finish - 1, is_multiline)
      end

      -- Only the first line of a multiline comment gets a sign.
      if not is_multiline and Config.show_sign(opts) then
        vim.fn.sign_place(
          0,
          "todo-signs",
          "todo-sign-" .. kw,
          buf,
          { lnum = lnum + 1, priority = Config.options.sign_priority }
        )
      end
    end
    if valid then
      valid[lnum] = last_match or true
    end
  end
end

function M.is_float(win)
  return vim.api.nvim_win_get_config(win).relative ~= ""
end

function M.is_valid_win(win)
  if not vim.api.nvim_win_is_valid(win) then
    return false
  end
  -- The command-line window (q:) restricts window operations during a redraw.
  if vim.fn.getcmdwintype() ~= "" then
    return false
  end
  if M.is_float(win) then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  return M.is_valid_buf(buf)
end

function M.is_quickfix(buf)
  return vim.bo[buf].buftype == "quickfix"
end

function M.is_valid_buf(buf)
  -- Quickfix and location lists both use the quickfix buffer type.
  local buftype = vim.bo[buf].buftype
  if buftype ~= "" and buftype ~= "quickfix" then
    return false
  end
  return not vim.tbl_contains(Config.options.highlight.exclude, vim.bo[buf].filetype)
end

local function deactivate(buf)
  if M.state[buf] then
    M.state[buf] = nil
    clear(buf, 0, -1)
  end
end

--- Watch the window's buffer for edits and schedule a redraw. Picker previews and
--- list windows can force attachment to bypass normal window and buffer filters.
---@param win? number
---@param force? boolean
function M.attach(win, force)
  win = win or vim.api.nvim_get_current_win()
  if not M.enabled or not vim.api.nvim_win_is_valid(win) then
    return
  end
  if not force and not M.is_valid_win(win) then
    return
  end

  local buf = vim.api.nvim_win_get_buf(win)
  M.get_state(buf)

  if not M.bufs[buf] then
    vim.api.nvim_buf_attach(buf, false, {
      on_reload = function()
        M.invalidate(buf, 0, -1)
      end,
      on_lines = function(_event, _buf, _tick, first, last, last_new)
        if not M.state[buf] then
          return
        end
        if not M.is_valid_buf(buf) then
          deactivate(buf)
          return
        end
        if last ~= last_new then
          -- Extmarks follow inserted and deleted lines, but row-indexed cache entries do not.
          M.invalidate(buf, 0, -1)
        else
          M.invalidate(buf, first, last_new)
        end
      end,
      on_detach = function()
        M.state[buf] = nil
        M.bufs[buf] = nil
      end,
    })

    M.bufs[buf] = true
  end

  local hl = vim.treesitter.highlighter.active[buf]
  if hl and not watched_trees[hl.tree] then
    watched_trees[hl.tree] = true
    -- Re-parsing can reclassify text as a comment beyond the lines that were edited.
    hl.tree:register_cbs({
      on_bytes = function(_, _, row)
        M.invalidate(buf, row, row + 1)
      end,
      on_changedtree = function(changes)
        -- Range6 stores start_row and end_row on either side of the start column and byte offset.
        for _, ch in ipairs(changes) do
          M.invalidate(buf, ch[1], ch[4] + 1)
        end
      end,
    })
  end
  M.update()
end

local group

function M.stop()
  M.enabled = false
  vim.api.nvim_set_decoration_provider(Config.ns, {})
  if group then
    pcall(vim.api.nvim_del_augroup_by_id, group)
    group = nil
  end
  if M.timer then
    M.timer:close()
    M.timer = nil
  end
  -- Existing callbacks now see no state. The next attach creates a fresh redraw cache.
  M.state = {}

  for buf in pairs(M.bufs) do
    if vim.api.nvim_buf_is_loaded(buf) then
      clear(buf, 0, -1)
    end
  end
end

function M.start()
  if M.enabled then
    M.stop()
  end
  group = vim.api.nvim_create_augroup("TodoCommentsHighlight", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = Config.colors,
  })
  -- Search and jump users can opt out of all buffer, parser and redraw work.
  if not Config.options.highlight.enable and not Config.has_signs then
    return
  end
  M.timer = assert(vim.uv.new_timer())
  M.enabled = true
  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(ev)
      if not M.is_valid_buf(ev.buf) then
        deactivate(ev.buf)
        return
      end
      -- Filetype changes can make an already visible buffer eligible again.
      for _, win in ipairs(vim.fn.win_findbuf(ev.buf)) do
        M.attach(win)
      end
      M.invalidate(ev.buf, 0, -1)
    end,
  })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "WinNew" }, {
    group = group,
    callback = function()
      M.attach()
    end,
  })
  -- Opening a fold can reveal rows without firing WinScrolled. Only schedule work
  -- here, since clearing extmarks during a redraw callback is forbidden.
  vim.api.nvim_set_decoration_provider(Config.ns, {
    on_win = function(_, _, buf)
      return M.state[buf] ~= nil and not M.timer:is_active()
    end,
    on_range = function(_, _, buf, first, _, last, end_col)
      local valid = M.state[buf].valid
      for row = first, last - (end_col == 0 and 1 or 0) do
        if not valid[row] then
          M.update()
          return false
        end
      end
    end,
  })
  -- Windows already open at setup time will have missed BufWinEnter.
  for _, win in pairs(vim.api.nvim_list_wins()) do
    M.attach(win)
  end
end

return M
