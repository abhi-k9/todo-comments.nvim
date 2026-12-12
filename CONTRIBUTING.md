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
It stubs the fzf-lua picker and delivers search results out of order. With `rg` on your path it also
runs [search integration tests](tests/search.lua) for project files and unsaved buffers.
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
- [Matching tests](tests/matching.lua) run after a reset with the default pattern. They cover byte
  positions, changes to filetype exclusions, literal aliases and repeated setup calls.
