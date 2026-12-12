local has_telescope, telescope = pcall(require, "telescope")

if not has_telescope then
  error("This plugin requires nvim-telescope/telescope.nvim")
end

local Config = require("todo-comments.config")
local Highlight = require("todo-comments.highlight")
local make_entry = require("telescope.make_entry")
local pickers = require("telescope.builtin")

local function todo(opts)
  opts = opts or {}
  opts.vimgrep_arguments = { Config.options.search.command }
  vim.list_extend(opts.vimgrep_arguments, Config.options.search.args)

  opts.search = Config.search_regex(opts.keywords)
  opts.prompt_title = "Find Todo"
  opts.use_regex = true
  -- Keep Telescope's vimgrep entry so selection and previews use the original file position.
  -- Override its display function to return the rendered label and its highlight spans.
  local entry_maker = make_entry.gen_from_vimgrep(opts)
  opts.entry_maker = function(line)
    local ret = entry_maker(line)
    ret.display = function(entry)
      local display = string.format("%s:%s:%s ", entry.filename, entry.lnum, entry.col)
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
