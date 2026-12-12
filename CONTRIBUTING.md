# Developing todo-comments.nvim

## Try the local checkout

Run these commands with Neovim on your path. The plugin is written in Lua and can run directly from the checkout.

```sh
git clone https://github.com/abhi-k9/todo-comments.nvim.git
cd todo-comments.nvim
nvim --clean --cmd 'set runtimepath^=.' -c 'lua require("todo-comments").setup()' lua/todo-comments/config.lua
```

From the top of the file, run `:lua require("todo-comments").jump_next()`.
The cursor should land on the `TODO` in the comment above the defaults table.
The `--cmd` puts this checkout on the runtime path before Neovim loads plugin commands.
Restart with the same command after editing a module so Neovim loads your changes.

## Run the regression suite

Use a Neovim build with the bundled Lua Tree-sitter parser. The minimum is 0.12.0.
Run the suite on both 0.12 and 0.13 when changing Neovim API calls.

```sh
./scripts/test
```

The runner exits silently on success and prints the failed assertion on error.
To select a particular binary, run `NVIM=/path/to/nvim ./scripts/test`.
The suite exercises real buffers, folds, split windows, extmarks and syntax highlighting.
It stubs the fzf-lua picker. The [cancellation tests](tests/cancellation.lua) control process exit
and callback ordering, including results already queued on Neovim's main loop. With `rg` on your
path the suite also runs [search integration tests](tests/search.lua) for project files and unsaved buffers.
For changes to an integration, also try the affected command with that plugin installed.
For an end-to-end search, put `rg` on your path and run `:TodoQuickFix` or `:TodoLocList` in the clean session above.

### Compare jump and redraw performance

Run the same [benchmark](tests/benchmark.lua) from each checkout with the same Neovim binary.
It reports the median of five runs, with no pass or fail threshold for speed.

```sh
nvim -u NONE -i NONE -n -l tests/benchmark.lua
```

One jump workload has a colon only on the target line. The other forces a full match attempt on
every line. The redraw workload checks that updating 20 individual rows retains all 5,000 signs.

## Update help and check a pull request

Edit [README.md](README.md) first. With Pandoc installed and a checkout of
[panvimdoc](https://github.com/kdheepak/panvimdoc) next to this repository, run the following
commands from the plugin root.

```sh
PANVIMDOC=../panvimdoc/panvimdoc.sh ./scripts/docs
stylua --check lua plugin tests
git diff --check
```

If `panvimdoc.sh` is on your path, `./scripts/docs` finds it automatically. Commit the regenerated
`doc/todo-comments.nvim.txt` with the README. [CI](.github/workflows/ci.yml) pins the panvimdoc
revision, checks for help drift and debug calls, and runs the suite with ripgrep on both Neovim
versions. The workflow has read-only access. Use a scoped pull request title with a lowercase
description such as `fix(search): preserve the invoking window`.

## Find the code for a change

| When working on… | Start here |
| --- | --- |
| Setup, defaults or aliases | [init.lua](lua/todo-comments/init.lua) exposes the public API. [config.lua](lua/todo-comments/config.lua) maps aliases to keywords and builds patterns, colors and signs. |
| Buffer highlighting | [highlight.lua](lua/todo-comments/highlight.lua) watches buffers and parsers. Edits invalidate cached rows. A decoration provider schedules a throttled redraw for newly visible rows. Each window can have different closed folds. |
| Cursor navigation | [jump.lua](lua/todo-comments/jump.lua) reuses the buffer matcher and comment detection. It reads rows in batches and wraps at most once. Filters distinguish aliases from their canonical keyword. |
| Project search and lists | [plugin/todo.lua](plugin/todo.lua) registers Ex commands. [search.lua](lua/todo-comments/search.lua) runs the search with `vim.system()`, parses matches and delivers them to quickfix, a location list or Trouble. |
| Picker results | [fzf-lua](lua/todo-comments/fzf.lua), [Snacks](lua/todo-comments/snacks.lua) and [Telescope](lua/telescope/_extensions/todo-comments.lua) pass a search pattern to their pickers. Trouble consumes parsed results through its [v2 provider](lua/trouble/providers/todo.lua) or [v3 source](lua/trouble/sources/todo.lua). |
| Color contrast | [util.lua](lua/todo-comments/util.lua) reads highlight groups and chooses a readable foreground for each keyword background. |
| A regression | [tests/regression.lua](tests/regression.lua) sets up the plugin in a headless session. Add an assertion near the case that exercises the same behavior. |

## Matching and positions

- Buffer highlights and jumps use Vim regular expressions and can check the syntax at a match.
  List searches use a ripgrep expression over files on disk or a buffer snapshot passed on stdin.
  Buffer results use the original buffer number so a window switch cannot redirect the match.
  When changing what counts as a keyword, check both patterns in `config.lua`.
- `Highlight.match` returns the matched spelling and `Highlight.search_match` returns its primary keyword.
  Both use 1-based byte positions with an exclusive end. Use the column from ripgrep when formatting
  results so a later keyword on the same line cannot override a filter.
- Extmarks use zero-based rows and byte columns. The highlight namespace and sign group share the
  same row boundaries. Clear just that range in each namespace when repainting.
- Simple keyword captures use compiled Vim expressions with explicit byte boundaries. For complex
  patterns, `matchlist()` supplies the capture text. When the same span occurs twice, the matcher
  asks Vim for the position of the first capture using `\zs`. [Matching tests](tests/matching.lua)
  exercise nested groups, repeated text, literal aliases, filetype changes and repeated setup calls.

## Search lifetime

`Search.search(callback, opts)` returns a cancellation function when a process starts.
Calling it more than once is safe. It sends SIGTERM to a running job and discards any queued
output before notifications, parsing or callback delivery. A failed launch returns `nil`.

The list commands track one cancellation function for quickfix and one per location-list window.
Reset cancels those jobs before unloading the modules. Direct callers such as Trouble own their
searches independently.
