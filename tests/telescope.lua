-- Keep the normal test suite independent of optional pickers. Capture the
-- finder options and drive the same entry maker used by grep_string.
local config = require("todo-comments.config")
local original = config.options.search
local picker
package.loaded.telescope = {
  register_extension = function(spec)
    return spec.exports
  end,
}
package.loaded["telescope.make_entry"] = {
  gen_from_vimgrep = function()
    return function(line)
      return { value = line }
    end
  end,
}
package.loaded["telescope.builtin"] = {
  grep_string = function(opts)
    picker = opts
  end,
}
local extension = require("telescope._extensions.todo-comments")
local cwd = vim.fn.fnamemodify(".", ":p")
local opts = { cwd = cwd, keywords = { "TODO" } }
local saved = vim.deepcopy(opts)
extension.todo(opts)
extension.todo(opts)
assert(vim.deep_equal(opts, saved), "picker setup modified reusable options")
assert(vim.tbl_contains(picker.vimgrep_arguments, "--json"))
assert(not vim.tbl_contains(original.args, "--json"))
local make = picker.entry_maker
for _, line in ipairs({ "{", '{"type":"begin"}', '{"type":"match","data":{}}', '{"type":"summary"}' }) do
  assert(make(line).valid == false)
end

local file = "a:12:34:\nb.lua"
local text = "-- λ TODO: first FIXME: second"
local entry = make(vim.json.encode({
  type = "match",
  data = {
    path = { bytes = vim.base64.encode(file) },
    lines = { bytes = vim.base64.encode(text .. "\r\n") },
    line_number = 8,
    submatches = { { start = 6 }, { start = 18 } },
  },
}))
assert(entry.filename == file and entry.path == cwd .. file)
assert(entry.text == text and entry.col == 7 and entry.lnum == 8)
local label, hl = entry:display()
assert(not label:find("\n", 1, true) and hl[1][2] == "TodoFgTODO")

config.options.search = { command = "custom", args = { "-x" }, pattern = original.pattern }
extension.todo({})
assert(vim.deep_equal(picker.vimgrep_arguments, { "custom", "-x" }))
assert(picker.entry_maker("x:1:1:TODO: custom").value == "x:1:1:TODO: custom")
config.options.search = original
package.loaded.telescope = nil
package.loaded["telescope.make_entry"] = nil
package.loaded["telescope.builtin"] = nil
package.loaded["telescope._extensions.todo-comments"] = nil
