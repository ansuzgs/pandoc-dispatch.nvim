# The menu

The menu is split into three modules with one job each:

| Module | Kind | Job | Contract |
|---|---|---|---|
| `fsm.lua` | pure | what a key does: `step(state, key, catalog) → state, action` | F1–F16 |
| `render.lua` | pure | what the screen shows: `render(state, catalog, applies) → lines, highlights` | R1–R9 |
| `ui.lua` | shell | a floating window that feeds keys to `fsm`, paints `render` and runs actions | U1–U9 |

`fsm` and `render` take the catalog (targets and toggles with their keys)
as an argument, so the menu always reflects the user's configuration (F11).
Neither knows about windows or about pandoc.

## States

```
                 -                       key of a toggle
      ┌──────────────────────► toggles ───────────────────┐
      │                          │ <BS>                    │ (flips it)
      │   ◄──────────────────────┘                         │
      │                                                    ▼
    root ◄────────────────────────────────────────────── root
      │  key of a target          f / o / b
      ├──────────────────► group ───────────► closed + run{target, mode, toggles}
      │                     │ <BS> → root
      │                     │ b on a binary target → stays, warn
      │  ?
      ├──────────────────► help ── ? / <BS> → root
      │  .
      ├──────────────────► closed + repeat
      │  x
      └──────────────────► closed + other{toggles}

  q / <Esc> on any screen → closed + close
  closed: every key → closed + none
  a key with no transition → same screen + warn
```

`pd.MenuState` is `{ screen, target?, toggles }`. The screens are `root`,
`toggles`, `group`, `help` and `closed`. `target` is the target's **id**,
set only on `group`. `toggles` maps toggle ids to `true`/`false`. A toggle
switched off becomes `false`, not `nil`; `argv` treats both the same (R6).

`pd.MenuAction.kind` is one of:

| kind | Who handles it | Payload |
|---|---|---|
| `none` | ui: repaint | — |
| `close` | ui: close | — |
| `warn` | ui: `vim.notify(msg, WARN)`, menu stays open | `msg` |
| `run` | `on_action` → `M.run` | `target`, `mode`, `toggles` (copy) |
| `repeat` | `on_action` → `M.repeat_last` | — |
| `other` | `on_action` → `pick_other_format` | `toggles` (copy) |

### Rules that shape the code

- **No mutation (F2).** `step` returns a new state with its own `toggles`
  table, every time. The action's `toggles` is another copy (F5), so the
  shell can store it in `last[buf]` without aliasing the menu's state.
- **Toggles survive navigation (F12).** Entering and leaving a group or the
  help screen keeps them.
- **Special keys** are `q <Esc> <BS> - . ? x`. Users cannot assign them to
  targets, and toggles cannot use `q`. `config.lint` reports violations
  (L6, L7). `f o b` are only special on the group screen, so a target may
  use `f`.
- **`fsm.keys(catalog)`** returns every key the machine understands (F14).
  `ui` maps exactly those keys, so a key that is not mapped cannot reach
  `step` by accident, and one that is mapped always gets an answer.
- **A key with no meaning warns (F10)** and names the key. A silent
  no-op would look like a frozen menu.

## Drawing

`render` is a function of the state alone. Its output is plain data:

```lua
{
  lines = { ' Toggles  (-)', '   s  [ ] Standalone', … },
  highlights = { { row, col_start, col_end, group }, … },
}
```

- Rows start at 0. Columns are **bytes**, end-exclusive, exactly what
  `nvim_buf_set_extmark` wants, so `ui` does no arithmetic. Labels with
  accents ("Índice") are the reason this is tested (`test_11_bytes_with_accents`).
- The layout (R1) is fixed: a title line, a `key  [x] label` line per
  toggle, an empty line, then the lower section. The README's menu block
  is checked against this output by `test_doc.lua` (V8), so changing the
  layout means updating the README too.
- Highlight groups (R4): `PandocDispatchTitle`, `Key`, `On` (the `[x]`) and
  `Inapt` (a whole line that does not apply). An `Inapt` line gets no `Key`
  or `On`.
- **What is greyed out (R5, R8).** On a group screen, a toggle is `Inapt`
  when `applies(toggle, writer, target)` is false, and the `b` mode is
  `Inapt` for binary targets. On `root` and `toggles` no writer has been
  chosen yet, so nothing is greyed out. `applies` is injected: the shell
  combines `argv.applies` with what the target's defaults file provides.
- **Help (R9)** is a screen of its own. It lists the special keys, each
  toggle's flag, each target's writer and extension, and points to
  `:help pandoc-dispatch`. It is built from the catalog, so user targets
  appear in it.

## The window

`ui.open(opts)` → `{ buf, win, state(), close() }`:

- A scratch buffer with `bufhidden = 'wipe'` and `modifiable = false`
  (U1). It is unlisted and disappears when closed.
- A centred float, `style = 'minimal'`, `border = 'rounded'` set
  explicitly (otherwise the user's `'winborder'` would decide), with title
  ` pandoc ` and footer ` q quit · ? help ` (U2). `M.open({ range })`
  passes ` pandoc · lines A–B ` as `opts.title` (U10, Z8): the range is
  not part of the FSM state, because no screen behaves differently with
  it; only the actions carry it to `M.run` (Z9).
- Its size is measured in **screen cells** with `strdisplaywidth`, not in
  bytes (U3), and recomputed on each repaint because the help screen is
  taller.
- Highlights are extmarks in the `pandoc_dispatch` namespace. The namespace
  is cleared before every repaint (U4).
- One buffer-local `nowait` mapping per key of `fsm.keys` (U5). Each one
  runs `fsm.step`, stores the new state, then acts on the action (U6):
  - `warn` → notify;
  - new screen `closed` → **close first**, then forward `run`, `repeat`
    or `other` to `on_action`. With the float already gone, the current
    buffer is the document again;
  - anything else → repaint.
- `WinLeave` closes the menu without an action (U7). `close()` is
  idempotent, and opening a second menu closes the first (U8).
- Highlight groups are defined with `default = true` (U9), so a
  colorscheme or the user can override them:

  | Group | Default link |
  |---|---|
  | `PandocDispatchTitle` | `Title` |
  | `PandocDispatchKey` | `Special` |
  | `PandocDispatchOn` | `DiagnosticOk` |
  | `PandocDispatchInapt` | `Comment` |

## Adding a key or a screen

1. Write the rule in the header of `fsm.lua` and cases in `test_fsm.lua`.
   If the key is special, add it to `SPECIAL`. Then `fsm.keys` maps it,
   and add it to `config.lua`'s reserved keys plus an L6 test.
2. If the screen changes, add the rule and cases to `render.lua` /
   `test_render.lua`, and update the README menu block if the main screen
   changes (`test_doc` will tell you).
3. If the action is new, add it to `FORWARD` in `ui.lua` (U6, with a
   `test_ui` case) and handle it in `init.lua`'s `on_action`.
4. Document the key in `doc/pandoc-dispatch.txt`, section 2.
