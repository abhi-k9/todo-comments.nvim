local Config = require("todo-comments.config")
local Highlight = require("todo-comments.highlight")
local Util = require("todo-comments.util")

local M = {}

--- Convert ripgrep's filename:line:column:text records into quickfix-compatible items.
--- Keep the 1-based location from grep. Reuse the buffer matcher for the displayed
--- text and canonical tag so lists and Trouble can apply the same keyword styles.
function M.process(lines)
  local results = {}
  for _, line in pairs(lines) do
    local file, row, col, text = line:match("^(.+):(%d+):(%d+):(.*)$")
    if file then
      local item = {
        filename = file,
        lnum = tonumber(row),
        col = tonumber(col),
        line = text,
      }

      local start, finish, kw = Highlight.match(text)

      if start then
        kw = Config.keywords[kw] or kw
        item.tag = kw
        item.text = vim.trim(text:sub(start))
        item.message = vim.trim(text:sub(finish + 1))
        table.insert(results, item)
      end
    end
  end
  return results
end

--- Search the requested directory with Plenary and deliver parsed items on Neovim's main loop.
function M.search(cb, opts)
  opts = opts or {}
  opts.cwd = opts.cwd or "."
  opts.cwd = vim.fn.fnamemodify(opts.cwd, ":p")
  opts.disable_not_found_warnings = opts.disable_not_found_warnings or false
  if not Config.loaded then
    Util.error("todo-comments isn't loaded. Did you run setup()?")
    return
  end

  local command = Config.options.search.command

  if vim.fn.executable(command) ~= 1 then
    Util.error(command .. " was not found on your path")
    return
  end

  local ok, Job = pcall(require, "plenary.job")
  if not ok then
    Util.error("search requires https://github.com/nvim-lua/plenary.nvim")
    return
  end

  -- Build a fresh argument list per search so the regex and path never leak into the next job.
  local args = {}
  vim.list_extend(args, Config.options.search.args)
  vim.list_extend(args, { Config.search_regex(opts.keywords), opts.cwd })

  Job:new({
    command = command,
    args = args,
    on_exit = vim.schedule_wrap(function(j, code)
      -- ripgrep distinguishes an empty result (1) from a search error (2).
      if code == 2 then
        local error = table.concat(j:stderr_result(), "\n")
        Util.error(command .. " failed with code " .. code .. "\n" .. error)
      end
      if code == 1 and opts.disable_not_found_warnings ~= true then
        Util.warn("no todos found")
      end
      local lines = j:result()
      cb(M.process(lines))
    end),
  }):start()
end

-- Older callers can pass a single Ex-style option string. The current commands pass a table.
local function parse_opts(opts)
  if not opts or type(opts) ~= "string" then
    return opts
  end
  return {
    keywords = opts:match("keywords=(%S*)"),
    cwd = opts:match("cwd=(%S*)"),
  }
end

function M.setqflist(opts)
  M.setlist(opts)
end

function M.setloclist(opts)
  M.setlist(opts, true)
end

function M.setlist(opts, use_loclist)
  opts = parse_opts(opts) or {}
  -- Location lists belong to the invoking window, which may close or lose focus during the search.
  local owner = vim.api.nvim_get_current_win()
  M.search(function(results)
    if use_loclist then
      if not vim.api.nvim_win_is_valid(owner) then
        return
      end
      vim.fn.setloclist(owner, {}, " ", { title = "Todo", id = "$", items = results })
    else
      vim.fn.setqflist({}, " ", { title = "Todo", id = "$", items = results })
    end
    if opts.open ~= false then
      if not use_loclist then
        vim.cmd([[copen]])
      elseif owner == vim.api.nvim_get_current_win() then
        vim.cmd([[lopen]])
      else
        vim.api.nvim_win_call(owner, function()
          vim.cmd([[lopen]])
        end)
      end
    end
    local list = use_loclist and vim.fn.getloclist(owner, { winid = 0 }) or vim.fn.getqflist({ winid = 0 })
    if list.winid ~= 0 then
      Highlight.attach(list.winid, true)
    end
  end, opts)
end

return M
