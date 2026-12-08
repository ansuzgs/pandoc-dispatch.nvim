# Diagnostics: from pandoc's output to the quickfix list

`diagnose.lua` is the part of the plugin that turns "pandoc exited with 43
and printed 30 lines" into "falta footnote.sty: sudo dnf install
'tex(footnote.sty)'". It is pure. `init.lua` gives it the process result
and the decoded JSON log, and it returns a `pd.Diagnosis`:

```lua
{
  ok = false,
  summary = 'falta footnote.sty',     -- progress message
  cancelled = false,
  items = {                           -- quickfix entries, without filenames
    { type = 'E', text = "LaTeX Error: File `footnote.sty' not found." },
    { type = 'I', text = "falta footnote.sty: sudo dnf install 'tex(footnote.sty)' (TeX Live: …)" },
    { type = 'I', text = 'exporta a LaTeX (tecla l) con los mismos conmutadores para ver el .tex' },
    { type = '',  text = '…context…' },
  },
}
```

`init.finish` adds the file names (see
[export-lifecycle.md](export-lifecycle.md#4-the-end-finish)).

## Inputs

- `res`: the `vim.SystemCompleted` as `job` delivered it, i.e. `code`,
  `signal` and `stderr`. `stderr` may be `nil` (D2).
- `log`: the entries of pandoc's `--log` file, or `nil`. Each entry has
  `verbosity` (`WARNING`, `INFO`…) and, when pandoc knows it, `source`,
  `line` and `column`.

## Classifying the ending

| Condition | ok | summary | cancelled |
|---|---|---|---|
| `code == 0`, `signal == 0`, no stderr | yes | `ok` | no |
| `code == 0`, `signal == 0`, stderr | yes | `1 aviso` / `N avisos` | no |
| signal, `code == 124` | no | `tiempo agotado` | no |
| signal, any other code | no | `cancelado` | **yes** |
| code 43 | no | `error de LaTeX` (or a specific one, D13) | no |
| code 47 | no | `motor de PDF no encontrado` | no |
| code 6 | no | `opción no válida` | no |
| other code N | no | `pandoc salió con código N` | no |

Two traps are encoded here:

- **Cancelling looks like success to a naive check.** After `kill(15)`,
  `vim.system` reports `code = 0, signal = 15`. "ok" therefore means code
  0 **and** signal 0 (D1).
- **Code 124 without a signal is pandoc's own.** Only with a signal is it
  `vim.system`'s timeout. Test case `15_124_without_signal_is_not_a_timeout`
  covers it.

`cancelled` is a separate field because the shell must not infer it from
`summary`, which is user-facing text and may change (D8).

## Warnings (D4, D9)

On success, every warning in stderr becomes a `W` item. A line that does not
start with a space opens a new warning, and an indented line continues the
previous one. `[WARNING] ` is removed.

Positions come from the JSON log, not from stderr. The log's `WARNING`
entries are paired **in order** with the warnings from stderr. If the
counts differ, nothing is paired, because no position is better than a
wrong one. `INFO` entries are ignored. An entry without `source` (a citeproc
warning, for example) leaves its item without a position, and the shell
points it at the document.

## Errors (D6, D7, D10)

The first item is the `E`, carrying the most useful line:

- with code 43, the first line that starts with `! ` (without it);
- otherwise, the first line;
- with no stderr at all, the summary.

The remaining lines follow as context items (`type = ''`), without the line
already used.

YAML and parse errors make pandoc stop before it writes the log, but its
message contains `at "<file>" (line N, column M)`. That text is parsed into
`source`, `lnum`, `col` (D10). For a YAML block this is the first line of
the block, which is all pandoc reports (see `:help
pandoc-dispatch-limitations`).

## LaTeX (D11–D13), only with code 43

Raw TeX output is mostly noise. Before choosing the main line, `diagnose`:

1. **Removes the TeX noise (D11):** `Error producing PDF.`, the interactive
   prompts (`Type X to quit…`, `Enter file name:`), `! Emergency stop.`,
   `<read *>`, `...`, `See the … documentation for explanation.` The
   `l.NN …` lines stay because they carry the line number.
2. **Removes the `(babel)` prefix (D12)** from continuation lines.
3. **Adds actions (D13)**, `I` items placed after the `E`:

   | Pattern | Action | Summary |
   |---|---|---|
   | ``File `X' not found`` | `falta X: sudo dnf install 'tex(X)' (TeX Live: tlmgr search --global --file X)` | `falta X` |
   | `babel Error: Unknown option 'L'` | `falta el idioma L de babel: sudo dnf install 'tex(L.ldf)'` | `falta el idioma L` |
   | `Undefined control sequence` | `comando LaTeX desconocido: mira la línea N del .tex` | `comando LaTeX desconocido` |
   | always, last | `exporta a LaTeX (tecla l) con los mismos conmutadores para ver el .tex` | — |

   The last action exists because `l.NN` refers to the intermediate `.tex`,
   which pandoc deletes. The `latex` target writes that same file
   (`standalone = true`, R13) so the user can read line NN.

The order of the items is always `E`, then `I`, then context.

## Any code (D14)

- `HasCallStack backtrace:` and everything after it is Haskell's internal
  stack. It is dropped.
- `X: withBinaryFile: does not exist`, with X ending in `.yaml`/`.yml`, is
  a missing defaults file: summary `defaults file no encontrado: X`.

## Fixtures

Each rule is tested against the **real** pandoc output where possible.
`tests/fixtures/stderr/` holds stderr captured from pandoc 3.7. The name
says what produced it and the exit code: `pdf_latex_43.txt`,
`pdf_babel_43.txt`, `yaml_64.txt`… `tests/fixtures/log/` holds a JSON log.

Trailing spaces and missing final newlines in these files are part of the
data (`test_17` fails if an editor strips them). `.editorconfig` turns
trimming off under `tests/fixtures/`; if your editor ignores EditorConfig,
take care when saving these files.

## Adding a new diagnosis

1. Reproduce the failure with the real pandoc and capture stderr, the exit
   code and, if pandoc writes one, the log:
   ```sh
   pandoc doc.md -o doc.pdf --log=log.json 2> stderr.txt; echo $?
   ```
2. Save it as `tests/fixtures/stderr/<what>_<code>.txt` (and the log under
   `log/`).
3. Write the rule (a new D number, or an extension of D13/D14) in the
   header of `diagnose.lua`, and a case in `test_diagnose.lua` that uses the
   fixture.
4. Implement it. Keep the text short and actionable: what is wrong and the
   command or line that fixes it. The install commands target Fedora
   (`dnf`), with the TeX Live alternative when there is one. A pull request
   that adds other distributions in the same style is welcome.
