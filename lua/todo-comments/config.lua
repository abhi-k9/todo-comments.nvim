-- Check before importing modules that allocate resources with newer Neovim APIs.
if vim.fn.has("nvim-0.12") == 0 then
  error("todo-comments.nvim requires Neovim 0.12.0 or newer")
end

local Colors = require("todo-comments.colors")

--- @class TodoConfig
local M = {}

-- Map each recognized spelling to the keyword that owns its icon, colors and sign.
M.keywords = {}
--- @type TodoOptions
M.options = {}
M.loaded = false

M.ns = vim.api.nvim_create_namespace("todo-comments")
-- Neovim stores placed signs in the namespace named after their group.
M.sign_ns = vim.api.nvim_create_namespace("todo-signs")

--- @class TodoOptions
local defaults = {
  signs = true, -- show icons in the signs column
  sign_priority = 8, -- sign priority
  keywords = {
    FIX = {
      icon = " ", -- icon used for the sign, and in search results
      color = "error", -- can be a hex color, or a named color (see below)
      alt = { "FIXME", "BUG", "FIXIT", "ISSUE" }, -- a set of other keywords that map to FIX
    },
    TODO = { icon = " ", color = "info" },
    HACK = { icon = " ", color = "warning" },
    WARN = { icon = " ", color = "warning", alt = { "WARNING", "XXX" } },
    PERF = { icon = " ", alt = { "OPTIM", "PERFORMANCE", "OPTIMIZE" } },
    NOTE = { icon = " ", color = "hint", alt = { "INFO" } },
    TEST = { icon = "⏲ ", color = "test", alt = { "TESTING", "PASSED", "FAILED" } },
  },
  gui_style = {
    fg = "NONE",
    bg = "BOLD",
  },
  merge_keywords = true, -- when true, custom keywords will be merged with the defaults
  highlight = {
    enable = true, -- highlight text independently of signs
    multiline = true, -- enable multiline todo comments
    multiline_pattern = "^.", -- check the next line from the keyword column
    multiline_context = 10, -- extra lines that will be re-evaluated when changing a line
    before = "", -- "fg" or "bg" or empty
    keyword = "wide", -- "fg", "bg", "wide", "wide_bg", "wide_fg" or empty. Wide styles include adjacent text.
    after = "fg", -- "fg" or "bg" or empty
    pattern = [[.*<(KEYWORDS)\s*:]], -- pattern or table of patterns, used for highlighting (vim regex)
    case_sensitive = true, -- match keyword case in buffers, jumps and project searches
    comments_only = true, -- use Tree-sitter or Vim syntax to recognize comments
    comments_only_ft_override = {}, -- e.g. { markdown = false } to include headings and prose
    max_line_len = 400, -- skip longer lines (in bytes) when highlighting and jumping
    exclude = {}, -- list of file types to exclude highlighting
    throttle = 200, -- milliseconds between redraws
  },
  -- Try highlight foregrounds in order, then use the hex fallback.
  colors = {
    error = { "DiagnosticError", "ErrorMsg", "#DC2626" },
    warning = { "DiagnosticWarn", "WarningMsg", "#FBBF24" },
    info = { "DiagnosticInfo", "#2563EB" },
    hint = { "DiagnosticHint", "#10B981" },
    default = { "Identifier", "#7C3AED" },
    test = { "Identifier", "#FF00FF" },
  },
  search = {
    wrap = false, -- let jumps continue from the opposite end of the buffer
    command = "rg",
    -- ripgrep = true, -- override automatic detection for a compatible wrapper
    args = {
      "--color=never",
      "--no-heading",
      "--with-filename",
      "--line-number",
      "--column",
    },
    -- Both regex engines expand KEYWORDS with their own escaping rules.
    pattern = [[\b(KEYWORDS):]], -- ripgrep regex
  },
}

local spellings = {}

-- Share the argument grammar between list commands, Lua strings and fzf-lua.
function M.search_options(args)
  local opts = {}
  for _, arg in ipairs(args) do
    local key, value = arg:match("^([%w_]+)=(.*)$")
    if key == "cwd" or key == "keywords" then
      opts[key] = value
    elseif key == "current_buffer_only" then
      opts.current_buffer_only = value == "true"
    elseif key == "open" then
      opts.open = value ~= "false"
    end
  end
  return opts
end

-- Keep the vimgrep contract for other tools, including their exact arguments.
-- A full path to rg (or rg.exe) should work the same as the default command.
function M.is_ripgrep()
  local search = M.options.search
  if search.ripgrep ~= nil then
    return search.ripgrep
  end
  local name = search.command:match("[^/\\]+$")
  return name == "rg" or (name and name:lower() == "rg.exe")
end

-- Prefer an exact spelling when two configured keywords differ only in case.
function M.spelling(kw)
  if M.options.highlight.case_sensitive or M.keywords[kw] then
    return kw
  end
  return spellings[vim.fn.tolower(kw)] or kw
end

-- Keyword spellings are literal. Vim's very-magic mode gives additional
-- characters (for example @ and %) a special meaning that ripgrep does not.
local rg_special = [=[\.^$*+?()[]{}|]=]
local vim_special = rg_special .. "<>=~@&%"

