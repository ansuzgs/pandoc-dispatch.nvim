# The life of an export

This document follows one export from the key press to the quickfix list.
The code is in `init.lua` unless another module is named. The rules
mentioned (I…, B…, S…, G…) are in the header of `tests/unit/test_init.lua`.

```
 key / :PandocDispatch
        │
        ▼
 M.open ── ui ── fsm/render ──► action {run, target, mode, toggles}
        │
        ▼
 M.run(target_id, opts)
   1. fix buf and input path
   2. config.get()                         invalid → ERROR, stop
   3. already running in buf?              → WARN, stop
   4. mode → (argv mode, open?)            unknown → ERROR, stop
   5. toggles: opts or last[buf] or {}
   6. M._command_for
        M._request_for  ── :update, pd.Request
        argv.build      ── pd.Command        error → ERROR, stop
   7. job.run(cmd, {cwd, timeout}, on_done)   cannot start → ERROR, stop
   8. running[buf] = handle; last[buf] = {…}; progress 'running'
        │
        ▼   (pandoc runs; Neovim stays responsive)
 on_done(res)                               (scheduled, outside fast event)
   running[buf] = nil
   finish:
     diagnose.parse(res, take_log(log))
     progress 'success' | 'failed'
     cancelled → stop
     quickfix list
     buffer mode → show_output
     error → :copen, cursor back
     ok and open → viewer of the target, or vim.ui.open(output)
     User PandocDispatchDone                 (every ending, last)
```

## 1. Entry points

Every entry point ends in `M.run`:

| Entry | Path |
|---|---|
| `:PandocDispatch` / `menu` / `<Plug>(PandocDispatch)` | `M.open` → menu → `on_action` → `M.run` |
| `:PandocDispatch run {id}` | `M.run(id)` with no `opts` |
| `:PandocDispatch repeat` / `<Plug>(PandocDispatchRepeat)` / `.` in the menu | `M.repeat_last` → `M.run` with what `last[buf]` saved |
| `x` in the menu | `pick_other_format` → `vim.ui.select` → `M.run('x:' .. f, { target = … })` |

`plugin/pandoc_dispatch.lua` turns the command into `M.command(fargs)`,
which dispatches on the first word through the `subcommands` table.
`M.subcommand_names()` feeds `<Tab>` completion and the documentation test
(V5), so a new subcommand has to be documented.

### Opening the menu

`M.open` reads the configuration and computes the directory of the current
buffer **before** opening the float, because the float becomes the current
buffer and has no file. It then calls `ui.open` with:

- the catalog from the configuration;
- an `applies(toggle, writer, target)` that combines `argv.applies` (does
  the toggle make sense for this writer?) with the target's defaults file
  (does the profile already enable it? F3). A toggle for which it returns
  false is greyed out;
- the toggles of `last[buf]`, so the menu remembers them (S2);
- `on_action`, which maps `run`, `other` and `repeat` to `M.run`,
  `pick_other_format` and `M.repeat_last`.

`ui` closes the menu *before* calling `on_action`, so `M.run` sees the
document as the current buffer, exactly as with `:PandocDispatch run`.
The menu itself is described in [menu.md](menu.md).

## 2. `M.run`: deciding and starting

**Fixed at the start.** The buffer number and its file name are captured
first. When pandoc finishes, the user may be in another buffer, or may have
closed this one, and `finish` must still know which document it was.

**Configuration.** `config.get()` resolves `vim.g.pandoc_dispatch` again on
every run. An invalid configuration is an ERROR notification starting
`invalid configuration:` with the path of the faulty field, and nothing
runs (K3). The same `cfg` is passed down to everything this export does,
so changing `vim.g` while pandoc runs has no effect on it.

**A synthesised target (O5).** For the `x` key, `opts.target` carries a
`pd.Target` built by `formats.target_for`. It is appended to a *copy* of
`cfg.targets`, so it exists for this export only and the user's
configuration is untouched.

**One export per buffer (I12).** If `running[buf]` is set, the user gets a
WARN and nothing else happens. Exports in different buffers run in parallel.

**Mode.** The menu's three modes map to an argv mode and an "open when
done" flag:

| `opts.mode` | argv mode | open afterwards |
|---|---|---|
| `nil` (`:PandocDispatch run`) | `file` | `cfg.open` |
| `'file'` | `file` | no |
| `'open'` | `file` | yes |
| `'buffer'` | `buffer` | no |
| anything else | — | ERROR `unknown mode`, stop (I32) |

`open` is not something pandoc knows about. It is `file` mode plus a step at
the end.

**Toggles (S3).** These are `opts.toggles` if given, otherwise those of the
buffer's last export, otherwise none.

**The JSON log (G1).** Every export gets a new temporary path from
`vim.fn.tempname() .. '.json'`, passed as `--log=` (argv R12). Two exports
in two buffers never share a log.

### Building the request: `M._request_for`

This turns a buffer into a `pd.Request`:

