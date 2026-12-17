# ✅ Todo Comments

This fork of [folke/todo-comments.nvim](https://github.com/folke/todo-comments.nvim) highlights comments
such as `TODO:`, `HACK:`, and `BUG:` in Neovim and lets you search for them across a project.

To run the fork from a checkout, find the code behind a command, or run the tests,
see the [contributor guide](CONTRIBUTING.md).

![image](https://user-images.githubusercontent.com/292349/118135272-ad21e980-b3b7-11eb-881c-e45a4a3d6192.png)

## ✨ Features

- **highlight** your todo comments in different styles
- recognize comments using Tree-sitter or Vim syntax
- configurable **signs**
- search project files or the current buffer in a **quickfix** or **location** list
- open todos in [Trouble](https://github.com/folke/trouble.nvim)
- search todos with [Telescope](https://github.com/nvim-telescope/telescope.nvim), [fzf-lua](https://github.com/ibhagwan/fzf-lua) or [Snacks](https://github.com/folke/snacks.nvim)

## ⚡️ Requirements

- Neovim 0.12.0 or newer (tested on 0.12 and 0.13)
- [ripgrep](https://github.com/BurntSushi/ripgrep) (`rg`) for the default list and project searches
- A [Nerd Font](https://www.nerdfonts.com/) for the default icons, or configure ASCII icons

Highlighting and jumps work with Neovim alone. The plugin runs searches with `vim.system()`.
Optional pickers have their own installation requirements. For example, Telescope uses Plenary.

## 📦 Installation

Install the plugin with your preferred package manager:

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "abhi-k9/todo-comments.nvim",
  opts = {},
}
```

## ⚙️ Configuration

Todo comes with the following defaults:

```lua
{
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
```

### Custom keywords

Use `alt` for additional spellings that share an icon, color and sign. Aliases are literal
strings, so punctuation such as the question mark in `CHECK?` needs no escaping.
An explicit keyword takes precedence over an alias of the same name.

```lua
require("todo-comments").setup({
  merge_keywords = false,
  keywords = {
    REVIEW = { icon = "R", color = "hint", alt = { "CHECK?" } },
  },
})
```

This recognizes `REVIEW:` and `CHECK?:`. Omit `merge_keywords = false` to keep the built-in
keywords too. Later `setup()` calls preserve earlier settings. With merging disabled, supplying
a new `keywords` table replaces the whole set.

### Jumping

Jumps stop at the beginning or end of the buffer by default. Set `search.wrap = true` to
continue from the opposite end. Pass `wrap` to either jump function to override it for one mapping.

```lua
vim.keymap.set("n", "]t", function()
  require("todo-comments").jump_next()
end, { desc = "Next todo comment" })

vim.keymap.set("n", "[t", function()
  require("todo-comments").jump_prev()
end, { desc = "Previous todo comment" })

-- Jump to a specific keyword or alias.
vim.keymap.set("n", "]w", function()
  require("todo-comments").jump_next({ keywords = { "WARN", "WARNING" }, wrap = true })
end, { desc = "Next warning comment" })
```

## 🚀 Usage

**Todo** matches on any text that starts with one of your defined keywords (or alt) followed by a colon:

- TODO: do something
- FIX: this should be fixed
- HACK: weird code warning

### Matching and highlighting

With `highlight.comments_only = true`, highlighting and jumps use the active Tree-sitter
highlighter or Vim syntax to identify comments. Project searches use a text pattern and may also find
keywords in strings and documentation.

The default buffer pattern picks the last matching keyword on a line. For example,
`local TODO = 0 -- TODO: check this` highlights the comment. The `highlight.max_line_len`
limit counts bytes. The default ripgrep search still returns matches on longer lines.

To include Markdown prose and recognize mixed-case keywords such as `FixMe:`, use the following settings.
The case option applies to highlighting, jumps, keyword filters and ripgrep searches.

```lua
require("todo-comments").setup({
  highlight = {
    comments_only_ft_override = { markdown = false },
    case_sensitive = false,
  },
})
```

Set `highlight.enable = false` for signs alone. Set `signs = false` too for search and jumps
without automatic buffer scanning. Individual keywords can still opt into signs with `signs = true`.

Closed folds render the header. Opening a fold highlights newly visible comments after the
configured `highlight.throttle` delay.

To match keywords without a colon, configure both patterns. Highlighting and jumps use Vim
regular expressions. Project search uses ripgrep syntax.

```lua
require("todo-comments").setup({
  highlight = { pattern = [[.*<(KEYWORDS)>]] },
  search = { pattern = [[\b(KEYWORDS)\b]] },
})
```

### Custom highlight patterns

The plugin uses Vim's very magic mode (`\v`). The first capture sets the span for highlighting
and the jump position. The first capture that matches a configured keyword or alias selects the
icon and color. Keep `(KEYWORDS)` in the pattern so your configuration supplies the spellings.

For example, the following buffer pattern includes the prefix in `#FIXME:` and `@TODO:`.
The outer capture selects `#FIXME`, the next one captures `#`, and the innermost one selects
`FIXME`. A jump lands on `#` and the sign uses the `FIX` icon.

```lua
require("todo-comments").setup({
  highlight = { pattern = [[.*((#|\@)(KEYWORDS))\s*:]] },
})
```

This changes highlighting and jumps only. Set `search.pattern` separately to narrow project
searches, for example to `[[(?:#|@)(KEYWORDS):]]`. In a list of highlight patterns the first
matching pattern wins.

### Search options

`:TodoQuickFix`, `:TodoLocList`, `:TodoFzfLua`, and `:TodoTelescope` accept a search directory
(`cwd`) and a comma-separated list of keywords (`keywords`). Matching is case-sensitive by default.
List aliases explicitly to include them. For example, this search includes both `FIX:` and `FIXME:`.

```vim
:TodoFzfLua cwd=~/projects/foobar keywords=FIX,FIXME
```

`:TodoQuickFix` and `:TodoLocList` also accept `current_buffer_only=true`. This searches a snapshot
of the invoking buffer, including unsaved edits and unnamed buffers. It takes precedence over `cwd`
and sends the text to ripgrep on standard input. An empty search does not open a list window.

The default search returns one result per matching line, at the first match for the requested
keywords. On a line containing `TODO: first FIX: second`, `keywords=TODO` jumps to `TODO` and
`keywords=FIX` jumps to `FIX`.

Starting another `:TodoQuickFix` stops the previous quickfix search, even from a different
window. A new `:TodoLocList` only cancels the previous location search in the same window.
Other windows, Trouble and pickers can keep searching. Cancelled searches leave the list
alone and produce no warnings.

Results open automatically only if the original tab, window and buffer have focus
when the search finishes. If you move away or close the list window, use `:copen` or
`:lopen` to see the results. Quickfix is global. Closing the file window discards
its pending location results. Wiping the target of a buffer search also discards its results.

If the active or newest list has changed when the search finishes, the pending results
are discarded. This keeps a newer compiler or diagnostic list active.
Otherwise the search adds a list at the end of history, preserving forward entries.
Use `open=false` to populate the list without opening a window. The same ownership
checks apply.

```vim
:TodoQuickFix current_buffer_only=true
:TodoLocList current_buffer_only=true keywords=TODO,FIXME open=false
```

### Filenames and custom commands

With ripgrep, quickfix, location lists and Trouble preserve literal filenames, including
`a:12:34:b.lua` and embedded newlines on POSIX. Telescope shows line breaks and tabs as
`\n` and `\t` in the label. Selecting the entry opens the original file. The fzf-lua and
Snacks integrations use their own grep backends.

The plugin recognizes `rg` and `rg.exe` by executable name, including absolute paths.
Keep the default output flags when adding search filters such as `--hidden` or `--glob`.
The plugin adds `--null` for list and Trouble searches and `--json` for Telescope. Avoid
flags that replace the output format, suppress filenames or change line and column fields.

Other commands receive your configured arguments unchanged, followed by the pattern and
search path (or `-` for a buffer). They should emit one `filename:line:column:text` record
per line, with one-based byte columns. This legacy format cannot distinguish a newline or
`:number:number:` inside a filename. Set `search.ripgrep = true` for a wrapper that supports
both ripgrep formats. Set it to `false` to force the legacy format.

### 🔎 `:TodoQuickFix`

This uses the quickfix list to show all todos in your project.

![image](https://user-images.githubusercontent.com/292349/118135332-bf9c2300-b3b7-11eb-9a40-1307feb27c44.png)

### 🔎 `:TodoLocList`

This opens project matches in the invoking window’s location list.

![image](https://user-images.githubusercontent.com/292349/118135332-bf9c2300-b3b7-11eb-9a40-1307feb27c44.png)

### 🚦 `:Trouble todo`

[Trouble](https://github.com/folke/trouble.nvim) groups matches by their primary keyword.
For example, the following filter includes `FIX` and its aliases such as `FIXME` and `BUG`.

```vim
:Trouble todo filter = {tag = {TODO,FIX}}
```

### 🔭 `:TodoTelescope`

Search project todos with Telescope after loading the extension.

```lua
require("telescope").load_extension("todo-comments")
```

![image](https://user-images.githubusercontent.com/292349/118135371-ccb91200-b3b7-11eb-9002-66af3b683cf0.png)

### 🔎 `:TodoFzfLua`

Search project todos with fzf-lua. From Lua, pass a directory and a list of keywords directly.

```lua
require("todo-comments.fzf").todo({ cwd = ".", keywords = { "TODO", "NOTE" } })
```

### Snacks picker

With Snacks and its picker enabled before todo-comments setup, open the picker from Lua.

```lua
Snacks.picker.todo_comments({ keywords = { "TODO", "FIXME" } })
```

<!-- markdownlint-disable-file MD033 -->
<!-- markdownlint-configure-file { "MD013": { "line_length": 120 } } -->
<!-- markdownlint-configure-file { "MD004": { "style": "sublist" } } -->
