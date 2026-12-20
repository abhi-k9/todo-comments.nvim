local Util = require("todo-comments.util")

local M = {}
local installed = {}

-- Translate the documented comma-separated GUI styles without building Ex commands.
local function style(value)
  local attrs = {}
  for name in value:lower():gmatch("[^,%s]+") do
    if name ~= "none" then
      attrs[name == "inverse" and "reverse" or name] = true
    end
  end
  return attrs
end

local function resolve(options, name)
  if name:sub(1, 1) == "#" then
    return name
  end
  local colors = options.colors[name]
  for _, color in ipairs(type(colors) == "string" and { colors } or colors or {}) do
    if color:sub(1, 1) == "#" then
      return color
    end
    local group = Util.get_hl(color)
    if group and group.foreground then
      return group.foreground
    end
  end
  error("Todo: no color for " .. name)
end

local function current(name)
  return vim.api.nvim_get_hl(0, { name = name, link = true, create = false })
end

function M.apply(options)
  local normal = Util.get_hl("Normal") or {}
  local fg, bg = normal.foreground, normal.background
  if not fg and not bg then
    fg, bg = "#FFFFFF", "#000000"
  elseif not fg then
    fg = Util.maximize_contrast(bg, "#000000", "#FFFFFF")
  elseif not bg then
    bg = Util.maximize_contrast(fg, "#000000", "#FFFFFF")
  end

  local sign = Util.get_hl("SignColumn") or {}
  local text, label = style(options.gui_style.fg), style(options.gui_style.bg)
  local next_groups = {}
  local function define(name, attrs)
    -- Preserve explicit user and theme overrides, including links. Only
    -- replace a nonempty group if it still matches our last definition.
    local existing = current(name)
    if not next(existing) or vim.deep_equal(existing, installed[name]) then
      vim.api.nvim_set_hl(0, name, attrs)
      next_groups[name] = current(name)
    end
    installed[name] = nil
  end

  for kw, opts in pairs(options.keywords) do
    local color = resolve(options, opts.color or "default")
    local contrast = Util.maximize_contrast(color, fg, bg)
    define("TodoBg" .. kw, vim.tbl_extend("force", label, { bg = color, fg = contrast }))
    define("TodoFg" .. kw, vim.tbl_extend("force", text, { fg = color }))
    define("TodoSign" .. kw, { bg = sign.background, fg = color })
  end
  -- A replacement keyword set can retire groups from the previous setup.
  for name, previous in pairs(installed) do
    if vim.deep_equal(current(name), previous) then
      vim.api.nvim_set_hl(0, name, {})
    end
  end
  installed = next_groups
end

return M