1. The buffer must have a name and `buftype == ''`; otherwise it returns
   an error (I4). Scratch buffers, help and terminals cannot be exported.
2. `silent update` runs **in the context of that buffer**
   (`nvim_buf_call`). pandoc reads the file from disk, so unsaved changes
   must be written; `update` rather than `write`, so an unchanged file is
   not touched (I5).
3. It fills `path` (absolute), `filetype`, `mode`, a **copy** of the
   toggles, `pdf_engine`, `readers` and `log`.
4. `provides`: if the target has a `defaults` file, `defaults.candidates`
   lists where pandoc would look for it. The first readable one is read and
   `defaults.provides_citeproc` decides whether it already enables citeproc
   (F1). A missing file is not an error here (F2): pandoc fails with its own
   message, and `diagnose` explains it (D14).

### Building the command: `M._command_for` and `argv.build`

`argv.build(req, targets, toggles)` is pure, and its contract (R1–R17) is the
most detailed in the code base. The canonical order is:

```
pandoc [--defaults=…] --from=… --to=… [--standalone] [flags…]
       [--pdf-engine=…] [--output=…] [--log=…] -- input
```

The decisions worth knowing:

- **cwd is the directory of the document** (R2), and the input is passed by
  its relative name. Relative paths inside the document (images,
  `bibliography:`) then work as they would from a terminal in that folder.
- **No shell.** The command is a list, so a path with spaces is one
  element. The final `--` stops a file name that starts with `-` from
  being read as an option (R10).
- **Toggles go in catalog order**, not in the order they were switched on
  (R6). The argv is then deterministic, and the tests can compare it
  exactly.
- **`--standalone` appears at most once** (R7, R13). It is added when the
  toggle is on, when an active toggle has `needs_standalone`, or when the
  target has `standalone = true`. It is never added when the target is
  `implicit_standalone` (pdf, docx), where pandoc already implies it.
- **`--defaults` comes first** (R14), so the toggles that follow add to the
  profile or override it. A toggle the profile already provides emits no
  flag (R15); this avoids running citeproc twice, which duplicates the
  bibliography.
- **The output never overwrites the input** (R9): `ext` is appended to the
  name without its extension, which is why the Markdown target uses
  `gfm.md`. If the result would still equal the input, `build` refuses.
- **Buffer mode** has no `--output`, and binary targets are refused there.

`_command_for` then replaces `cmd[1]` (`'pandoc'`) with `cfg.cmd`, which
keeps `argv` independent of the configuration (I8).

### A range of lines (Z1–Z6)

`:[range]PandocDispatch run html` reaches `M.command(fargs, { l1, l2 })`
and then `M.run('html', { range = { l1, l2 } })`. `:[range]PandocDispatch`
(or `menu`, or the `<Plug>` in visual mode) opens the menu with the range,
and its actions pass it on (Z7–Z9). With `repeat` or `cancel` a range is a
WARN. With a range:

- `req.range` makes `argv.build` leave out `-- input` (pandoc reads stdin)
  and name the output `<base>.L<first>-<last>.<ext>` (R16, R17).
- After `_command_for` has saved the buffer, `selection.slice` takes those
  lines and prepends the document's YAML block when the range comes after
  it (Y1). The joined lines, with a final newline, are `job.run`'s `stdin`
  (J7). An invalid range is an ERROR and nothing starts.
- `finish` receives the selection: it maps stdin positions back to the
  document (Z3), names the progress `html (lines 10–40)` and the output
  buffer `pandoc://html/<path>:10-40`, and adds `range` to the event data.
- `last[buf].range` saves it (Z6); a whole-document export clears it.
  `repeat` slices the same line numbers again from the current buffer
  (Z11), and `.` in a menu opened with a range still repeats what was
  saved (Z10).

### Starting the process: `job.run`

`job.run(cmd, { cwd, timeout, stdin }, on_done)` wraps `vim.system`:

- It returns the handle at once and never calls `:wait()` (J2). The editor
  stays usable while pandoc runs.
- If the executable cannot be started, `vim.system` *throws*. `job` catches
  this and returns `nil, err` (J3). `M.run` then shows an ERROR that points
  to `:checkhealth` and puts the technical detail in `:messages` (I14).
- `on_done` is called once, through `vim.schedule` (J5). The callback of
  `vim.system` runs in a libuv fast event, where touching buffers or the
  quickfix list fails with E5560.
- Timeouts and cancellations reach `on_done` like any other ending (J6).

Only after the process has started does `M.run` record
`running[buf] = handle` and `last[buf]` (S1), and show the progress
message. An export that never starts leaves no state behind and no
`running` message that would never end (I17).

## 3. Progress

`progress(buf, target, status, text)` calls `nvim_echo` with
`kind = 'progress'` (`:help progress-message`). The fields:

- `id = 'pandoc_dispatch.' .. buf`: one message per buffer, updated in
  place from `running` to `success` or `failed` (I15, I16). The prefix is
  needed because the id space is shared by every plugin.
- `source = 'pandoc_dispatch'`: the `Progress` autocommand is filtered on
  it. The tests listen to it this way.
