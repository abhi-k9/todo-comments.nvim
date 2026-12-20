-- Use one buffer across resets. A duplicate observer would keep the old
-- configuration reachable until the last buffer using it is wiped.
local api = vim.api
local config = require("todo-comments.config")
local highlight = require("todo-comments.highlight")
local todo = require("todo-comments")
local function settle()
  local done = false
  vim.schedule(function()
    done = true
  end)
  assert(vim.wait(1000, function()
    return done and config.loaded
  end))
end

local original = api.nvim_get_current_buf()
local buf = api.nvim_create_buf(true, false)
local attach, count = api.nvim_buf_attach, 0
api.nvim_buf_attach = function(id, ...)
  if id == buf then
    count = count + 1
  end
  return attach(id, ...)
end
local group = api.nvim_create_augroup("Todo", {})
api.nvim_create_autocmd("User", { group = group, pattern = "UserTodo", callback = function() end })
api.nvim_set_current_buf(buf)
highlight.attach()
for _ = 1, 4 do
  local timer = highlight.timer
  todo.reset()
  settle()
  assert(timer:is_closing() and timer ~= highlight.timer)
end
api.nvim_buf_attach = attach
assert(count == 1)
assert(#api.nvim_get_autocmds({ group = group }) == 1)
api.nvim_del_augroup_by_id(group)

local function group_info(name)
  return api.nvim_get_hl(0, { name = name, link = true, create = false })
end
local review = { color = "#112233", icon = "R" }
todo.setup({ keywords = { REVIEW = review, OTHER = { icon = "O" } } })
review.color = "#fedcba"
settle()
assert(group_info("TodoFgREVIEW").fg == 0x112233)
api.nvim_set_hl(0, "TodoSignREVIEW", { link = "Comment" })
todo.setup({ gui_style = { fg = "BOLD,italic" }, keywords = { REVIEW = { color = "#abcdef" } } })
settle()
local fg = group_info("TodoFgREVIEW")
assert(fg.fg == 0xabcdef and fg.bold and fg.italic)
assert(group_info("TodoSignREVIEW").link == "Comment")
api.nvim_set_hl(0, "TodoFgREVIEW", {})
api.nvim_exec_autocmds("ColorScheme", {})
assert(group_info("TodoFgREVIEW").fg == 0xabcdef)
assert(#vim.fn.sign_getdefined("todo-sign-REVIEW") == 1)
vim.fn.sign_define("todo-sign-OTHER", { text = "!", texthl = "Comment" })
config.options.search.command = "temporary"
todo.reset()
settle()
assert(config.options.search.command == "rg")
assert(not next(group_info("TodoFgREVIEW")) and group_info("TodoSignREVIEW").link == "Comment")
assert(#vim.fn.sign_getdefined("todo-sign-REVIEW") == 0)
assert(vim.fn.sign_getdefined("todo-sign-OTHER")[1].texthl == "Comment")
vim.fn.sign_undefine("todo-sign-OTHER")
api.nvim_set_hl(0, "TodoSignREVIEW", {})

-- Dirty rows in a hidden buffer must wait until a window shows it again.
todo.setup({ highlight = { comments_only = false, throttle = 10000 } })
settle()
api.nvim_set_current_buf(original)
api.nvim_buf_set_lines(buf, 0, -1, false, { "TODO: hidden" })
highlight._update()
assert(not highlight.state[buf].valid[0])
api.nvim_set_current_buf(buf)
vim.cmd("redraw")
highlight._update()
assert(highlight.state[buf].valid[0] and #api.nvim_buf_get_extmarks(buf, config.ns, 0, -1, {}) > 0)
api.nvim_buf_delete(buf, { force = true })
assert(not highlight.bufs[buf] and not highlight.state[buf])
todo.reset()
settle()
