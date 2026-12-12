---@diagnostic disable: inject-field
local Config = require("todo-comments.config")
local Highlight = require("todo-comments.highlight")

---@module 'snacks'

local M = {}

---@class snacks.picker.todo.Config: snacks.picker.grep.Config
---@field keywords? string[]

-- Snacks strips grep's highlighting from item.line and uses zero-based columns.
---@type snacks.picker.todo.Config|{}
M.source = {
  finder = "grep",
  live = false,
  supports_live = true,
  search = function(picker)
    local opts = picker.opts --[[@as snacks.picker.todo.Config]]
    return Config.search_regex(opts.keywords)
  end,
  ---@param item snacks.picker.Item
  ---@param picker snacks.Picker
  format = function(item, picker)
    local a = Snacks.picker.util.align
    local col = item.line and item.pos and item.pos[2] and item.pos[2] + 1
    local _, _, kw = Highlight.search_match(item.line or item.text, col)
    local ret = {} ---@type snacks.picker.Highlights
    if kw then
      local icon = vim.tbl_get(Config.options.keywords, kw, "icon") or ""
      ret[#ret + 1] = { a(icon, 2), "TodoFg" .. kw }
      ret[#ret + 1] = { a(kw, 6, { align = "center" }), "TodoBg" .. kw }
      ret[#ret + 1] = { " " }
    end
    return Snacks.picker.highlight.extend(ret, Snacks.picker.format.file(item, picker))
  end,
  preview = function(ctx)
    Snacks.picker.preview.file(ctx)
    -- The floating preview needs an explicit attachment after its file buffer is ready.
    Highlight.attach(ctx.preview.win.win, true)
  end,
}

---@param opts snacks.picker.todo.Config
function M.pick(opts)
  return Snacks.picker.pick("todo_comments", opts)
end

return M
