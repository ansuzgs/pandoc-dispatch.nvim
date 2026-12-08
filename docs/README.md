# pandoc-dispatch.nvim documentation

This directory explains how the plugin works inside, for people who want to
change it. If you only want to use it, read `:help pandoc-dispatch`
(`doc/pandoc-dispatch.txt`); everything a user can see or configure is there.

Read in this order the first time:

| Document | What it covers |
|---|---|
| [architecture.md](architecture.md) | The modules, the pure core and the impure shell, and the rule IDs in the file headers. Start here. |
| [export-lifecycle.md](export-lifecycle.md) | What happens from a key press to the quickfix list: request, argv, job, diagnosis, finish. |
| [menu.md](menu.md) | The menu: state machine (`fsm`), drawing (`render`) and window (`ui`). |
| [diagnostics.md](diagnostics.md) | How pandoc's exit code, stderr and JSON log become quickfix entries. |
| [configuration.md](configuration.md) | `vim.g.pandoc_dispatch`: merging, validation, `lint` and `:checkhealth`. |
| [testing.md](testing.md) | The test runner, the isolated loader, the fake pandoc and how to write a test. |
| [process/coding-style.md](process/coding-style.md) | How the code is written: Lua style, comments, contracts, messages. |
| [process/submitting-changes.md](process/submitting-changes.md) | How to send a change: issues, branches, commits, pull requests, review. |

[`../CONTRIBUTING.md`](../CONTRIBUTING.md) is the short version of the two
`process/` documents.

## Conventions used in these documents

- `init.lua` means `lua/pandoc_dispatch/init.lua`; other modules likewise.
- A rule ID such as **R7** or **D13** refers to the contract in the header
  of a source file. The header is the source of truth; these documents
  explain the reasons and how the pieces fit, and do not repeat every rule.
- Text in Spanish (`'exportando…'`, `'Tabla de contenidos'`) is
  user-facing text of the plugin, quoted exactly as it appears on screen.
