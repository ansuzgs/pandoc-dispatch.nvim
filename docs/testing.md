# Testing

```sh
make test            # the unit suite (≈420 tests, about 20 seconds)
make test T=argv     # only files whose name contains "argv"
make integration     # against the real pandoc (PANDOC=/path/to/pandoc)
make check           # lua-language-server, warnings are errors
```

All three must pass before a change is merged. Neovim ≥ 0.12 is required.
The unit suite uses a fake pandoc, so pandoc itself is not needed to run
it.

## What CI runs

| Job | Varies | Runs |
|---|---|---|
| unit | Neovim 0.12.0 (the minimum), 0.12.7, nightly | `make test` |
| integration | pandoc 3.0 (the minimum), 3.7.0.2, 3.14 | `make integration` |
| macOS | — (Neovim 0.12.7, pandoc 3.14) | `make test` and `make integration` |
| lint | — | `make check` |

Everything else runs on Linux. On macOS the temporary directory is behind a
symbolic link (`/var` → `/private/var`) and Neovim resolves it in buffer
names, so a test that compares paths works with the real one
(`vim.uv.fs_realpath`). To check that on Linux, run the suite with `TMPDIR`
pointing through a symbolic link.

`nightly` is allowed to fail: it warns about what a coming Neovim breaks
without turning the CI red. The versions are pinned, so a new release of
Neovim or pandoc enters the matrix by editing `.github/workflows/ci.yml`.

## The integration suite

`tests/integration/` runs the real pandoc (`PD_PANDOC`, which `make
integration` sets from `PANDOC`). The unit suite checks the plugin against
output captured from one pandoc; the integration suite checks that the
captures still describe pandoc. Its rules (A1–A7) are the plugin's
assumptions about pandoc: the list of formats, the warnings and the JSON
log, the YAML errors, positions from stdin, exit codes, and one export end
to end.

The tests assert what the plugin concludes from pandoc's output (what
`diagnose` returns), not pandoc's exact wording, unless a rule depends on
the wording. When pandoc changes a message, capture the new one as a
fixture in `tests/fixtures/stderr/` named after the version
(`defaults_314_1.txt`), and add a unit test with it: the unit suite then
covers both forms with no pandoc installed.

To try another version locally without installing it, extract the binary
from the release's `.deb` and point `PANDOC` at it:

```sh
make integration PANDOC=/tmp/pandoc-3.0/usr/bin/pandoc
```

## The runner

There is no test framework. `tests/run.lua` (about 300 lines) runs as
`nvim --clean --headless -l tests/run.lua [filter]`:

- `--clean`: no user config or plugins, so a test cannot depend on your
  setup. The runner prepends the repo to `runtimepath`.
- `-l`: Neovim runs the file as a Lua script and exits; `vim.*` is available.
- Each `tests/unit/test_*.lua` file returns a table of functions whose
  names start with `test_`. They run in alphabetical order, which is why
  names carry zero-padded numbers (`test_05_…`).
- Each test gets a fresh `t` object. A failed assertion shows its message
  and the line of the test; any other error is treated as a bug and shows
  the full traceback.
- The exit status is non-zero if anything failed, or if the filter matched
  no file (a typo in `T=` should be red, not green).

Neovim's own messages (`vim.notify`, `nvim_echo`) go to stderr. `make test`
redirects them to `.dev/test-stderr.log` so they do not mix with the
runner's output; look there when a test about notifications confuses you.

### The `t` object

| Function | Does |
|---|---|
| `t.ok(cond, msg?)` | fails if `cond` is falsy |
| `t.eq(got, expected, msg?)` | deep equality; shows both values with `vim.inspect` |
| `t.err(fn, pattern?)` | fails if `fn` does not throw, or the message does not match the Lua pattern; returns the message |
| `t.load_pure(modname)` | loads a pure module in isolation (below) |
| `t.load_pure_file(path)` | the same, by path |
| `t.fixture(name)` | exact bytes of `tests/fixtures/<name>` |
| `t.root` | absolute path of the repo |

`t.eq` compares tables in both directions: `{1, 2}` does not equal
`{1, 2, 3}`.

## The isolated loader

`t.load_pure('pandoc_dispatch.argv')` does not use `require`. It:

