-- Check before importing modules that allocate resources with newer Neovim APIs.
if vim.fn.has("nvim-0.12") == 0 then
  error("todo-comments.nvim requires Neovim 0.12.0 or newer")
end

local Util = require("todo-comments.util")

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
-- TODO: add support for markdown todos
local defaults = {
  signs = true, -- show icons in the signs column
  sign_priority = 8, -- sign priority
  -- keywords recognized as todo comments
  keywords = {
    FIX = {
      icon = " ", -- icon used for the sign, and in search results
      color = "error", -- can be a hex color, or a named color (see below)
      alt = { "FIXME", "BUG", "FIXIT", "ISSUE" }, -- a set of other keywords that map to FIX
      -- signs = false, -- configure signs for some keywords individually
    },
    TODO = { icon = " ", color = "info" },
    HACK = { icon = " ", color = "warning" },
    WARN = { icon = " ", color = "warning", alt = { "WARNING", "XXX" } },
    PERF = { icon = " ", alt = { "OPTIM", "PERFORMANCE", "OPTIMIZE" } },
    NOTE = { icon = " ", color = "hint", alt = { "INFO" } },
    TEST = { icon = "⏲ ", color = "test", alt = { "TESTING", "PASSED", "FAILED" } },
  },
  gui_style = {
    fg = "NONE", -- The gui style to use for the fg highlight group.
    bg = "BOLD", -- The gui style to use for the bg highlight group.
  },
  merge_keywords = true, -- when true, custom keywords will be merged with the defaults
  -- highlighting of the line containing the todo comment
  -- * before: highlights before the keyword (typically comment characters)
  -- * keyword: highlights of the keyword
  -- * after: highlights after the keyword (todo text)
  highlight = {
    enable = true, -- highlight text independently of signs
    multiline = true, -- enable multiline todo comments
    multiline_pattern = "^.", -- lua pattern to match the next multiline from the start of the matched keyword
    multiline_context = 10, -- extra lines that will be re-evaluated when changing a line
    before = "", -- "fg" or "bg" or empty
    keyword = "wide", -- "fg", "bg", "wide", "wide_bg", "wide_fg" or empty. Wide styles include adjacent text.
    after = "fg", -- "fg" or "bg" or empty
    -- pattern can be a string, or a table of regexes that will be checked
    pattern = [[.*<(KEYWORDS)\s*:]], -- pattern or table of patterns, used for highlighting (vim regex)
    -- pattern = { [[.*<(KEYWORDS)\s*:]], [[.*\@(KEYWORDS)\s*]] }, -- pattern used for highlighting (vim regex)
    case_sensitive = true, -- match keyword case in buffers, jumps and project searches
    comments_only = true, -- use Tree-sitter or Vim syntax to recognize comments
    comments_only_ft_override = {}, -- e.g. { markdown = false } to include headings and prose
    max_line_len = 400, -- skip longer lines (in bytes) when highlighting and jumping
    exclude = {}, -- list of file types to exclude highlighting
    throttle = 200, -- milliseconds between redraws
  },
  -- list of named colors where we try to extract the guifg from the
  -- list of highlight groups or use the hex color if hl not found as a fallback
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
    -- regex that will be used to match keywords.
    -- don't replace the (KEYWORDS) placeholder
    pattern = [[\b(KEYWORDS):]], -- ripgrep regex
    -- pattern = [[\b(KEYWORDS)\b]], -- match without the extra colon. You'll likely get false positives
  },
}

local spellings = {}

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
  local base = M.loaded and M.options or defaults
  M.options = vim.tbl_deep_extend("force", {}, base, options)

  -- A later, unrelated setup call must preserve a replacement keyword set.
  if options.keywords and not M.options.merge_keywords then
    M.options.keywords = options.keywords
  elseif options.merge_keywords and not base.merge_keywords then
    M.options.keywords = vim.tbl_deep_extend("force", {}, defaults.keywords, M.options.keywords)
  end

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
  M.signs()
  require("todo-comments.highlight").start()
  if Snacks and pcall(require, "snacks.picker") then
    Snacks.picker.sources.todo_comments = require("todo-comments.snacks").source
  end
  M.loaded = true
end

function M.setup(options)
  options = options or {}
  -- Keep each startup call's overrides together, even when setup runs twice before VimEnter.
  if vim.v.vim_did_enter == 0 then
    vim.schedule(function()
      -- A reset can unload this module before the scheduled callback runs.
      if package.loaded["todo-comments.config"] == M then
        setup(options)
      end
    end)
  else
    setup(options)
  end
end

function M.show_sign(opts)
  if opts.signs ~= nil then
    return opts.signs
  end
  return M.options.signs
end

function M.signs()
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
  local normal = Util.get_hl("Normal")
  local normal_fg = normal.foreground
  local normal_bg = normal.background
  local default_dark = "#000000"
  local default_light = "#FFFFFF"
  if not normal_fg and not normal_bg then
    normal_fg = default_light
    normal_bg = default_dark
  elseif not normal_fg then
    normal_fg = Util.maximize_contrast(normal_bg, default_dark, default_light)
  elseif not normal_bg then
    normal_bg = Util.maximize_contrast(normal_fg, default_dark, default_light)
  end
  local fg_gui = M.options.gui_style.fg
  local bg_gui = M.options.gui_style.bg

  local sign_hl = Util.get_hl("SignColumn")
  local sign_bg = sign_hl and sign_hl.background or "NONE"

  for kw, opts in pairs(M.options.keywords) do
    local kw_color = opts.color or "default"
    local hex

    if kw_color:sub(1, 1) == "#" then
      hex = kw_color
    else
      local colors = M.options.colors[kw_color]
      colors = type(colors) == "string" and { colors } or colors

      for _, color in pairs(colors) do
        if color:sub(1, 1) == "#" then
          hex = color
          break
        end
        local c = Util.get_hl(color)
        if c and c.foreground then
          hex = c.foreground
          break
        end
      end
    end
    if not hex then
      error("Todo: no color for " .. kw)
    end
    -- Background-style labels need readable text on top of the keyword color.
    local fg = Util.maximize_contrast(hex, normal_fg, normal_bg)

    vim.cmd("hi def TodoBg" .. kw .. " guibg=" .. hex .. " guifg=" .. fg .. " gui=" .. bg_gui)
    vim.cmd("hi def TodoFg" .. kw .. " guibg=NONE guifg=" .. hex .. " gui=" .. fg_gui)
    vim.cmd("hi def TodoSign" .. kw .. " guibg=" .. sign_bg .. " guifg=" .. hex .. " gui=NONE")
  end
end

return M
