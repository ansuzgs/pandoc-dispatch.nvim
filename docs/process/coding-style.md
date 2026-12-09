# Coding style

The rules here are the ones the existing code already follows. When in
doubt, imitate the module you are editing.

## Formatting

- Lua 5.1 / LuaJIT, as embedded in Neovim. Nothing from 5.2+ (`goto`,
  `//`, `<const>`).
- Two-space indentation, no tabs, LF endings, final newline
  (`.editorconfig`). Keep lines under about 100 columns.
- Single quotes for strings, unless the string contains one.
- `local M = {}` at the top, `return M` at the end. Module-private
  functions are `local function`, and must be defined before the first
  function that uses them (Lua resolves locals at compile time).
- No formatter is enforced. Do not reformat code you are not otherwise
  changing; a diff should show the change and nothing else.

## Purity

- A pure module (`argv`, `diagnose`, `fsm`, `render`, `targets`,
  `defaults`, `formats`) must not mention `vim`, nor use `io`, `os`,
  `require` or `print`. The test runner enforces this
  ([testing.md](../testing.md)). Take what you need as an argument.
- Functions do not modify their arguments. Return new tables, and copy
  tables you hand out if the caller might keep them (`fsm` copies the
  toggles it puts in an action).
- Prefer returning `nil, err` to throwing. Throwing is reserved for
  programming errors; anything the user can cause becomes a message.

## The shell

- Read `vim.g.pandoc_dispatch` only through `config.get()`, and only once
  per action. Pass the result down.
- Anything that touches buffers, windows or the quickfix list from a
  process callback must run outside the fast event (`job` already
  schedules `on_done`).
- Never block the editor waiting for pandoc. The only synchronous calls
  are short queries (`--version`, `--list-output-formats`) with a 5 s
  ceiling.
- No default key mappings, no autocommands at startup, no work in
  `plugin/` beyond defining the command and the `<Plug>` mappings.

## Contracts and comments

The header of each module states its contract as numbered rules (see
[architecture.md](../architecture.md#contracts-and-rule-ids)). When you
change behaviour:

1. change the rule (or add one with the next free number);
2. change or add the test that names it;
3. change the code.

All three go in the same commit. A rule nobody tests is a wish, and a
test that matches no rule is hard to judge in review.

Comments explain **why**, not what. Good comments in this code base say
what would break without the line:

```lua
-- 15 (SIGTERM), not 9: pandoc can clean up its temporaries (LaTeX).
handle:kill(15)
```

```lua
running[buf] = nil -- ALWAYS and first: success, failure, timeout or cancelled
```

Write a comment when you had to think, when you tried the obvious thing
and it failed, or when a value comes from an experiment ("checked with
pandoc 3.7"). Do not narrate the code line by line.

Use `---@param` / `---@return` annotations for functions that cross module
boundaries, and the types in `types.lua`. `make check` must stay clean;
silence a LuaLS diagnostic only with a reason:

```lua
---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
```

## Language

- Everything is **English**: code, identifiers, comments, tests,
  documentation and user-facing text (menu, notifications, quickfix
  entries, health check). `test_language.lua` enforces it for string
  literals. Write messages the way a person would say them, in lower case
  unless they are titles, and keep them short.
- Notifications start with `pandoc-dispatch: ` (the `notify` helper in
  `init.lua` adds it) and use the right level: ERROR when nothing happened
  because of a problem, WARN when something was refused or degraded, INFO
  for answers to a request ("no previous export in this buffer…").
- An error message says what to do next when there is something to do:
  `pandoc not found: … (see :checkhealth pandoc_dispatch)`.

Changing a message is a behaviour change: tests compare against it, and
the vimdoc may quote it.

## Tests

- One test file per module, named after it.
- Test names say what is expected, with a number to fix the order:
  `test_05_toc_in_html_adds_standalone`, `test_5e_07_error_respects_a_foreign_list`.
- Prefer tables of cases for pure modules.
- Use real pandoc output for fixtures; do not write stderr by hand when
  pandoc can produce it.
- Every assertion message should let a reader understand the failure
  without opening the test: `'the result goes on the RIGHT'`.

## Documentation

- User-visible changes update `doc/pandoc-dispatch.txt`. It is a vimdoc
  file: 78 columns, tags `*pandoc-dispatch-…*`, links `|…|`, and the
  modeline on the last line. `make test T=doc` checks most of this.
- The README stays short. Details belong in the vimdoc.
- Internal changes that alter how the pieces fit update `docs/`.
- `CHANGELOG.md` gets a line under *Unreleased* for anything a user would
  notice.
