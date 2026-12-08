# Submitting changes

pandoc-dispatch is a small project maintained in spare time. These steps
keep review cheap for both sides.

## Before writing code

- **Bugs:** open an issue with the bug template. Include the output of
  `:checkhealth pandoc_dispatch`, `pandoc --version`, `nvim --version` and
  the smallest document that shows the problem. For export failures, the
  quickfix list and the exact pandoc command (run the same export from a
  terminal) usually settle it.
- **Features:** open an issue first and describe the use case, not only the
  solution. The plugin deliberately stays small: one menu, pandoc's own
  features, no templates or project system of its own. A feature that pandoc
  can do through a defaults file may be better solved there (see `:help
  pandoc-dispatch-defaults`).
- **Small fixes** (typos, an obviously wrong message, a missing test) can go
  straight to a pull request.

## Setting up

```sh
git clone https://github.com/ansuzgs/pandoc-dispatch.nvim
cd pandoc-dispatch.nvim
make test && make check
make dev        # an isolated Neovim with the plugin and dev/ejemplo.md
```

You need Neovim ≥ 0.12 and, for `make check`, lua-language-server. `make
dev` runs `nvim --clean` with the repo first in the runtimepath and its
state in `.dev/`, so it touches neither your configuration nor your plugins.
`<leader>r` restarts it after a change.

## Making the change

1. Branch from `main`: `git switch -c fix-quickfix-title`.
2. Write or change the rule in the module header, then the test, and **see
   the test fail**.
3. Implement until `make test` and `make check` pass.
4. Update `doc/pandoc-dispatch.txt` for anything a user can see, `docs/`
   for anything that changes how the code fits together, and
   `CHANGELOG.md` under *Unreleased*.
5. Try it by hand in `make dev`, with the real pandoc, at least once.

Follow [coding-style.md](coding-style.md).

## Commits

One logical change per commit. A commit should build and pass the tests on
its own, so `git bisect` works.

The message format follows the Linux kernel and git:

```
Short summary in the imperative, under 72 columns

Why the change is needed: what was wrong or missing, and how it shows
up for the user. Then how the change solves it, if that is not obvious
from the diff. Mention the rules it adds or changes (D15, R7).

Wrap the body at 72 columns.
```

- Summary: imperative ("Add", "Fix", not "Added", "Fixes"), no trailing
  period. A prefix with the area is welcome: `diagnose: recognise missing
  fonts`.
- Body: the *why*. The diff already shows the *what*.
- Reference issues at the end: `Fixes #12`.
- Do not mix reformatting or renames with behaviour changes.

## Pull requests

- Fill in the template: what, why, how it was tested.
- Keep it focused. Two independent fixes are two pull requests.
- CI runs `make test` and `make check`; both must be green.
- Rebase on `main` rather than merging `main` into your branch, and keep
  the history clean (squash "fix typo" commits into the commit they fix).

## Review

- Expect questions about the rule and the test before the code: that is
  where the design is.
- Reviews may take a few days.
- A change can be declined because it does not fit the scope, even if it
  is well made. The issue discussion is meant to find that out before
  anyone writes code.
- Once approved, the maintainer merges it. Squash or rebase merge, never a
  merge commit.

## Licence

By contributing you agree that your contribution is released under the MIT
licence of the project (`LICENSE`). Do not submit code you cannot license
that way.

## Conduct

Everyone in the project's spaces follows the
[Code of Conduct](../../CODE_OF_CONDUCT.md).
