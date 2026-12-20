local has_telescope, telescope = pcall(require, "telescope")

if not has_telescope then
  error("This plugin requires nvim-telescope/telescope.nvim")
end

local Config = require("todo-comments.config")
local Highlight = require("todo-comments.highlight")
local make_entry = require("telescope.make_entry")
local pickers = require("telescope.builtin")

-- Telescope splits stdout on newlines before entry_maker sees it. Ripgrep's
-- JSON events escape embedded newlines and carry non-UTF-8 strings as base64.
local function bytes(field)
  return field.text or vim.base64.decode(field.bytes)
end

local function match_event(line)
  local event = vim.json.decode(line)
  if event.type == "match" then
    local data = event.data
    local path, text = bytes(data.path), bytes(data.lines)
    local row, col = data.line_number, data.submatches[1].start + 1
    if path ~= "" and row > 0 and col > 0 and col <= #text then
      return path, row, col, (text:gsub("\r?\n$", ""))
    end
  end
end

local function attach(opts)
  local mappings = opts.attach_mappings
  opts.attach_mappings = function(prompt, map)
    -- Resolve only the selected result. A literal newline cannot travel
    -- through :edit, and creating a buffer for every candidate is expensive.
    local selected
    require("telescope.actions.set").edit:enhance({
      pre = function()
        selected = require("telescope.actions.state").get_selected_entry()
        if selected then
          selected.bufnr = vim.fn.bufadd(selected.path)
          -- The edit action passes col directly to nvim_win_set_cursor.
          selected.col = selected.col - 1
        end
      end,
      post = function()
        if selected then
          selected.col = selected.col + 1
        end
      end,
    })
    if mappings then
      return mappings(prompt, map)
    end
    return true
  end
end

local function todo(opts)
  -- Picker callbacks capture one invocation. Do not wrap the caller's mappings again on reuse.
  opts = vim.tbl_extend("force", {}, opts or {})
  opts.vimgrep_arguments = { Config.options.search.command }
  vim.list_extend(opts.vimgrep_arguments, Config.options.search.args)
  opts.search = Config.search_regex(opts.keywords)
  local json = Config.is_ripgrep()
  local cwd = vim.fn.fnamemodify(opts.cwd or ".", ":p")
  local windows = vim.fn.has("win32") == 1
  if json then
    table.insert(opts.vimgrep_arguments, "--json")
    opts.cwd = cwd
    if not opts.grep_open_files and not opts.search_dirs and (cwd:find("%$[%w_]") or cwd:match("^[/\\][/\\]")) then
      -- Telescope expands variables and folds repeated separators in cwd.
      -- Pass a literal root after its -- separator, with the pattern in -e.
      vim.list_extend(opts.vimgrep_arguments, { "-e", opts.search })
      opts.search, opts.cwd = cwd, nil
    end
    attach(opts)
  end

  opts.prompt_title = "Find Todo"
  opts.use_regex = true
  local entry_maker = make_entry.gen_from_vimgrep(opts)
  opts.entry_maker = function(line)
    local ret
    if json then
      local ok, file, row, col, text = pcall(match_event, line)
      if not ok or not file then
        -- Skip begin/end/summary and malformed events without holes in the finder's cache.
        return { valid = false }
      end
      local label = file:gsub("[\r\n\t]", { ["\r"] = "\\r", ["\n"] = "\\n", ["\t"] = "\\t" })
      ret = entry_maker(("%s:%d:%d:%s"):format(label, row, col, text))
      -- Never reparse the label. Keep the literal path for selection, previews and quickfix.
      ret.filename, ret.lnum, ret.col, ret.text = file, row, col, text
      local absolute = file:sub(1, 1) == "/" or (windows and (file:match("^%a:[/\\]") or file:sub(1, 1) == "\\"))
      ret.path = absolute and file or cwd .. file
      ret.label = label
    else
      ret = entry_maker(line)
    end
    ret.display = function(entry)
      local display = string.format("%s:%s:%s ", entry.label or entry.filename, entry.lnum, entry.col)
      local text = entry.text
      local start, finish, kw = Highlight.search_match(text, entry.col)

      local hl = {}

      if start then
        local icon = Config.options.keywords[kw].icon or " "
        display = icon .. " " .. display
        table.insert(hl, { { 0, #icon + 1 }, "TodoFg" .. kw })
        text = vim.trim(text:sub(start))

        -- Telescope measures spans in bytes from the start of the rendered row, including the icon.
        local width = finish - start
        local keyword_end = #display + 1 + width
        local text_end = #display + 1 + #text
        local padding = text:sub(width + 1, width + 1) == ":" and 1 or 0
        table.insert(hl, { { #display, keyword_end + padding }, "TodoBg" .. kw })
        if keyword_end < text_end then
          table.insert(hl, { { keyword_end, text_end }, "TodoFg" .. kw })
        end
        display = display .. " " .. text
      end

      return display, hl
    end
    return ret
  end
  pickers.grep_string(opts)
end

return telescope.register_extension({ exports = { ["todo-comments"] = todo, todo = todo } })
