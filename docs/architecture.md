# Architecture

pandoc-dispatch is about 2,800 lines of Lua, a good part of them comments, and has no dependencies. It is
built as a **pure core** surrounded by a **thin impure shell**. Most of the
logic (building the pandoc command, the menu, reading pandoc's errors) is in
plain functions that take data and return data, and these functions are
tested without Neovim's API.

## Source tree

```
plugin/pandoc_dispatch.lua      :PandocDispatch, <Plug> mappings (loaded at startup)
lua/pandoc_dispatch/
  init.lua      shell: public API, export lifecycle, quickfix, progress, output buffer
  config.lua    shell: vim.g.pandoc_dispatch → pd.Config, validation, lint
  job.lua       shell: run a process in the background (vim.system)
  ui.lua        shell: the floating menu window
  health.lua    shell: :checkhealth pandoc_dispatch
  argv.lua      pure: pd.Request → pandoc argv
  diagnose.lua  pure: exit code + stderr + JSON log → pd.Diagnosis
  fsm.lua       pure: menu state machine (key → new state + action)
  render.lua    pure: menu state → lines + highlights
  targets.lua   pure data: default targets, toggles and readers
  defaults.lua  pure: pandoc defaults files (where to look, citeproc)
  formats.lua   pure: pandoc's output formats, targets for the 'x' key
  selection.lua pure: a range of lines → pandoc's stdin, and lines back
  sections.lua  pure: a Markdown document's headings, sections, notes
  types.lua     LuaLS type annotations only (pd.Request, pd.Command…)
doc/pandoc-dispatch.txt         user manual (:help pandoc-dispatch)
tests/run.lua                   test runner
tests/unit/test_*.lua           one test file per module, plus doc and runner
tests/bin/pandoc                fake pandoc (POSIX sh) used by the tests
tests/fixtures/                 real pandoc stderr, stdout and logs
tests/fixtures/docs/            real documents: a thesis (Markdown), a LaTeX article
dev/                            isolated development environment (make dev)
```

Nothing is loaded until it is used. `plugin/pandoc_dispatch.lua` only
defines the command and the two `<Plug>` mappings, and these call
`require('pandoc_dispatch')` when they run. No `setup()` call is needed,
because the configuration is read from `vim.g.pandoc_dispatch` at each
action (see [configuration.md](configuration.md)).

## Pure and impure modules

A **pure** module:

- does not use `vim`, `io`, `os`, `require` or any other global outside
  the safe Lua subset (`string`, `table`, `math`, `pairs`, `pcall`…);
- gets everything it needs as arguments: the catalog of targets, the
  `applies` rule, the environment variables, the text of a file;
- never modifies its arguments; it returns new tables.

The test runner makes these rules hard to break. It loads pure modules with
`t.load_pure()`, in an environment where any other global is an error. It
also checks the source statically for the word `vim`, so even a code path
that no test runs is caught (see [testing.md](testing.md)).

An **impure** module does the I/O: windows, processes, files, notifications,
the quickfix list. These modules are kept thin on purpose. Their job is to
collect inputs, call a pure function and apply its result.

The split is about where bugs are cheap to find. A pure function with a
table of cases can be tested quickly and exhaustively. The shell is tested
too (`test_init.lua`, `test_ui.lua`, `test_job.lua`), but against real
windows and processes, which is slower, so those tests check the wiring and
leave the details to the pure modules.

### Dependency rules

```
plugin ──► init ──► config ──► targets
             │  └─► job
             │  └─► ui ──► fsm, render
             │  └─► argv, diagnose, defaults, formats
health ──► init, config, formats
```

- Pure modules require nothing. When one needs another's logic, the shell
  passes it in. For example, `render` needs the rule "does this toggle apply
  to this writer?", which lives in `argv.applies`, so `ui` gets it in
  `opts.applies` and passes it to `render`. The rule exists in one place
  only.
- `job` knows nothing about pandoc and `ui` knows nothing about pandoc
  either: `ui` hands every action that is not its own (`run`, `repeat`,
  `other`) to the `on_action` callback it was given.
- Only `init.lua` and `health.lua` know the whole picture.

## Contracts and rule IDs

Every module starts with a header comment that states its contract as a
numbered list of rules. Each module has its own letter:

| Prefix | Where | Topic |
|---|---|---|
| R1–R19 | `argv.lua` | the pandoc command line |
| D1–D15 | `diagnose.lua` | reading pandoc's result |
| F1–F16 | `fsm.lua` | the menu state machine |
| R1–R9 | `render.lua` | drawing the menu (separate from argv's R) |
| U1–U9 | `ui.lua` | the menu window |
| J1–J7 | `job.lua` | background processes |
| Y1–Y7 | `selection.lua` | a range of lines as pandoc's stdin, with the definitions it uses |
| M1–M7 | `sections.lua` | the headings of a Markdown document, the section around a line, and the definitions a range needs or leaves unused |
| C1–C11, L1–L9 | `config.lua` | configuration, lint |
| V1–V4 | `defaults.lua` | defaults files |
| W1–W3 | `formats.lua` | output formats |
| I, B, S, K, G, X, F, W, O, N, P, Q, Z, T, OD | `tests/unit/test_init.lua` | the shell, by development step (N: end event, P: viewer, Q: diagnostics, Z: ranges, sections and their notes, T: watch, OD: output directory) |
| H1–H7 | `tests/unit/test_health.lua` | `:checkhealth` |
| A1–A11 | `tests/integration/` | what the plugin assumes about the real pandoc, and the plugin on real documents |
| V1–V9 | `tests/unit/test_doc.lua` | the documentation stays in sync |
| E1–E3 | `tests/unit/test_language.lua` | no Spanish left in string literals |

Every rule has at least one test case, and the test names or section
comments mention the rule they cover. A behaviour change therefore touches
three things in the same commit: the rule in the header, the test, and the
code. See [process/coding-style.md](process/coding-style.md).

The numbers in comments such as "(7.3)" or "since 6.1" are the steps of
the original development roadmap. They tell you when a rule appeared.

## Data types

`types.lua` declares the shared shapes for LuaLS. It returns an empty
table and is never required at runtime. The main ones:

| Type | Produced by | Consumed by |
|---|---|---|
| `pd.Config` | `config.resolve` | everything in the shell |
| `pd.Target`, `pd.Toggle` | `targets.lua`, user config, `formats.target_for` | argv, fsm, render |
| `pd.Request` | `init._request_for` | `argv.build` |
| `pd.Command` | `argv.build` | `job.run`, `init.finish` |
| `pd.Diagnosis`, `pd.QfItem` | `diagnose.parse` | `init.finish` |
| `pd.MenuState`, `pd.MenuAction` | `fsm.step` | `ui`, `render` |

## Per-buffer state

`init.lua` keeps three tables, all keyed by buffer number:

- `running[buf]`: the `vim.system` handle of the export in progress. There
  is at most one per buffer. Only the job's `on_done` clears it, never
  `cancel` (see [export-lifecycle.md](export-lifecycle.md#cancelling)).
- `last[buf]`: what the last export that *started* used: target, mode,
  toggles and, for the `x` key, the synthesised target. The menu opens
  with these toggles and `repeat` uses all of it.
- `formats[cmd]`: the output formats of a pandoc executable, cached for the
  session.

They are exposed as `M._running`, `M._last` and `M._formats` (the same
tables, not copies) for the tests. Buffer numbers are never reused by
Neovim, so the tables are not cleaned up when a buffer is wiped.

## Language

Everything is in English: code, comments, tests, documentation and the
plugin's user interface (menu labels, notifications, quickfix text,
`:checkhealth` output). The interface was in Spanish until 0.1.0.
User-facing text is part of the contract, and many tests compare against
it, so when you change a message, change its tests too. `test_language.lua`
fails if a string literal in `lua/` or `plugin/` looks Spanish (E1–E3).
