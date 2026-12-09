# Contributing to pandoc-dispatch.nvim

Thanks for your interest. Bug reports, fixes, new diagnoses for pandoc and
LaTeX errors, and documentation improvements are all welcome.

## In short

1. **Open an issue first** for anything that is not a small fix, and
   describe the use case. The plugin is meant to stay small.
2. Clone, then check that everything passes:
   ```sh
   make test         # Neovim ≥ 0.12
   make integration  # needs pandoc ≥ 3.0
   make check        # lua-language-server
   make dev       # try it in an isolated Neovim
   ```
3. For a behaviour change, update **the rule** in the module's header, **the
   test** that names it (and see it fail), and **the code**, in the same
   commit.
4. Update `doc/pandoc-dispatch.txt` for anything users see, and add a line
   to `CHANGELOG.md` under *Unreleased*.
5. Write the commit message in the imperative, with a body that explains
   *why*. Open a pull request using the template.

Everything is in English: code, comments, docs and the plugin's messages.
Tests compare against the messages, so changing one means changing its test.

## Where to read more

| You want to… | Read |
|---|---|
| understand how the plugin is built | [docs/architecture.md](docs/architecture.md) |
| follow an export from key to quickfix | [docs/export-lifecycle.md](docs/export-lifecycle.md) |
| change the menu | [docs/menu.md](docs/menu.md) |
| recognise a new pandoc or LaTeX error | [docs/diagnostics.md](docs/diagnostics.md) |
| add an option | [docs/configuration.md](docs/configuration.md) |
| write tests | [docs/testing.md](docs/testing.md) |
| match the style | [docs/process/coding-style.md](docs/process/coding-style.md) |
| know what review expects | [docs/process/submitting-changes.md](docs/process/submitting-changes.md) |

## Reporting a bug

Use the bug template and include:

- `:checkhealth pandoc_dispatch`;
- `nvim --version` and `pandoc --version` (first lines);
- the smallest document that reproduces it;
- what you expected and what happened (the quickfix list, `:messages`).

## Conduct and licence

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md). By
contributing you agree that your work is released under the
[MIT licence](LICENSE).