1. reads the file and strips comments, keeping line numbers;
2. **statically** rejects any use of the identifier `vim`, even in a
   function no test calls (`tests/fixtures/impure.lua` checks this);
3. runs the chunk in an environment that has only the safe globals
   (`string`, `table`, `math`, `pairs`, `pcall`, `tostring`…). Touching
   any other global (`os`, `io`, `require`, `print`) is an error that
   names the module's file and line;
4. caches nothing, so every call returns a fresh module and a test that
   modifies a catalog cannot leak into another.

This is what keeps the pure modules pure. If you need something from
outside in a pure module, take it as an argument.

`test_runner.lua` tests the runner itself. If it fails, distrust the rest
of the results.

## The fake pandoc

`tests/bin/pandoc` is a POSIX shell script that stands in for pandoc in
every test that starts a process. Its behaviour is controlled with
environment variables; the full contract is the header of
`tests/unit/test_fake_pandoc.lua`.

| Variable | Effect |
|---|---|
| `FAKE_PANDOC_STDERR` | copy this fixture to stderr |
| `FAKE_PANDOC_STDOUT` | copy this fixture to stdout |
| `FAKE_PANDOC_LOG` | copy this fixture to the `--log=` path |
| `FAKE_PANDOC_CODE` | exit code (default 0) |
| `FAKE_PANDOC_SLEEP` | sleep before exiting, with `exec` so `kill` reaches it |
| `FAKE_PANDOC_ARGV` | write cwd and one argument per line to this file |
| `FAKE_PANDOC_FORMATS` | fixture for `--list-output-formats` |
| `FAKE_PANDOC_COUNT` | append a line per `--list-output-formats` (to test the cache) |

It also creates the `--output=` file on success and answers `--version`
with `pandoc 0.0-falso`. Fixtures are written before sleeping, so a timeout
or a cancellation still carries stderr and stdout, as with the real pandoc.

In `test_init.lua`, `with_fake(t, env, body)` points `cmd` to the fake, sets
the variables, sets `open = false` (so a test never launches a real viewer)
and captures `vim.notify`. It restores **everything** afterwards, even when
`body` fails, and waits for any live process's `on_done`. A test that
leaves state behind breaks the next one in confusing ways.

## Kinds of tests

| File | Style |
|---|---|
| `test_argv`, `test_diagnose`, `test_fsm`, `test_render`, `test_defaults`, `test_formats`, `test_selection` | **tables of cases**: input, expected output. Fast and exhaustive. |
| `test_targets` | invariants of the default catalog (unique keys, valid flags, no output extension that is also an input one) |
| `test_config` | pure-ish: `resolve` and `lint` on tables |
| `test_job`, `test_fake_pandoc` | real processes |
| `test_ui` | real floating windows; keys are sent with `nvim_feedkeys(…, 'x')` |
| `test_init`, `test_health` | the shell end to end: buffers, files in temporary directories, the fake pandoc, the quickfix list, `Progress` events |
| `test_doc` | the vimdoc and the README match the code (V1–V9) |
| `test_language` | the source: no string literal looks Spanish (E1–E3) |

Waiting for asynchronous work uses `vim.wait` with a ceiling, so a broken
test fails instead of hanging the suite.

### The documentation test

`test_doc.lua` keeps the manual honest. It fails when:

- `:helptags` rejects the file, or a tag is defined twice (V1);
- a required tag, a configuration key, a target or toggle field, or a
  subcommand has no documentation (V2–V5);
- a `|link|` points nowhere (V6);
- a line is wider than 78 columns, or the modeline is missing (V7);
- the README's `<!-- menu -->` block differs from what `render` draws (V8).

## Writing a test

1. Find the rule. If the behaviour is new, write the rule in the header of
   the module first, with the next free number.
2. Add a case. For a pure module, that is usually one row in an existing
   table, with the ID of the rule in the section comment. For the shell,
   follow the nearby helpers (`file_buffer`, `with_fake`, `export5e`…).
3. **See it fail.** Run `make test T=<file>` before the implementation. A
   test that never failed may be testing nothing; for example, a negative
   check (`t.ok(not find_note(…))`) passes silently if the message it
   looks for is misspelled.
4. Implement, then run the whole suite and `make check`.

A useful habit from the development of the plugin: when a test seems weak,
break the code on purpose (invert a condition, drop a line) and check that
some test goes red.
