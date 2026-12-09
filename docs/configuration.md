# Configuration

The user's documentation is `:help pandoc-dispatch-config`. This document
explains how `config.lua` and `health.lua` implement it and what to touch
when you add an option.

## No `setup()`

The plugin reads `vim.g.pandoc_dispatch` every time it acts. It keeps no
global configuration and needs no setup function and no restart. The
trade-offs:

- **Load order is irrelevant.** The variable can be set before or after the
  plugin loads, and from `init.lua`, an ftplugin or `:let`.
- **`vim.g` returns copies.** `vim.g.pandoc_dispatch.open = false` changes
  a temporary table and nothing else. The user has to assign the whole
  table again; `set_cfg` in `test_init.lua` does exactly that. The manual
  says so too.
- **Each export resolves the configuration once** and passes the same
  `pd.Config` down (`opts.config`), so one export never mixes two
  configurations.

## `config.resolve(user) → pd.Config | nil, err`

It merges the user's table into a **copy** of `M.defaults` (C1) and never
modifies the user's table:

| Key | Merge rule |
|---|---|
| `cmd`, `pdf_engine`, `timeout`, `open` | replaced (C2) |
| `readers` | merged key by key; `false` removes (C3) |
| `targets`, `toggles` | merged **by id** (C4), see below |
| anything else | ignored here; reported by `lint` (C7) |

`targets` and `toggles` are **arrays** in `pd.Config`, because their order
is the menu's order and argv's order. The user writes them as **maps** from
id to table, because that is the natural way to say "change the key of
html". `merge_by_id` converts between the two forms:

- an existing id gets only the fields given, and keeps its place;
- a new id is added at the end. Several new ids are sorted by id, because
  `pairs` has no order and the menu must not change between sessions;
- `false` removes the entry;
- every entry of the result gets `id` = its key in the map.

Then every field of every entry is validated against a small schema
(`TARGET`, `TOGGLE`) with `vim.validate` (C5). An error names the full path
of the field (C6): `targets.epub.writer`, `readers.quarto`, `timeout`.
The rest of the message is `vim.validate`'s own ("expected a single
character, got ab").

`config.fields()` returns the field names of each schema (C9). The
documentation test uses it to check that every field is documented (V4).

## `config.lint(user)`: what `:checkhealth` says

`resolve` reports the **first** error and silently ignores unknown keys,
because an export must not fail over a typo that does no harm. `lint` is
the place for a full review:

| Rule | Level | Finding |
|---|---|---|
| L1 | error | whatever `resolve` rejected (then nothing else) |
| L2 | warn | unknown top-level key, listing the valid ones |
| L3 | warn | unknown field in a target or toggle the user wrote |
| L4 | error | two targets with the same key |
| L5 | error | two toggles with the same key |
| L6 | error | a target using a key reserved by the menu (`q - . ? x`) |
| L7 | error | a toggle using `q` |
| L8 | ok | none of the above: `valid configuration` |

The entries are sorted by message, so `pairs` order never shows. Targets and
toggles may share a key, because they live on different screens.

## `:checkhealth pandoc_dispatch`

`health.lua` only prints; the logic lives elsewhere. Its sections:

1. **pandoc** (H1, H5): `cmd` is executable, plus the first line of
   `--version`. Then `init.output_formats(cmd)` is compared against the
   targets' writers with `formats.unknown`. Each target whose writer this
   pandoc lacks is a warning; writer extensions such as `+smart` are
   ignored in the comparison.
2. **PDF engine** (H2): `pdf_engine` is executable. This only warns,
   and only if some target writes PDF.
3. **Viewers** (H6): only if some target has `viewer`. One line per such
   target, sorted by id: its program is executable, or a warning.
4. **Configuration** (H3): the entries of `config.lint`.
   `lint` also warns about a `viewer` with no `{output}` (L9).

With an invalid configuration, sections 1 and 2 use the defaults and
section 4 shows the error, so the health check never crashes (H4).

`init.output_formats(cmd)` runs `pandoc --list-output-formats` synchronously
with a 5 s limit. The result is cached per `cmd` for the session, but only
on success: a failure is retried on the next call (W3). The cache lives in
`init.lua` because both `:checkhealth` and the menu's `x` key use it.

## Adding an option

Suppose you add `foo`, a boolean:

1. `config.lua`: add it to `M.defaults` and to `SCALARS` (or to a schema),
   with a rule in the header (C…) and cases in `test_config.lua`. `lint`
   takes the valid top-level keys from `SCALARS` plus `readers`, `targets`
   and `toggles` (`KNOWN`); a key that is not a scalar must be added to
   `KNOWN` by hand.
2. Use it from `cfg` in the shell. Do not read `vim.g` anywhere else.
3. `doc/pandoc-dispatch.txt`: a `*pandoc-dispatch-foo*` tag and its
   entry in section 3. `test_doc` fails until you do (V3).
4. If it is a new field of targets or toggles, document it in section 4
   or 5 (V4) and say whether it is optional.
5. Add it to `CHANGELOG.md` under *Unreleased*.
