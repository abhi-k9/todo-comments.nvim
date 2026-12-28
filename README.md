# ✅ Todo Comments

This fork of [folke/todo-comments.nvim](https://github.com/folke/todo-comments.nvim) highlights comments
such as `TODO:`, `HACK:`, and `BUG:` in Neovim and lets you search for them across a project.

**Quick start** — call `require("todo-comments").setup()` once, then run
`:TodoQuickFix` in a project or `:TodoLocList current_buffer_only=true` in a draft.
Use `:help todo-comments.nvim.txt` for offline help.

The [contributor guide](CONTRIBUTING.md) covers a clean checkout, tests and benchmarks.
See [fork changes](https://github.com/abhi-k9/todo-comments.nvim/commits/main/) and
[upstream releases](https://github.com/folke/todo-comments.nvim/releases) for history.

## ⚡️ Requirements

- Neovim 0.12.0 or newer (tested on 0.12 and 0.13)
- [ripgrep](https://github.com/BurntSushi/ripgrep) (`rg`) for the default list and project searches
- A [Nerd Font](https://www.nerdfonts.com/) for the default icons, or configure ASCII icons

Highlighting and jumps work with Neovim alone. The plugin runs searches with `vim.system()`.
Optional pickers have their own installation requirements. For example, Telescope uses Plenary.

## 📦 Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim), `opts` calls setup for you.

```lua
{
  "abhi-k9/todo-comments.nvim",
  opts = {},
}
```

## ⚙️ Configuration

Pass just the settings you want to change. See [config.lua](lua/todo-comments/config.lua)
for all defaults. Run `:lua =require("todo-comments.config").options` after setup to
inspect the active settings. Commands and jumps are ready as soon as `setup()`
returns, including before `VimEnter`. Searches and redraws remain asynchronous.

| Keyword | Other spellings | Color |
| --- | --- | --- |
| FIX | FIXME, BUG, FIXIT, ISSUE | error |
| TODO | | info |
| HACK | | warning |
| WARN | WARNING, XXX | warning |
| PERF | OPTIM, PERFORMANCE, OPTIMIZE | default |
| NOTE | INFO | hint |
| TEST | TESTING, PASSED, FAILED | test |

- Signs default to `signs = true` and `sign_priority = 8`. Set `signs` on a keyword
  to override the global setting. Use `icon = "!"` for a plain text sign.
- Each keyword accepts a hex color or a name from `colors`. Named colors use the
  first available highlight foreground or hex fallback in their list.
- `highlight.before`, `highlight.keyword` and `highlight.after` default to `""`,
  `"wide"` and `"fg"`. Use `"fg"`, `"bg"` or `""` to color text, fill the background
  or skip a region. A keyword can also use `"wide_fg"`, `"wide_bg"` or `"wide"`
  (wide background) to include adjacent text.
- `gui_style.fg` defaults to `"NONE"` and `gui_style.bg` to `"BOLD"`. Combine styles
  with commas, for example `"bold,italic"`. The plugin respects custom highlight
  groups and links such as `:highlight link TodoFgTODO Special`.
- Multiline highlighting is on by default. `highlight.multiline_pattern` is a Lua
  pattern (`"^."`) tested from the keyword column on the next line.
  `highlight.multiline_context` controls how many nearby rows to recheck (10).
  `highlight.exclude` lists filetypes to skip. Redraws are throttled to 200 ms.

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

Use `require("todo-comments").disable()` to clear highlights and signs, then
`enable()` on the same module to resume. `reset()` cancels pending list searches
and restores default settings, including highlighting. Existing picker references
continue to work.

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

By default a marker is a configured keyword or alias followed by a colon.

- TODO: do something
- FIX: this should be fixed
- HACK: weird code warning

### Matching and highlighting

After an edit, wait for the highlight throttle before inspecting signs.
If a syntax check sees the text change mid-pass, the next redraw checks
the edited rows again. Jump columns and highlight ranges use byte offsets.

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
:TodoQuickFix cwd=src keywords=FIX,FIXME
:TodoFzfLua cwd=src keywords=FIX,FIXME
```

`:TodoQuickFix` and `:TodoLocList` also accept `current_buffer_only=true`. This searches a snapshot
of the invoking buffer, including unsaved edits and unnamed buffers. It takes precedence over `cwd`
and sends the text to ripgrep on standard input.

No matches produce an empty list without opening a window. If the command fails,
the plugin reports the error and keeps any valid matches. A failure without usable
matches leaves the previous list intact. Check `:echo executable('rg')` if ripgrep
is missing from Neovim's path.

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
When adding filters to `search.args`, keep the default output flags. For example, to
include hidden files but skip Git metadata, pass the following options to `setup()`.

```lua
require("todo-comments").setup({
  search = {
    args = {
      "--color=never", "--no-heading", "--with-filename", "--line-number", "--column",
      "--hidden", "--glob", "!.git",
    },
  },
})
```

Ripgrep still respects ignore files.
The plugin adds `--null` for list and Trouble searches and `--json` for Telescope. Avoid
flags that replace the output format, suppress filenames or change line and column fields.

Other commands receive your configured arguments unchanged, followed by the pattern and
search path (or `-` for a buffer). They should emit one `filename:line:column:text` record
per line, with one-based byte columns. This legacy format cannot distinguish a newline or
`:number:number:` inside a filename. Set `search.ripgrep = true` for a wrapper that supports
both ripgrep formats. Set it to `false` to force the legacy format.

### Lists

Use `:TodoQuickFix` for a project-wide list shared across tabs, or `:TodoLocList`
for a list local to the invoking window. Navigate with `:cnext` and `:cprevious`
or `:lnext` and `:lprevious` respectively.

### 🚦 `:Trouble todo`

[Trouble](https://github.com/folke/trouble.nvim) groups matches by their primary keyword.
`:TodoTrouble` forwards arguments to `:Trouble todo`.
For example, the following filter includes `FIX` and its aliases such as `FIXME` and `BUG`.

```vim
:Trouble todo filter = {tag = {TODO,FIX}}
```

### 🔭 `:TodoTelescope`

Search project todos with [Telescope](https://github.com/nvim-telescope/telescope.nvim)
after loading the extension.

```lua
require("telescope").load_extension("todo-comments")
```

### 🔎 `:TodoFzfLua`

Search project todos with [fzf-lua](https://github.com/ibhagwan/fzf-lua). From Lua,
pass a directory and a list of keywords directly.

```lua
require("todo-comments.fzf").todo({ cwd = ".", keywords = { "TODO", "NOTE" } })
```

### Snacks picker

Enable [Snacks](https://github.com/folke/snacks.nvim) and its picker before setup,
then open the picker from Lua.

```lua
Snacks.picker.todo_comments({ keywords = { "TODO", "FIXME" } })
```