- The text is `<target>: exporting…`, then `<target>: <summary>`, where
  the summary comes from `diagnose`.

A cancelled export ends as `failed`: `cancel` only *asks* the process to
stop.

## 4. The end: `finish`

`on_done` frees `running[buf]` **first**, whatever the outcome, and then
calls `finish`.

1. **Read the log.** `take_log` reads the JSON log, deletes it, and decodes
   it. If the file is missing or is not JSON it returns `nil` (G2). pandoc
   writes no log for some failures (malformed YAML, an invalid option), and
   a missing log only costs the positions.
2. **Diagnose.** `diagnose.parse(res, log)` → `pd.Diagnosis` (`ok`,
   `summary`, `items`, `cancelled`). See [diagnostics.md](diagnostics.md).
3. **Progress** to `success` or `failed`.
4. **Cancelled → stop.** The user asked for it, so the quickfix list is not
   touched and nothing is opened (I22).
5. **Quickfix entries.** Each item gets a `filename`:
   - with `source` (from the log): `<cwd>/<source>`, since pandoc reports
     it relative to where it ran (G3);
   - type `E` or `W` without source: the document;
   - context (`''`) and actions (`I`): no file (X6), so they show as
     `|| text` and cannot be jumped to.
6. **`set_qf`** writes the list without destroying lists that belong to
   others (I20):

   | Current list | Items | Result |
   |---|---|---|
   | ours (title starts with `pandoc: `) | any | replaced (`'r'`) |
   | someone else's (`:grep`, LSP…) | some | new list on top (`' '`); theirs stays below, see `:colder` |
   | someone else's | none | nothing happens |

7. **Buffer mode, success** → `show_output` (B2–B6):
   - the buffer is named `pandoc://<target>/<input path>`, so exporting
     again finds and reuses it;
   - it is created listed and scratch (`nvim_create_buf(true, true)`), with
     the filetype that `vim.filetype.match` gives for the target's `ext`;
   - its whole content is replaced with stdout, minus the final empty line;
   - if no window shows it, it opens in a right split with
     `enter = false`, so the cursor stays in the document.
8. **Failure** → `:copen` and then `:wincmd p`, so the window opens but the
   cursor stays where it was (I21).
9. **Success with `open`** → `open_result`. Without a `viewer` in the
   target, `vim.ui.open(output)`; its error is *returned*, not shown, so
   it becomes a WARN (I24). With a `viewer` (P1–P6), the command is started
   detached with `{output}` replaced, and its pid is kept in
   `M._viewers[output]`. If that pid is still alive (`vim.uv.kill(pid, 0)`)
   nothing is started: the viewer reloads the file itself. `vim.system`
   *throws* when the program cannot start, hence the `pcall` and the WARN.
9b. **Diagnostics** (Q1–Q6), right after the quickfix list:
    `publish_diagnostics` sets the positioned E and W items of the
    document as `vim.diagnostic` (see
    [diagnostics.md](diagnostics.md#in-the-buffer-q1q6)).
10. **`User PandocDispatchDone`** (N1–N6), on every path out of `finish`,
    cancellation included, and always as the last step. `data` carries
    `buf`, `input`, `target`, `mode`, `ok`, `cancelled` and `summary`, plus
    `output` (file mode) or `output_buf` (buffer mode) only on success. A
    file left by an earlier export may still be on disk after a failure,
    so `output` is not reported then.

    Two consequences of firing last. A handler sees the quickfix list and
    the output buffer in their final state. And `running[buf]` is already
    free, so a handler can start another export of the same buffer
    (chaining HTML → PDF). There is no `pcall`: Neovim reports a failing
    handler itself, and nothing of the export is left to do.

## Cancelling

`M.cancel()` sends `kill(15)` to the current buffer's process, and that is
all it does:

- SIGTERM rather than SIGKILL, so pandoc can remove its LaTeX temporary
  files.
- `job` then delivers `signal = 15`, `diagnose` sets `cancelled = true`
  (D1, D5, D8), and `finish` stops after the progress update.
- `cancel` does **not** clear `running[buf]` (I27). Suppose it did. A `run`
  right after `cancel` would start a second process. Then the first
  process's late `on_done` would clear `running[buf]`, which now holds the
  *new* handle, and the plugin would lose track of a live process. With
  `running[buf]` cleared only by `on_done`, an immediate `run` is rejected
  with "already running" until the first process has really ended.

A timeout ends the same way at the process level: `vim.system` kills the
process and reports code 124 with a signal. `diagnose` reports it as
`timed out` with `cancelled = false`, so the quickfix list does show
the error.

## Repeating

`last[buf]` stores `{ target, mode, toggles, target_def }` as they were when
the process started. `opts.mode` is stored as given, including `nil`: a
repeated `:PandocDispatch run html` still follows `cfg.open` as configured
at the time of the repeat. `target_def` is the synthesised target of the
`x` key, so repeating an `x` export works even though that target is in no
catalog (O5).
