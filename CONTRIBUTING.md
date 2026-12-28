# Developing todo-comments.nvim

## Try the local checkout

Run these commands with Neovim on your path. The plugin is written in Lua and can run directly from the checkout.

```sh
git clone https://github.com/abhi-k9/todo-comments.nvim.git
cd todo-comments.nvim
nvim --clean --cmd 'lua vim.opt.runtimepath:prepend(vim.fn.getcwd())' -c 'lua require("todo-comments").setup()'
```

The absolute runtime path keeps the plugin available after a directory change.
In the empty buffer, create a sample and jump to its marker.

```vim
:setfiletype lua
:call setline(1, ['local x = 1', '-- TODO: local check'])
:lua vim.treesitter.start(0, "lua")
:lua require("todo-comments").jump_next()
```

The cursor should land on `TODO` on line 2. With ripgrep installed, run
`:TodoQuickFix current_buffer_only=true` to find the same draft. No plugin
manager or network access is needed once you have the checkout. Restart
Neovim to load edited modules. When testing startup, issue the command
immediately after `setup()`. Waiting for `VimEnter` can hide a first-use failure.
For reports, use synthetic examples and
include only the relevant options, versions and redacted error text.

## Run the regression suite

Use a Neovim build with the bundled Lua Tree-sitter parser. The minimum is 0.12.0.
Run the suite on both 0.12 and 0.13 when changing Neovim API calls.

```sh
./scripts/test
```

The runner exits silently on success and prints the failed assertion on error.
To select a particular binary, run `NVIM=/path/to/nvim ./scripts/test`.
The suite exercises real buffers, folds, split windows, extmarks and syntax highlighting.
The [lifecycle tests](tests/lifecycle.lua) cover setup, reset, colors and hidden buffers.
The suite stubs the fzf-lua picker. The [cancellation tests](tests/cancellation.lua) control process exit
and callback ordering, including results already queued on Neovim's main loop. With `rg` on your
path the suite also runs [search integration tests](tests/search.lua) for project files and unsaved buffers.
For changes to an integration, also try the affected command with that plugin installed.

### Compare jump and redraw performance

Run the same [benchmark](tests/benchmark.lua) from each checkout with the same Neovim binary.
It reports the median of five runs, with no pass or fail threshold for speed.

```sh
nvim -u NONE -i NONE -n -l tests/benchmark.lua
```

One jump workload has a colon only on the target line. The other forces a full match attempt on
every line. The redraw workloads check that updating 20 individual rows retains all 5,000
signs and measure 100 redraw checks with 500 hidden buffers.

### Compare project search performance

Run the [search benchmark](tests/benchmark_search.lua) from this checkout. Pass a separate
checkout of the baseline and the number of pairs. The following example compares against
the last revision that split ripgrep output on colons.

```sh
git worktree add --detach ../todo-baseline 151b61c3f0cd3d38ae3c1e6a9583a97980f8b0ea
nvim -u NONE -i NONE -n -l tests/benchmark_search.lua ../todo-baseline 9
git worktree remove ../todo-baseline
```

The benchmark creates the same 20, 1,600 and 20,000 matches for both versions. After a warmup,
each pair alternates the order of fresh Neovim processes. Each JSON line identifies checkout 1
(baseline) or 2 (current). The values are process time including capture, parsing time, time to a
populated quickfix list (all in ms), Lua allocation during parsing with GC paused (MiB), Neovim
resident memory after list creation (MiB), time to request cancellation (ms) and stdout bytes.
The quickfix measurement runs a separate search and polls the list every millisecond.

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
revision, verifies the StyLua archive and checks help and debug calls. It tests both
Neovim versions with ripgrep. The workflow has read-only access. Use a scoped pull request title with a lowercase
description such as `fix(search): preserve the invoking window`.

## Find the code for a change

| When working on… | Start here |
| --- | --- |
| Setup, defaults or aliases | [init.lua](lua/todo-comments/init.lua) exposes the public API. [config.lua](lua/todo-comments/config.lua) maps aliases to keywords, compiles patterns and defines signs. |
| Buffer highlighting | [highlight.lua](lua/todo-comments/highlight.lua) watches buffers and parsers. Edits invalidate cached rows. A decoration provider schedules a throttled redraw for newly visible rows. Each window can have different closed folds. |
| Cursor navigation | [jump.lua](lua/todo-comments/jump.lua) reuses the buffer matcher and comment detection. It reads rows in batches and wraps at most once. Filters distinguish aliases from their canonical keyword. |
| Project search and lists | [plugin/todo.lua](plugin/todo.lua) registers Ex commands. [search.lua](lua/todo-comments/search.lua) runs the search with `vim.system()`, parses matches and delivers them to quickfix, a location list or Trouble. |
| Picker results | [fzf-lua](lua/todo-comments/fzf.lua), [Snacks](lua/todo-comments/snacks.lua) and [Telescope](lua/telescope/_extensions/todo-comments.lua) pass a search pattern to their pickers. Trouble consumes parsed results through its [v2 provider](lua/trouble/providers/todo.lua) or [v3 source](lua/trouble/sources/todo.lua). |
| Color contrast | [colors.lua](lua/todo-comments/colors.lua) updates plugin-owned groups. [util.lua](lua/todo-comments/util.lua) reads linked theme colors and compares contrast. |
| A regression | [tests/regression.lua](tests/regression.lua) sets up the plugin in a headless session. Add an assertion near the case that exercises the same behavior. |

## Matching and positions

In [matching.lua](tests/matching.lua), change the text during a syntax
lookup to test invalidation. Check the row cache as well as signs. A clean
cache entry can hide a new marker even when no old extmark was painted.

- Default ripgrep list searches read a filename through its NUL terminator, then parse only the
  metadata and text up to LF. Text-mode CRLF normalization would corrupt POSIX filenames.
  [Path tests](tests/paths.lua) follow actual quickfix and location-list entries after a directory
  change and check the selected file, contents and cursor. Custom commands keep vimgrep output.
- Telescope delivers one line at a time. Use ripgrep JSON events here so filename newlines are
  escaped before splitting. Keep the label separate from the literal path. The picker uses a
  one-based column for export and a zero-based column during the edit action.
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
A completed job calls `callback(items)` or `callback(items, true)` for a failed process
or invalidated snapshot. Keep partial matches. A failed job with no usable output
leaves list history alone. Exit code 1 is a normal empty ripgrep search.

The list commands track one cancellation function for global quickfix and one per location-list
owner. The location-list view shares its file window's job. Reset cancels those jobs and
restores defaults in the same modules. Keeping module identity lets existing pickers use
the current settings and avoids duplicate observers. Trouble owns its searches independently.

At launch and delivery, compare the ID and `changedtick` of the active and last lists.
An in-place replacement can keep its ID. A new list followed by `:colder` can leave the active
list unchanged. Either conflict discards the result without writing to history. An unchanged
destination gets a new entry at `nr = "$"`, even if the user started on an older entry.

Window focus controls opening separately from list updates. Check the original tab, window,
buffer and list view at delivery. A closed file window invalidates its location list.
Global quickfix can still receive project results in the background.
[Ownership tests](tests/ownership.lua) hold real ripgrep output until after a window or list
change, then check the scheduled callback's effects on history, contents and focus.