local function tags(kws, special)
  -- Prefer the longer spelling when alternatives share a prefix (e.g. FIX and FIXME).
  table.sort(kws, function(a, b)
    return #a > #b
  end)
  for i, kw in ipairs(kws) do
    kws[i] = vim.fn.escape(kw, special)
  end
  return table.concat(kws, "|")
end

-- Filters select literal configured spellings, so requesting FIX does not add its aliases.
function M.search_regex(keywords)
  if type(keywords) == "string" then
    keywords = vim.split(keywords, ",", { plain = true })
  end
  if keywords then
    keywords = vim.tbl_filter(function(kw)
      return M.keywords[M.spelling(kw)] ~= nil
    end, keywords)
  end
  local names = keywords and tags(keywords, rg_special) or M.keyword_pattern
  if names == "" then
    return [[\b\B]] -- No position can meet both boundary conditions.
  end
  local pattern = M.options.search.pattern:gsub("KEYWORDS", { KEYWORDS = names })
  return M.options.highlight.case_sensitive and pattern or "(?i)" .. pattern
end

local function compile_patterns()
  local hl = M.options.highlight
  local flags = hl.case_sensitive and [[\v\C]] or [[\v\c]]
  local names = tags(vim.tbl_keys(M.keywords), vim_special)
  M.keyword_pattern = tags(vim.tbl_keys(M.keywords), rg_special)
  M.search_keyword = vim.regex(flags .. "^(" .. names .. ")")

  local patterns = type(hl.pattern) == "table" and hl.pattern or { hl.pattern }
  M.requires_colon = #patterns == 1 and patterns[1] == defaults.highlight.pattern
  M.hl_regex = {}
  for _, pattern in ipairs(patterns) do
    -- For a single keyword capture, mark its exact span so an identical
    -- word earlier in the line cannot move the highlight. Keep matchlist()
    -- for custom spans, nested captures and explicit match boundaries.
    local regex
    if pattern:match("^[^()|]*%(KEYWORDS%)[^()|]*$") and not pattern:find([[\z]], 1, true) then
      local marked = pattern:gsub("%(KEYWORDS%)", [[(\zs(KEYWORDS)\ze)]])
      local ok, compiled = pcall(vim.regex, flags .. marked:gsub("KEYWORDS", { KEYWORDS = names }))
      regex = ok and compiled
    end
    M.hl_regex[#M.hl_regex + 1] = regex or pattern:gsub("KEYWORDS", { KEYWORDS = names })
  end
end

local function setup(options)
  -- Later setup calls can override individual settings from an earlier call.
  local previous_keywords = M.options.keywords
  local base = M.loaded and M.options or defaults
  local merged = vim.tbl_deep_extend("force", {}, base, options)

  -- A later, unrelated setup call must preserve a replacement keyword set.
  if options.keywords and not merged.merge_keywords then
    merged.keywords = options.keywords
  elseif options.merge_keywords and not base.merge_keywords then
    merged.keywords = vim.tbl_deep_extend("force", {}, defaults.keywords, merged.keywords)
  end
  -- Deep extension can share untouched subtables with the defaults and caller.
  M.options = vim.deepcopy(merged)

  M.keywords = {}
  for kw, opts in pairs(M.options.keywords) do
    M.keywords[kw] = kw
    for _, alt in pairs(opts.alt or {}) do
      if not M.options.keywords[alt] then
        M.keywords[alt] = kw
      end
    end
  end

  spellings = {}
  if not M.options.highlight.case_sensitive then
    for _, kw in ipairs(vim.fn.sort(vim.tbl_keys(M.keywords))) do
      spellings[vim.fn.tolower(kw)] = kw
    end
  end

  compile_patterns()
  M.colors()
  M.signs(previous_keywords)
  require("todo-comments.highlight").start()
  if Snacks and pcall(require, "snacks.picker") then
    Snacks.picker.sources.todo_comments = require("todo-comments.snacks").source
  end
  M.loaded = true
end

local generation = 0

function M.setup(options)
  options = options or {}
  -- Keep each startup call's overrides together, even when setup runs twice before VimEnter.
  if vim.v.vim_did_enter == 0 then
    local scheduled = generation
    options = vim.deepcopy(options)
    vim.schedule(function()
      -- A reset supersedes queued startup options, even in the same event loop turn.
      if scheduled == generation then
        setup(options)
      end
    end)
  else
    setup(options)
  end
end

function M.reset()
  generation = generation + 1
  M.loaded = false
  M.setup()
end

function M.show_sign(opts)
  if opts.signs ~= nil then
    return opts.signs
  end
  return M.options.signs
end

function M.signs(previous_keywords)
  -- Clearing placements leaves global definitions behind. Only retire a
  -- removed keyword if the sign still points at our own highlight group.
  for kw in pairs(previous_keywords or {}) do
    if not M.options.keywords[kw] then
      local name = "todo-sign-" .. kw
      local sign = vim.fn.sign_getdefined(name)[1]
      if sign and sign.texthl == "TodoSign" .. kw then
        vim.fn.sign_undefine(name)
      end
    end
  end
  M.has_signs = false
  for kw, opts in pairs(M.options.keywords) do
    M.has_signs = M.has_signs or M.show_sign(opts)
    vim.fn.sign_define("todo-sign-" .. kw, {
      text = opts.icon,
      texthl = "TodoSign" .. kw,
    })
  end
end

--- Build highlight groups from the current color scheme, including on ColorScheme changes.
function M.colors()
  Colors.apply(M.options)
end

return M
