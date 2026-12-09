-- tests/unit/test_init.lua — specification of the shell (init.lua)
--
-- Step 5a: build the request (pd.Request) from a buffer.
--
--   I1  targets.lua exposes M.readers: Neovim filetype → pandoc reader.
--       At least markdown, org, rst and tex (tex → latex).
--   I2  Defaults (config.defaults, since 5.2): cmd = 'pandoc',
--       pdf_engine = 'xelatex', timeout = 120000, open = true. The tests
--       change the configuration with vim.g.pandoc_dispatch (set_cfg).
--   I3  M._request_for(buf, target_id) → pd.Request | nil, err
--       - path: absolute path of the buffer; filetype: vim.bo[buf].filetype;
--         mode 'file'; toggles {}; pdf_engine from the configuration; readers from the catalog.
--   I4  Buffer without a name, or not a file (buftype ~= '') → nil, err.
--   I5  If the buffer has changes, it is saved first (:update). Without
--       changes, nothing is written.
--   I6  Everything is done on buf, even if it is not the current buffer.
--
-- Step 5b: from the buffer to the command, without running it.
--
--   I7  M._command_for(buf, target_id) → pd.Command | nil, err
--       = _request_for + argv.build with the catalog of targets.lua.
--   I8  cmd[1] is the configured cmd; the rest of argv does not change.
--   I9  Errors from _request_for and argv.build are returned as they are.
--
-- Step 5c: start the process from M.run(target_id).
--
--   I10 M.run exports the CURRENT buffer: _command_for + job.run with the
--       command's cwd and the configured timeout. Exposes M._running (buf → handle).
--   I11 While it lasts, M._running[buf] holds the handle; when it ends (well,
--       badly or by timeout) it is removed.
--   I12 If there is already an export in that buffer → vim.notify WARN that
--       mentions "already running", and no other one starts.
--   I13 Error from _command_for → vim.notify ERROR with the prefix
--       'pandoc-dispatch: ' and the message; nothing starts.
--   I14 Missing executable → vim.notify ERROR that mentions checkhealth;
--       M._running stays empty.
--
-- The 5c tests use the fake pandoc: the configured cmd points to tests/bin/pandoc
-- and its variables are set with vim.env (child processes inherit the environment).
--
-- Step 5d: progress with nvim_echo({…}, …, { kind = 'progress' }).
--
--   I15 On start: status 'running', text '<target>: exporting…',
--       id 'pandoc_dispatch.<buf>', title 'pandoc', source 'pandoc_dispatch'.
--   I16 At the end, the SAME id becomes 'success' (diagnose ok) or 'failed',
--       with text '<target>: <diagnose summary>'. Cancelled → 'failed'.
--   I17 If the export does not start, there is no progress message.
--   I18 The provisional "finished" notification of 5c is gone.
--
-- The 5d tests listen to the Progress autocommand (pattern = source).
--
-- Step 5e: quickfix and opening the result (in finish).
--
--   I19 With items, the quickfix list is titled 'pandoc: <target>'. E and W
--       items carry the input document as file; context items
--       (type '') carry no file.
--   I20 If the current list is ours (title 'pandoc: …') it is replaced; if
--       it is someone else's (:grep, LSP…) a new one is created and theirs stays in the stack.
--       Success without items: our list is emptied; a foreign one is not touched.
--   I21 Error or timeout: the quickfix window opens WITHOUT taking the focus.
--       Warnings: it does not open.
--   I22 Cancelled: the quickfix list is not touched.
--   I23 Success, with output and the configured open → vim.ui.open(output). Never
--       on error or with open = false.
--   I24 If vim.ui.open returns an error → vim.notify WARN with that error.
--
-- with_fake sets the configured open = false: no test runs a real xdg-open.
-- The I23/I24 tests replace vim.ui.open with a recording function.
--
-- Step 5f: M.cancel() (:PandocDispatch cancel).
--
--   I25 Cancels (kill 15) the export of the CURRENT buffer; those of other
--       buffers go on. job, diagnose and finish do the rest.
--   I26 No export in that buffer → vim.notify INFO that says "no export running".
--   I27 cancel does NOT free M._running[buf]: only on_done does. Otherwise
--       an immediate run would start another process and the late on_done
--       of the cancelled one would delete the new handle.
--   I28 Cancelling twice in a row does not throw.
--
-- Step 4.5: the menu calls M.run with mode and toggles.
--
--   I29 _request_for(buf, target_id, opts) y _command_for(…, opts): opts =
--       { mode = 'file'|'buffer', toggles }. Without opts, 'file' and {}. The
--       toggles are COPIED into the request.
--   I30 M.run(target_id, opts), opts = { mode, toggles }. The toggles
--       reach pandoc's argv.
--   I31 Opening the result: mode 'open' → always; 'file' → never; without
--       mode → whatever the configured open says (the default).
--   I32 Unknown mode → ERROR "unknown mode" and no process.
--   I33 M.open() opens the menu (ui.open) and its actions go to M.run
--       (run) or M.repeat_last (repeat). Since 7.4 '?' is a menu screen:
--       neither action nor notification. :PandocDispatch without arguments opens the menu.
--
-- Step 4.6: buffer mode (pandoc's stdout to a buffer).
--
--   B1  mode 'buffer' → argv in buffer mode (no --output). Never vim.ui.open.
--   B2  On success (diagnose ok), stdout goes to the buffer
--       'pandoc://<target>/<document name>'.
--   B3  buftype=nofile, swapfile=false, bufhidden=hide; filetype that of the
--       target's extension (vim.filetype.match): html, markdown for gfm…
--   B4  Lines = stdout split on '\n', without the final empty one. Modifiable,
--       and left unmodified.
--   B5  If the buffer is not visible, vertical split on the right. If it is
--       visible, no other window opens. The focus stays on the document.
--   B6  Exporting again reuses the buffer and replaces its content.
--   B7  Error or cancellation: neither buffer nor window (quickfix, as in file).
--
-- Step 5.1: per-buffer state and repeat_last.
--
--   S1  When M.run STARTS the process it saves M._last[buf] = { target, mode,
--       toggles }. If it does not start (running, invalid mode, argv
--       error, pandoc not found) nothing is saved.
--   S2  M.open opens the menu with the buffer's saved toggles ({} if there
--       are none).
--   S3  M.run without opts.toggles uses the buffer's saved toggles.
--   S4  M.repeat_last() = M.run(target, { mode, toggles }) with what is saved
--       for the CURRENT buffer, without opening the menu.
--   S5  Nothing saved → vim.notify INFO "no previous export…", and no
--       process.
--   S6  What is saved is a COPY: modifying the toggles table that was
--       passed afterwards does not change it.
--   S7  Each buffer has its own.
--
-- Step 5.2: the configuration comes from config.get() (vim.g.pandoc_dispatch).
--
--   K1  cmd, pdf_engine, timeout, open and readers from vim.g reach the command
--       and the job.
--   K2  The targets and toggles of vim.g are used in the menu, in argv and in
--       buffer mode: a new target is exported with its key.
--   K3  Invalid configuration → vim.notify ERROR "invalid configuration: …"
--       with the path of the field; neither process nor menu.
--
-- Step 6.1: positions in the quickfix list.
--
--   G1  Each export passes --log=<temporary>.json (argv R12), a new file
--       per export.
--   G2  At the end, init reads that log, decodes it (vim.json.decode),
--       DELETES it and gives it to diagnose.parse(res, log). Without a log, or
--       with a log that is not JSON, log = nil: never an error.
--   G3  An item with source goes to <command cwd>/<source>, with lnum and col.
--       Without source, as before: the document (E and W) or nothing (context).
--
-- Step 6.2: LaTeX errors.
--
--   X6  Actions (type 'I') carry no file: they point at no line.
--
-- Step 7.1: defaults files.
--
--   F1  If the target has defaults, _request_for looks for the file with
--       defaults.candidates(name, document folder,
--       { XDG_DATA_HOME = $XDG_DATA_HOME, HOME = $HOME }); the first readable
--       one wins. req.provides = { citeproc = true } if
--       defaults.provides_citeproc(text); otherwise (or no file, or the
--       target has no defaults), req.provides = {}.
--   F2  A missing file is not a plugin error: pandoc starts anyway,
--       and its error (D14) says what is missing.
--   F3  The menu greys out (Inapt) the toggle that the profile of the chosen
--       target enables, looked up from the folder of the current buffer.
--
-- Step 7.2: the formats of the installed pandoc.
--
--   W3  M.output_formats(cmd) → set | nil, err. Runs
--       '<cmd> --list-output-formats' (synchronous, at most 5 s) the first
--       time for each cmd and stores the set (formats.parse) in
--       M._formats[cmd] (always the SAME table, for the tests). If it fails
--       (not executable, code ≠ 0, timeout) → nil and a message saying
--       what happened, and nothing is stored: the next call retries.
--
-- Step 7.3: the menu's 'x', another format.
--
--   O5  M.run(target_id, opts) accepts opts.target (a pd.Target, the one
--       from formats.target_for): it is valid for THAT export, as if it were
--       in the catalog, without changing the configuration. last[buf] keeps it
--       (last[buf].target_def), so repeat_last repeats the same format.
--   O6  The menu's 'other' action: output_formats(cfg.cmd); if it fails, ERROR
--       with the reason and nothing else. Otherwise vim.ui.select(sorted
--       formats, { prompt = 'Output format' }, …). Cancelling (nil) does
--       nothing; choosing f → M.run('x:' .. f, { target = formats.target_for(f),
--       toggles = those of the action }) (no mode: the configured open decides).
--
-- v0.2: the end event.
--
--   N1  Every export that STARTED fires the autocommand User
--       PandocDispatchDone exactly once, however it ends: success, error,
--       timeout or cancellation.
--   N2  It fires at the very end of finish: the quickfix list, the output
--       buffer and vim.ui.open are already done.
--   N3  An export that does not start (invalid configuration, already
--       running, pandoc not found…) fires nothing.
--   N4  ev.data = { buf, input, target, mode = 'file'|'buffer', output?,
--       output_buf?, ok, cancelled, summary }. output (absolute path) only
--       in file mode and ok; output_buf (the pandoc:// buffer) only in
--       buffer mode and ok. summary is diagnose's, as in the progress.
--   N5  running[buf] is already free: a handler may start another export
--       of the same buffer.
--   N6  A handler that throws does not break the export: everything the
--       export does happens before the event (N2), and Neovim itself
--       reports the error ('Error in User Autocommands for
--       "PandocDispatchDone"', with the traceback). The plugin adds no
--       message of its own. (Neovim also skips the handlers after the one
--       that failed; the plugin cannot change that.)
--
-- v0.2: a viewer per target.
--
--   P1  A target without viewer opens the result as before (I23, I24).
--   P2  A target with viewer (a list of strings), when the result is to be
--       opened: the plugin starts the viewer with vim.system, detached and
--       without a shell, with every '{output}' inside its elements replaced
--       by the absolute output path. vim.ui.open is not called.
--   P3  M._viewers[output] = pid of the viewer started for that output. The
--       next time that output is to be opened, if the process is still
--       alive (vim.uv.kill(pid, 0)) nothing is started: the viewer reloads
--       the file by itself. If it died, it is started again.
--   P4  If the viewer cannot start (not found…): WARN 'could not start the
--       viewer <viewer[1]>: <reason>'. The export is still a success.
--   P5  Like vim.ui.open (I31): never on error, in mode 'file' or
--       'buffer', nor without mode when the configured open is false.
--   P6  The viewer is started before PandocDispatchDone (N2): a handler
--       sees M._viewers[output].
--
-- The viewer of the tests is tests/bin/viewer: it logs its arguments to
-- $FAKE_VIEWER_LOG and sleeps $FAKE_VIEWER_SLEEP seconds.
--
-- v0.2: diagnostics in the buffer.
--
--   Q1  Namespace 'pandoc_dispatch'. At the end of an export that was not
--       cancelled, the buffer's diagnostics in that namespace are REPLACED
--       by the E and W items whose file is the document and that have
--       lnum: { lnum = lnum - 1, col = col - 1 (0 without col),
--       severity = ERROR | WARN, message = text, source = 'pandoc' }.
--   Q2  Items without position, of another file or of context (type ''
--       and 'I') only go to the quickfix list.
--   Q3  An export without such items clears them. A cancelled one does
--       not touch them (as I22 with the quickfix list).
--   Q4  Option diagnostics (boolean, default true). With false nothing is
--       published, and what an earlier export left is cleared.
--   Q5  If the buffer no longer exists when the export ends: nothing, and
--       no error.
--   Q6  They are published before PandocDispatchDone (N2).
--
-- v0.2: exporting a range of lines (part 1: run).
--
--   Z1  :[range]PandocDispatch run <id> → M.run(id, { range = { l1, l2 } })
--       (M.command(fargs, range)). Without a range, as before. (Part 2) A
--       range is also taken by menu and by no subcommand (Z7); with repeat
--       or cancel → WARN 'repeat uses the range of the last export' /
--       'cancel takes no range', and nothing else.
--   Z2  With opts.range: the buffer is saved first (I5); its lines go
--       through selection.slice, and the text (lines joined with '\n' plus
--       a final '\n') is pandoc's stdin; argv gets req.range (R16, R17).
--       An invalid range → ERROR with slice's error, and no process.
--   Z3  Items with source '' (stdin) and a line point to the document,
--       with lnum = selection.map(lnum): quickfix and diagnostics (Q1).
--   Z4  The progress text is '<id> (lines A–B): …' (exporting and the end);
--       the PandocDispatchDone data carry range = { A, B } (nil without).
--   Z5  Buffer mode: the output buffer is 'pandoc://<id>/<path>:A-B'.
--   Z6  (Part 2) A ranged export saves its range in last[buf].range; an
--       export of the whole document leaves last[buf].range = nil.
--
-- Part 2: the menu, repeat and visual mode.
--
--   Z7  :[range]PandocDispatch [menu] → M.open({ range = { l1, l2 } }).
--   Z8  With a range the menu's title is ' pandoc · lines A–B ' (U10);
--       without one, ' pandoc '.
--   Z9  The menu's actions carry the range: run → M.run(id, { mode,
--       toggles, range }); 'x' → M.run('x:<f>', { target, toggles, range }).
--   Z10 '.' in the menu repeats what was saved (M.repeat_last), with its own
--       range or none: the menu's range does not apply to it.
--   Z11 M.repeat_last passes the saved range: the same lines, as they are
--       NOW. A range that no longer fits → the ERROR of Y4, no process.
--   Z12 <Plug>(PandocDispatch) also exists in visual mode ('x'): it opens
--       the menu with the selected lines (whole lines, whatever the kind
--       of visual selection).
--
-- v0.3: exporting on save (watch).
--
--   T1  M.watch(buf) watches with the buffer's last export: its target, mode
--       and synthesised target ('x'); the toggles are the last ones at each
--       save (S3). Without one → WARN 'nothing to watch', not watching.
--       A buffer that is not a file → ERROR, not watching. Turning it on →
--       INFO 'watching: <target>'.
--   T2  M.watch(buf, target_id) watches with that target (mode nil: the
--       configured open), with or without a previous export. Watching
--       already: it changes the target, one export per save still.
--       Unknown target → ERROR that names it, nothing changes.
--   T3  M.unwatch(buf) stops (INFO 'stopped watching'); other buffers go on.
--       Deleting the buffer stops it too: no autocommand of the augroup
--       'pandoc_dispatch_watch' is left for it. M.watching(buf) → the
--       target id or nil.
--   T4  Turning it on does not export. Every write of the buffer
--       (BufWritePost) exports IT, even if it is not the current buffer
--       (:wa). Writing a buffer that is not watched exports nothing.
--   T5  A watched export opens its result only through the target's viewer
--       (started once, P4); without a viewer it opens nothing, whatever
--       open says. Buffer mode is kept: the output buffer is refreshed.
--   T6  Writing while that buffer's export runs: no WARN, no cancel. It is
--       marked pending and, when the export ends, it exports ONCE more,
--       however many writes came in between.
--   T7  A watched export that fails fills the quickfix list and the
--       diagnostics as always, but does NOT open the quickfix window.
--   T8  Ranges: if the last export was of a range, M.watch(buf) → WARN
--       'watch exports the whole document', not watching. With a target,
--       the whole document is exported. :[range]PandocDispatch watch → the
--       same WARN.
--   T9  The plugin's own save (I5) does not trigger the watch: a run on a
--       modified watched buffer is ONE export, without 'already running'.
--   T10 :PandocDispatch watch toggles; :PandocDispatch watch {target} turns
--       it on with that target. PandocDispatchDone carries watch = true in
--       the exports the watch started (absent in the rest).
--
-- v0.4: exporting the section at the cursor (sections.lua, M1–M5).
--
--   Z20 :PandocDispatch section → M.open({ section = <id> }) for the
--       section at the cursor; section {target} → M.run(target,
--       { section = <id> }). <Plug>(PandocDispatchSection) does the first.
--       'section' is a subcommand (completed).
--   Z21 Only when the buffer's reader (readers[filetype]) starts with
--       'markdown'; otherwise ERROR 'sections need markdown (this buffer is
--       read as <reader>)'. No section at the cursor → ERROR with
--       sections.find's message. In both cases no menu, no process.
--   Z22 M.run(id, { section = sec_id }) finds the section by its id when it
--       starts (after saving, I5) and exports its range as Z2–Z3, with
--       req.section (R18). Not found → ERROR 'section not found: <id>', no
--       process. M.open({ section = sec_id }) the same, before the menu.
--   Z23 The progress text is '<id> (§ <title>): …'; the output buffer is
--       'pandoc://<id>/<path>#<sec_id>'; the menu's title is
--       ' pandoc · § <title> '.
--   Z24 The menu's actions carry the section instead of a range: run →
--       M.run(id, { mode, toggles, section }); 'x' too.
--   Z25 last[buf].section = the id (and range = the lines of that export);
--       nil for other exports. M.repeat_last finds the section again by
--       its id: it follows the heading, wherever it is now.
--   Z26 M.watch(buf) after a section export watches the section: every
--       write finds it again. A write when it is gone → ERROR 'section not
--       found: <id>', and the watch goes on. M.watch(buf, target) watches
--       the whole document, as before.
--   Z27 PandocDispatchDone carries section = <id> and the range of that
--       export (nil without a section).
--   Z28 :[range]PandocDispatch section → WARN 'section takes no range', and
--       nothing else.
--
-- v0.5 — Definitions of a range or a section (rule Z29):
--
--   Z29 An export of a range or a section of a buffer read as markdown (as
--       Z21) also sends the notes and link references it uses that are
--       defined outside it (sections.needed, selection Y5); positions inside
--       them point at their lines of the document (Y6); the definitions in
--       it that nothing uses are sent as blank lines (sections.unused,
--       selection Y7). With another reader, a range is sent as before.
--
-- v0.6 — The output directory (rules OD1–OD3):
--
--   OD1 output_dir (config C11) reaches argv (R19) absolute: a relative one
--       from the document's directory, '~' expanded, normalized.
--   OD2 In file mode the directory is created, with its parents, before
--       pandoc runs. If it cannot be → ERROR 'cannot create the output
--       directory <dir>: <why>', and no process. Buffer mode creates
--       nothing.
--   OD3 The file inside it is what the rest sees: the end event's output
--       and the viewer's {output}.

local pd = require('pandoc_dispatch')

-- Changes one key of vim.g.pandoc_dispatch. vim.g returns COPIES:
-- vim.g.pandoc_dispatch.open = false would do nothing; the whole table has
-- to be reassigned.
local function set_cfg(key, value)
  local g = vim.g.pandoc_dispatch or {}
  g[key] = value
  vim.g.pandoc_dispatch = g
end

-- Buffer tied to a real file in a temporary directory.
-- Returns buf, path and dir; cleaned up with cleanup(buf, dir).
-- mtime (optional): modification time set BEFORE loading.
local function file_buffer(name, lines, filetype, mtime)
  -- The real path: the temporary directory may be behind a symbolic link
  -- (/var → /private/var on macOS), and Neovim resolves it in buffer names.
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  dir = assert(vim.uv.fs_realpath(dir))
  local path = dir .. '/' .. name
  vim.fn.writefile(lines, path)
  if mtime then
    vim.uv.fs_utime(path, mtime, mtime)
  end

  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  vim.bo[buf].filetype = filetype or ''
  return buf, path, dir
end

-- The argv without --log=…: since 6.1 every export has a different
-- temporary log, which is not part of what is compared.
local function without_log(argv)
  if not argv then
    return nil
  end
  return vim.tbl_filter(function(a)
    return not a:find('^%-%-log=')
  end, argv)
end

local function cleanup(buf, dir)
  if vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_buf_delete(buf, { force = true })
  end
  if dir then
    vim.fn.delete(dir, 'rf')
  end
end

local suite = {}

-- I1 ---------------------------------------------------------------------------
suite.test_5a_01_catalog_has_readers = function(t)
  local catalog = t.load_pure('pandoc_dispatch.targets')
  t.ok(type(catalog.readers) == 'table', 'targets.lua must expose M.readers')
  for ft, reader in pairs({ markdown = 'markdown', org = 'org', rst = 'rst', tex = 'latex' }) do
    t.eq(catalog.readers[ft], reader, 'reader of ' .. ft)
  end
end

-- I2 ---------------------------------------------------------------------------
suite.test_5a_02_default_config = function(t)
  local defaults = require('pandoc_dispatch.config').defaults
  t.eq(
    { defaults.cmd, defaults.pdf_engine, defaults.timeout, defaults.open },
    { 'pandoc', 'xelatex', 120000, true }
  )
end

-- I3 ---------------------------------------------------------------------------
suite.test_5a_03_complete_request = function(t)
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local req, err = pd._request_for(buf, 'html')

  t.eq(err, nil, 'error inesperado')
  t.eq(req, {
    path = path,
    filetype = 'markdown',
    target_id = 'html',
    mode = 'file',
    toggles = {},
    pdf_engine = 'xelatex',
    readers = require('pandoc_dispatch.targets').readers,
    provides = {}, -- 7.1 (F1): html has no defaults
  })
  t.ok(req.path:sub(1, 1) == '/', 'the path must be absolute')
  cleanup(buf, dir)
end

suite.test_5a_04_pdf_engine_comes_from_config = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = vim.g.pandoc_dispatch
  set_cfg('pdf_engine', 'lualatex')

  local req = pd._request_for(buf, 'pdf')
  vim.g.pandoc_dispatch = before -- restore BEFORE checking
  cleanup(buf, dir)

  t.eq(req and req.pdf_engine, 'lualatex')
end

suite.test_5a_05_empty_filetype_passed_as_is = function(t)
  -- argv.build already knows what to do: no --from (R4).
  local buf, _, dir = file_buffer('notas.txt', { 'hola' }, '')
  local req = pd._request_for(buf, 'html')
  cleanup(buf, dir)
  t.eq(req and req.filetype, '')
end

-- I4 ---------------------------------------------------------------------------
suite.test_5a_06_buffer_without_name_is_an_error = function(t)
  local buf = vim.api.nvim_create_buf(true, false)
  local req, err = pd._request_for(buf, 'html')
  cleanup(buf)

  t.eq(req, nil, 'expected an error, not a request')
  t.ok(type(err) == 'string' and err:find('file'),
    'the error should mention that there is no file; it was: ' .. tostring(err))
end

suite.test_5a_07_buffer_that_is_not_a_file_is_an_error = function(t)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, '/tmp/no-es-un-fichero.md')
  vim.bo[buf].buftype = 'nofile'
  local req, err = pd._request_for(buf, 'html')
  cleanup(buf)

  t.eq(req, nil, 'a nofile buffer cannot be exported')
  t.ok(type(err) == 'string', 'it must return an error message')
end

-- I5 ---------------------------------------------------------------------------
suite.test_5a_08_modified_buffer_is_saved = function(t)
  local buf, path, dir = file_buffer('notas.md', { 'viejo' }, 'markdown')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'nuevo' })
  t.ok(vim.bo[buf].modified, 'precondition: the buffer must be modified')

  pd._request_for(buf, 'html')
  local on_disk = vim.fn.readfile(path)
  local modified = vim.bo[buf].modified
  cleanup(buf, dir)

  t.eq(on_disk, { 'nuevo' }, 'pandoc would read the old version from disk')
  t.eq(modified, false)
end

suite.test_5a_09_unchanged_buffer_is_not_written = function(t)
  -- The file is born with a known old mtime: if _request_for wrote
  -- without changes (:write instead of :update), it would change.
  -- - Deleting the file does not work: :update also writes if it is missing.
  -- - The mtime is set BEFORE loading: if it changes later, Neovim thinks
  --   someone touched the file from outside and :write refuses to write.
  local buf, path, dir = file_buffer('notas.md', { 'hola' }, 'markdown', 1000000000)

  pd._request_for(buf, 'html')
  local mtime = vim.uv.fs_stat(path).mtime.sec
  cleanup(buf, dir)

  t.eq(mtime, 1000000000, 'it wrote the file although the buffer had no changes')
end

-- I6 ---------------------------------------------------------------------------
suite.test_5a_10_works_on_buf_even_if_not_current = function(t)
  local buf, path, dir = file_buffer('otro.md', { 'viejo' }, 'markdown')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'nuevo' })
  local current = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(current) -- the current one is ANOTHER buffer, without a name

  local req, err = pd._request_for(buf, 'html')
  local on_disk = vim.fn.readfile(path)
  cleanup(buf, dir)
  cleanup(current)

  t.eq(err, nil, 'it used the current buffer (without a name) instead of buf')
  t.eq(req and req.path, path)
  t.eq(on_disk, { 'nuevo' }, 'it saved the current buffer instead of buf')
end

-- 5b ---------------------------------------------------------------------------

-- I7 ---------------------------------------------------------------------------
suite.test_5b_01_complete_command = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local c, err = pd._command_for(buf, 'html')
  cleanup(buf, dir)

  t.eq(err, nil, 'error inesperado')
  t.eq(c, {
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=notas.html', '--', 'notas.md' },
    cwd = dir,
    output = dir .. '/notas.html',
  })
end

-- I8 ---------------------------------------------------------------------------
suite.test_5b_02_cmd1_comes_from_config = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = vim.g.pandoc_dispatch
  set_cfg('cmd', '/path/to/fake')

  local c = pd._command_for(buf, 'html')
  vim.g.pandoc_dispatch = before -- restore BEFORE checking
  cleanup(buf, dir)

  t.ok(c, 'expected a command')
  t.eq(c.cmd[1], '/path/to/fake')
  t.eq(vim.list_slice(c.cmd, 2),
    { '--from=markdown', '--to=html', '--output=notas.html', '--', 'notas.md' },
    'the rest of argv must not change')
end

-- I7 (whole chain: configuration → request → build) ---------------------------------
suite.test_5b_03_pdf_engine_reaches_argv = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = vim.g.pandoc_dispatch
  set_cfg('pdf_engine', 'lualatex')

  local c = pd._command_for(buf, 'pdf')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.ok(c, 'expected a command')
  t.ok(vim.tbl_contains(c.cmd, '--pdf-engine=lualatex'),
    '--pdf-engine=lualatex missing in: ' .. table.concat(c.cmd, ' '))
end

suite.test_5b_04_catalog_readers_reach_argv = function(t)
  local buf, _, dir = file_buffer('notas.org', { '* Hola' }, 'org')
  local c = pd._command_for(buf, 'html')
  cleanup(buf, dir)

  t.eq(c and c.cmd[2], '--from=org')
end

-- I9 ---------------------------------------------------------------------------
suite.test_5b_05_request_error_as_is = function(t)
  local buf = vim.api.nvim_create_buf(true, false)
  local c, err = pd._command_for(buf, 'html')
  local _, req_err = pd._request_for(buf, 'html')
  cleanup(buf)

  t.eq(c, nil, 'expected an error, not a command')
  t.eq(err, req_err, 'it must be the same message _request_for gives')
end

suite.test_5b_06_build_error_as_is = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local c, err = pd._command_for(buf, 'epub')
  cleanup(buf, dir)

  t.eq(c, nil, 'expected an error, not a command')
  t.ok(type(err) == 'string' and err:find('epub'),
    'the argv.build error should mention epub; it was: ' .. tostring(err))
end

-- 5c ---------------------------------------------------------------------------

local WAIT_MS = 3000

-- Runs body(notes) with the fake pandoc configured, the env variables
-- set, open = false (no xdg-open in the tests) and vim.notify captured
-- into notes. It restores EVERYTHING even if body fails, so as not to
-- pollute the tests that come after.
local function with_fake(t, env, body)
  local saved = { g = vim.g.pandoc_dispatch, notify = vim.notify }
  local notes = {}
  set_cfg('cmd', t.root .. '/tests/bin/pandoc')
  set_cfg('open', false)
  for k, v in pairs(env or {}) do
    vim.env[k] = v
  end
  ---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
  vim.notify = function(msg, level)
    notes[#notes + 1] = { msg = msg, level = level }
  end

  local ok, e = pcall(body, notes)

  -- Leave no live processes, and wait for THEIR on_done to remove them from
  -- _running: otherwise their callback would arrive during the next test (and,
  -- since 5d, with a Progress event that test would pick up). It goes BEFORE
  -- restoring: that late on_done must still see open = false.
  for _, handle in pairs(pd._running or {}) do
    handle:kill(9)
  end
  vim.wait(WAIT_MS, function() return next(pd._running or {}) == nil end, 10)

  vim.notify = saved.notify
  vim.g.pandoc_dispatch = saved.g
  for k in pairs(env or {}) do
    vim.env[k] = nil
  end
  if not ok then
    error(e, 0) -- 0: the message already carries its position
  end
end

-- First note with that level whose text contains pattern (literal text).
local function find_note(notes, level, pattern)
  for _, n in ipairs(notes) do
    if n.level == level and n.msg:find(pattern, 1, true) then
      return n
    end
  end
  return nil
end

local function show(notes)
  return vim.inspect(notes, { newline = ' ', indent = '' })
end

local function wait_free(buf)
  return vim.wait(WAIT_MS, function() return pd._running[buf] == nil end, 10)
end

-- I10, I11 -----------------------------------------------------------------------
suite.test_5c_01_registers_the_handle_and_removes_it_at_the_end = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_SLEEP = '0.3' }, function()
    pd.run('html')
    t.ok(pd._running and pd._running[buf], 'M._running[buf] must hold the handle while it lasts')
    t.ok(wait_free(buf), 'M._running[buf] was not removed at the end')
  end)
  cleanup(buf, dir)
end

-- I10 ---------------------------------------------------------------------------
suite.test_5c_02_the_process_gets_cwd_and_argv = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)
  local dump = dir .. '/argv.txt'

  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    pd.run('html')
    t.ok(wait_free(buf), 'the export did not finish')
  end)

  local got = assert(without_log(vim.fn.readfile(dump))) -- 6.1 checks the --log
  got[1] = vim.uv.fs_realpath(got[1])
  local expected = { vim.uv.fs_realpath(dir), '--from=markdown', '--to=html', '--output=notas.html', '--', 'notas.md' }
  cleanup(buf, dir)
  t.eq(got, expected)
end

-- I12 ---------------------------------------------------------------------------
suite.test_5c_03_second_export_rejected = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function(notes)
    pd.run('html')
    local first = pd._running[buf]
    pd.run('html')

    t.ok(find_note(notes, vim.log.levels.WARN, 'already running'),
      'expected a WARN mentioning "already running"; notifications: ' .. show(notes))
    t.ok(pd._running[buf] == first, 'the second call must not replace the handle')
  end)
  cleanup(buf, dir)
end

-- I13 ---------------------------------------------------------------------------
suite.test_5c_04_command_for_error_is_notified = function(t)
  local buf = vim.api.nvim_create_buf(true, false) -- without a name
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, {}, function(notes)
    pd.run('html')
    local _, expected = pd._command_for(buf, 'html')
    t.ok(find_note(notes, vim.log.levels.ERROR, 'pandoc-dispatch: ' .. expected),
      'expected an ERROR "pandoc-dispatch: ' .. expected .. '"; notifications: ' .. show(notes))
    t.eq(pd._running[buf], nil, 'it must register nothing')
  end)
  cleanup(buf)
end

-- I14 ---------------------------------------------------------------------------
suite.test_5c_05_missing_executable = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, {}, function(notes)
    set_cfg('cmd', '/no/existe/pandoc') -- with_fake restores it
    pd.run('html')
    t.ok(find_note(notes, vim.log.levels.ERROR, 'checkhealth'),
      'expected an ERROR mentioning checkhealth; notifications: ' .. show(notes))
    t.eq(next(pd._running), nil, 'M._running must stay empty')
  end)
  cleanup(buf, dir)
end

-- I10 ---------------------------------------------------------------------------
suite.test_5c_06_config_timeout_reaches_the_job = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    set_cfg('timeout', 200) -- with_fake restores it
    local t0 = vim.uv.hrtime()
    pd.run('html')
    t.ok(wait_free(buf), 'it did not finish: is the configured timeout passed to job.run?')
    local secs = (vim.uv.hrtime() - t0) / 1e9
    t.ok(secs < 1, ('with a 200 ms timeout it took %.1f s'):format(secs))
  end)
  cleanup(buf, dir)
end

-- I11 ---------------------------------------------------------------------------
suite.test_5c_07_a_pandoc_error_also_frees = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' }, function()
    pd.run('html')
    t.ok(wait_free(buf), 'after an error, M._running[buf] must be free')
  end)
  cleanup(buf, dir)
end

-- 5d ---------------------------------------------------------------------------

-- Like with_fake, but it also collects the Progress events of pandoc_dispatch
-- into events ({ id, status, title, text }). The autocommand is always deleted.
local function with_progress(t, env, body)
  local events = {}
  local group = vim.api.nvim_create_augroup('test_pandoc_dispatch_progress', { clear = true })
  vim.api.nvim_create_autocmd('Progress', {
    group = group,
    pattern = 'pandoc_dispatch',
    callback = function(ev)
      events[#events + 1] = {
        id = ev.data.id,
        status = ev.data.status,
        title = ev.data.title,
        text = table.concat(ev.data.text or {}),
      }
    end,
  })

  local ok, e = pcall(with_fake, t, env, function(notes)
    body(events, notes)
  end)
  vim.api.nvim_del_augroup_by_id(group)
  if not ok then
    error(e, 0)
  end
end

-- Exports buf to html with env and returns the progress events and the notes.
local function export_and_wait(t, buf, env)
  local events, notes
  with_progress(t, env, function(ev, n)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.ok(wait_free(buf), 'the export did not finish')
    events, notes = ev, n
  end)
  return events, notes
end

-- Checks an ending: two events, same id, expected status and text.
local function check_final(t, events, buf, status, text)
  t.eq(#events, 2, 'expected 2 events (running and final): ' .. show(events))
  t.eq(events[2], { id = 'pandoc_dispatch.' .. buf, status = status, title = 'pandoc', text = text })
end

-- I15 ---------------------------------------------------------------------------
suite.test_5d_01_running_on_start = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_progress(t, { FAKE_PANDOC_SLEEP = '0.3' }, function(events)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.eq(events[1], {
      id = 'pandoc_dispatch.' .. buf, status = 'running', title = 'pandoc', text = 'html: exporting…',
    })
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  cleanup(buf, dir)
end

-- I16 ---------------------------------------------------------------------------
suite.test_5d_02_success_same_id = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events = export_and_wait(t, buf, {})
  cleanup(buf, dir)
  check_final(t, events, buf, 'success', 'html: ok')
end

suite.test_5d_03_success_with_warnings = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events = export_and_wait(t, buf, { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt' })
  cleanup(buf, dir)
  check_final(t, events, buf, 'success', 'html: 1 warning')
end

suite.test_5d_04_latex_error = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events = export_and_wait(t, buf, {
    FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt',
  })
  cleanup(buf, dir)
  check_final(t, events, buf, 'failed', 'html: missing footnote.sty')
end

suite.test_5d_05_timeout = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_progress(t, { FAKE_PANDOC_SLEEP = '5' }, function(ev)
    set_cfg('timeout', 200) -- with_fake restores it
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.ok(wait_free(buf), 'it did not end by timeout')
    events = ev
  end)
  cleanup(buf, dir)
  check_final(t, events, buf, 'failed', 'html: timed out')
end

suite.test_5d_06_cancelled_is_failed = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_progress(t, { FAKE_PANDOC_SLEEP = '5' }, function(ev)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    assert(pd._running[buf]):kill(15)
    t.ok(wait_free(buf), 'it did not finish on cancel')
    events = ev
  end)
  cleanup(buf, dir)
  check_final(t, events, buf, 'failed', 'html: cancelled')
end

-- I17 ---------------------------------------------------------------------------
suite.test_5d_07_no_progress_if_it_does_not_start = function(t)
  local unnamed = vim.api.nvim_create_buf(true, false)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_progress(t, {}, function(events)
    vim.api.nvim_set_current_buf(unnamed)
    pd.run('html') -- buffer without a file

    set_cfg('cmd', '/no/existe/pandoc') -- with_fake restores it
    vim.api.nvim_set_current_buf(buf)
    pd.run('html') -- missing executable

    vim.wait(100)
    t.eq(events, {}, 'there must be no progress if the export does not start')
  end)
  cleanup(unnamed)
  cleanup(buf, dir)
end

-- I15 (one id per buffer) -----------------------------------------------------------
suite.test_5d_08_two_buffers_two_ids = function(t)
  local b1, _, d1 = file_buffer('uno.md', { '# Uno' }, 'markdown')
  local b2, _, d2 = file_buffer('dos.md', { '# Dos' }, 'markdown')

  with_progress(t, { FAKE_PANDOC_SLEEP = '0.3' }, function(events)
    vim.api.nvim_set_current_buf(b1)
    pd.run('html')
    vim.api.nvim_set_current_buf(b2)
    pd.run('html')

    t.eq(#events, 2, 'expected two running: ' .. show(events))
    t.ok(events[1].id ~= events[2].id, 'two buffers cannot share an id: ' .. show(events))
    t.ok(wait_free(b1) and wait_free(b2), 'the exports did not finish')
  end)
  cleanup(b1, d1)
  cleanup(b2, d2)
end

-- I18 ---------------------------------------------------------------------------
suite.test_5d_09_no_provisional_notification = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes = export_and_wait(t, buf, {})
  cleanup(buf, dir)
  t.eq(notes, {}, 'progress replaces the notifications: ' .. show(notes))
end

-- 5e ---------------------------------------------------------------------------

local LATEX_43 = { FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' }
local AVISO = { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt' }

-- Empty quickfix (no lists in the stack) and window closed.
local function reset_qf()
  vim.cmd('cclose')
  vim.fn.setqflist({}, 'f')
end

-- A foreign list, like the one :grep would leave.
local function foreign_list()
  vim.fn.setqflist({}, ' ', { title = 'grep', items = { { filename = '/tmp/x.c', lnum = 1, text = 'hit' } } })
end

local function qf_title()
  return vim.fn.getqflist({ title = 0 }).title
end

local function qf_stack_size()
  return vim.fn.getqflist({ nr = '$' }).nr
end

local function qf_window_open()
  return vim.fn.getqflist({ winid = 0 }).winid ~= 0
end

-- Exports buf to html (the fake pandoc with env) inside with_fake and waits.
-- If open_result is given, replaces vim.ui.open with a function that saves
-- the paths in opened and returns open_result (e.g. { nil, 'error' }).
local function export5e(t, buf, env, open_result)
  local opened = {}
  local notes
  local real_open = vim.ui.open
  local ok, e = pcall(with_fake, t, env, function(n)
    notes = n
    if open_result then
      set_cfg('open', true) -- with_fake restores it
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.open = function(path)
        opened[#opened + 1] = path
        return open_result[1], open_result[2]
      end
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  vim.ui.open = real_open
  if not ok then
    error(e, 0)
  end
  return opened, notes
end

-- I19 ---------------------------------------------------------------------------
suite.test_5e_01_error_fills_the_quickfix = function(t)
  reset_qf()
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)

  local items = vim.fn.getqflist()
  local title = qf_title()
  reset_qf()
  cleanup(buf, dir)

  t.eq(title, 'pandoc: html')
  t.ok(#items > 1, 'expected several items (E and context): ' .. show(items))
  t.eq({ items[1].type, items[1].text }, { 'E', "LaTeX Error: File `footnote.sty' not found." })
  -- By buffer number, not by name: nvim_buf_get_name(0) would be the
  -- CURRENT buffer (the document) and would pass even without a file.
  t.eq(items[1].bufnr, buf, 'the E item must point at the document (' .. path .. ')')
end

-- I21 ---------------------------------------------------------------------------
suite.test_5e_02_error_opens_the_window_keeping_the_focus = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)
  local win = vim.api.nvim_get_current_win()
  export5e(t, buf, LATEX_43)

  local opened = qf_window_open()
  local current = vim.api.nvim_get_current_win()
  reset_qf()
  cleanup(buf, dir)

  t.ok(opened, 'with an error, the quickfix window must open')
  t.eq(current, win, 'opening the quickfix must not move the cursor (:wincmd p missing)')
end

-- I19 ---------------------------------------------------------------------------
suite.test_5e_03_context_without_file = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)

  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  -- Without this, with an empty quickfix the loop would check nothing.
  t.ok(#items > 1, 'expected context items: ' .. show(items))
  -- Since 6.2 there are also actions (type 'I'): 62_01 checks them.
  for i = 2, #items do
    if items[i].type ~= 'I' then
      t.eq({ items[i].type, items[i].bufnr }, { '', 0 },
        ('item %d is context: no type and no file'):format(i))
    end
  end
end

-- I19, I21 ----------------------------------------------------------------------
suite.test_5e_04_warnings_without_opening_the_window = function(t)
  reset_qf()
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, AVISO)

  local items = vim.fn.getqflist()
  local opened = qf_window_open()
  reset_qf()
  cleanup(buf, dir)

  t.eq(#items, 1, 'one warning, one item: ' .. show(items))
  t.eq({ items[1].type, items[1].bufnr }, { 'W', buf }, 'the warning must point at the document (' .. path .. ')')
  t.ok(not opened, 'warnings must not open the window')
end

-- I20 ---------------------------------------------------------------------------
suite.test_5e_05_success_does_not_touch_a_foreign_list = function(t)
  reset_qf()
  foreign_list()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, {})

  local got = { qf_title(), qf_stack_size(), #vim.fn.getqflist() }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'grep', 1, 1 }, 'a clean success must not touch the :grep list')
end

suite.test_5e_06_success_empties_our_list = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43) -- leaves our list with errors
  export5e(t, buf, {})       -- and now it succeeds

  local got = { qf_title(), qf_stack_size(), #vim.fn.getqflist() }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'pandoc: html', 1, 0 }, 'old errors must not stay in the quickfix')
end

suite.test_5e_07_error_respects_a_foreign_list = function(t)
  reset_qf()
  foreign_list()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)

  local got = { qf_title(), qf_stack_size(), vim.fn.getqflist({ nr = 1, title = 0 }).title }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'pandoc: html', 2, 'grep' }, 'the :grep list must stay below in the stack')
end

-- I22 ---------------------------------------------------------------------------
suite.test_5e_08_cancelled_does_not_touch_the_quickfix = function(t)
  reset_qf()
  foreign_list()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    vim.wait(100)
    assert(pd._running[buf]):kill(15)
    t.ok(wait_free(buf), 'it did not finish on cancel')
  end)

  local got = { qf_title(), qf_stack_size(), qf_window_open() }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'grep', 1, false }, 'cancelling must not touch the quickfix')
end

-- I23 ---------------------------------------------------------------------------
suite.test_5e_09_success_opens_the_result = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = export5e(t, buf, {}, { {}, nil })
  cleanup(buf, dir)

  t.eq(opened, { dir .. '/notas.html' })
end

suite.test_5e_10_does_not_open_on_error = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = export5e(t, buf, LATEX_43, { {}, nil })
  reset_qf()
  cleanup(buf, dir)

  t.eq(opened, {}, 'with an error there is nothing to open')
end

suite.test_5e_11_does_not_open_if_open_is_false = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = {}
  local real_open = vim.ui.open
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.open = function(path)
    opened[#opened + 1] = path
    return {}, nil
  end
  local ok, e = pcall(export5e, t, buf, {}) -- with_fake leaves open = false
  vim.ui.open = real_open
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.eq(opened, {}, 'with open = false nothing opens')
end

-- I24 ---------------------------------------------------------------------------
suite.test_5e_12_error_when_opening_is_notified = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes = export5e(t, buf, {}, { nil, 'xdg-open not found' })
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.WARN, 'xdg-open not found'),
    'expected a WARN with the error of vim.ui.open; notifications: ' .. show(notes))
end

-- 5f ---------------------------------------------------------------------------

local SLEEP = { FAKE_PANDOC_SLEEP = '5' }

-- I25 ---------------------------------------------------------------------------
suite.test_5f_01_cancels_the_current_buffer_one = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local secs
  local events
  with_progress(t, SLEEP, function(ev)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local t0 = vim.uv.hrtime()
    pd.cancel()
    t.ok(wait_free(buf), 'the export did not finish after cancel')
    secs = (vim.uv.hrtime() - t0) / 1e9
    events = ev
  end)
  cleanup(buf, dir)

  t.ok(secs < 1, ('cancelling took %.1f s'):format(secs))
  check_final(t, events, buf, 'failed', 'html: cancelled')
end

-- I26 ---------------------------------------------------------------------------
suite.test_5f_02_without_export_notifies = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local ok, e
  with_fake(t, {}, function(notes)
    vim.api.nvim_set_current_buf(buf)
    ok, e = pcall(pd.cancel)
    t.ok(ok, 'cancel without an export must not throw: ' .. tostring(e))
    t.ok(find_note(notes, vim.log.levels.INFO, 'no export running'),
      'expected an INFO saying "no export running"; notifications: ' .. show(notes))
  end)
  cleanup(buf, dir)
end

-- I25 ---------------------------------------------------------------------------
suite.test_5f_03_does_not_touch_other_buffers = function(t)
  local b1, _, d1 = file_buffer('uno.md', { '# Uno' }, 'markdown')
  local b2, _, d2 = file_buffer('dos.md', { '# Dos' }, 'markdown')

  with_fake(t, SLEEP, function()
    vim.api.nvim_set_current_buf(b1)
    pd.run('html')
    vim.api.nvim_set_current_buf(b2)
    pd.run('html')

    pd.cancel() -- in b2
    t.ok(wait_free(b2), 'the one of b2 should have been cancelled')
    vim.wait(200)
    t.ok(pd._running[b1] ~= nil, 'the one of b1 should not have been cancelled')
  end) -- with_fake kills the one of b1 on the way out
  cleanup(b1, d1)
  cleanup(b2, d2)
end

-- I27 ---------------------------------------------------------------------------
suite.test_5f_04_only_on_done_frees = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_fake(t, SLEEP, function(notes)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local first = pd._running[buf]
    pd.cancel()

    -- Without turning the event loop: on_done cannot have arrived yet.
    t.ok(pd._running[buf] == first, 'cancel must not free _running: on_done does')
    pd.run('html') -- immediate: must be rejected, the old process is still dying
    t.ok(find_note(notes, vim.log.levels.WARN, 'already running'),
      'a run right after cancel should have been rejected; notifications: ' .. show(notes))

    t.ok(wait_free(buf), 'on_done should have freed the buffer')
  end)
  cleanup(buf, dir)
end

-- I28 ---------------------------------------------------------------------------
suite.test_5f_05_cancel_twice = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_fake(t, SLEEP, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local ok, e = pcall(function()
      pd.cancel()
      pd.cancel()
    end)
    t.ok(ok, 'cancelling twice must not throw: ' .. tostring(e))
    t.ok(wait_free(buf), 'it did not finish')
  end)
  cleanup(buf, dir)
end

-- I25 (end to end: subcommand → M.cancel) ------------------------------------
suite.test_5f_06_cancel_subcommand = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local secs

  with_fake(t, SLEEP, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local t0 = vim.uv.hrtime()
    pd.command({ 'cancel' })
    t.ok(wait_free(buf), 'the cancel subcommand did not cancel')
    secs = (vim.uv.hrtime() - t0) / 1e9
  end)
  cleanup(buf, dir)

  t.ok(secs < 1, ('cancelling took %.1f s'):format(secs))
end

-- 4.5 --------------------------------------------------------------------------

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end

local function float_count()
  local n = 0
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      n = n + 1
    end
  end
  return n
end

-- Exports buf to html with M.run(target, opts) and the fake pandoc. config_open
-- sets the configured open. Returns the opened paths, the notifications and the
-- argv pandoc got (nil if it did not start).
local function run45(t, buf, target, opts, config_open)
  local dir = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ':h')
  local dump = dir .. '/argv45.txt'
  local opened, notes = {}, nil
  local real_open = vim.ui.open
  local ok, e = pcall(with_fake, t, { FAKE_PANDOC_ARGV = dump }, function(n)
    notes = n
    set_cfg('open', config_open) -- with_fake restores it
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.open = function(path)
      opened[#opened + 1] = path
      return {}, nil
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run(target, opts)
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  vim.ui.open = real_open
  if not ok then
    error(e, 0)
  end
  local argv = vim.fn.filereadable(dump) == 1 and vim.fn.readfile(dump) or nil
  return opened, notes, argv
end

local function has(list, value)
  return vim.tbl_contains(list or {}, value)
end

-- I29 ---------------------------------------------------------------------------
suite.test_45_01_request_with_mode_and_toggles = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local toggles = { toc = true }
  local req, err = pd._request_for(buf, 'html', { mode = 'buffer', toggles = toggles })
  toggles.toc = false -- modify the original afterwards
  cleanup(buf, dir)

  t.eq(err, nil, 'error inesperado')
  t.eq({ req.mode, req.toggles }, { 'buffer', { toc = true } },
    'the request must carry the mode and a COPY of the toggles')
end

suite.test_45_02_command_for_passes_the_toggles = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local c = pd._command_for(buf, 'html', { mode = 'file', toggles = { toc = true } })
  cleanup(buf, dir)

  t.ok(c and has(c.cmd, '--toc'), 'the command must carry --toc: ' .. vim.inspect(c))
end

-- I30 ---------------------------------------------------------------------------
suite.test_45_03_run_takes_the_toggles_to_pandoc = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, _, argv = run45(t, buf, 'html', { mode = 'file', toggles = { toc = true, number_sections = true } }, false)
  cleanup(buf, dir)

  t.ok(has(argv, '--toc') and has(argv, '--number-sections'),
    'pandoc must get --toc and --number-sections: ' .. vim.inspect(argv))
end

-- I31 ---------------------------------------------------------------------------
suite.test_45_04_open_opens_even_if_config_says_no = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = run45(t, buf, 'html', { mode = 'open' }, false)
  cleanup(buf, dir)
  t.eq(opened, { dir .. '/notas.html' })
end

suite.test_45_05_file_does_not_open_even_if_config_says_yes = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = run45(t, buf, 'html', { mode = 'file' }, true)
  cleanup(buf, dir)
  t.eq(opened, {})
end

suite.test_45_06_without_mode_config_decides = function(t)
  local got = {}
  for _, config_open in ipairs({ true, false }) do
    local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
    got[#got + 1] = #run45(t, buf, 'html', nil, config_open)
    cleanup(buf, dir)
  end
  t.eq(got, { 1, 0 }, 'without mode: opens if the configured open says so, otherwise not')
end

-- I32 ---------------------------------------------------------------------------
suite.test_45_08_unknown_mode = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes, argv = run45(t, buf, 'html', { mode = 'pdf' }, false)
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.ERROR, 'unknown mode'),
    'expected an ERROR "unknown mode": ' .. show(notes))
  t.eq(argv, nil, 'pandoc must not start')
end

-- I33 (end to end: keys → fsm → ui → M.run → pandoc) ---------------------------
suite.test_45_09_menu_exports_the_document = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'

  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    t.eq(float_count(), 1, 'M.open must open the menu')
    feed('-')
    feed('t')
    feed('h')
    feed('f')
    t.eq(float_count(), 0, 'the menu must close')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local argv = vim.fn.filereadable(dump) == 1 and vim.fn.readfile(dump) or nil
  cleanup(buf, dir)

  t.ok(has(argv, '--to=html') and has(argv, '--toc') and has(argv, 'notas.md'),
    'pandoc should have exported notas.md to html with --toc: ' .. vim.inspect(argv))
end

suite.test_45_10_dot_repeats_and_help_is_a_screen = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local repeated = 0
  local real = pd.repeat_last
  pd.repeat_last = function() repeated = repeated + 1 end

  local ok, e = pcall(with_fake, t, {}, function(notes)
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('.')
    t.eq(repeated, 1, '"." must call M.repeat_last')

    pd.open()
    feed('?')
    local first -- first line of the float (menu_lines is further down)
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_config(win).relative ~= '' then
        first = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, 1, false)[1]
      end
    end
    t.eq(first, ' Help  (? or <BS> to go back)', 'the menu stays open, with the help')
    t.eq(notes, {}, '"?" no longer notifies anything')
    feed('q')
  end)
  pd.repeat_last = real
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end
end

suite.test_45_11_command_without_arguments_opens_the_menu = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)
  local ok, e = pcall(pd.command, {})
  local n = float_count()
  if n > 0 then
    feed('q')
  end
  cleanup(buf, dir)

  t.ok(ok, tostring(e))
  t.eq(n, 1, ':PandocDispatch without arguments must open the menu')
end

-- 4.6 --------------------------------------------------------------------------

local HTML_OUT = { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }
local HTML_LINES = { '<h1 id="hola">Hola</h1>', '<p>Párrafo con tilde.</p>' }

local function out_name(target, buf)
  return ('pandoc://%s/%s'):format(target, vim.api.nvim_buf_get_name(buf))
end

-- Number of the output buffer, or nil if it does not exist.
local function out_buf(target, buf)
  local n = vim.fn.bufnr(out_name(target, buf))
  return n > 0 and n or nil
end

-- A single window and no pandoc:// buffer from earlier tests.
local function reset_out()
  vim.cmd('silent! only')
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(b):find('^pandoc://') then
      vim.api.nvim_buf_delete(b, { force = true })
    end
  end
end

-- Exports buf in buffer mode and waits. Returns notes and what vim.ui.open opened.
local function export46(t, buf, target, env, config_open)
  local opened, notes = {}, nil
  local real_open = vim.ui.open
  local ok, e = pcall(with_fake, t, env, function(n)
    notes = n
    set_cfg('open', config_open or false)
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.open = function(path)
      opened[#opened + 1] = path
      return {}, nil
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run(target, { mode = 'buffer' })
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  vim.ui.open = real_open
  if not ok then
    error(e, 0)
  end
  return notes, opened
end

-- B1 ---------------------------------------------------------------------------
suite.test_46_01_without_output = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, _, argv = run45(t, buf, 'html', { mode = 'buffer' }, false)
  reset_out()
  cleanup(buf, dir)

  t.ok(argv, 'pandoc must start in buffer mode')
  for _, a in ipairs(argv or {}) do
    t.ok(not a:find('^%-%-output'), 'in buffer mode there is no --output: ' .. vim.inspect(argv))
  end
end

-- B2, B4 -------------------------------------------------------------------------
suite.test_46_02_stdout_to_the_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', HTML_OUT)
  local name = out_name('html', buf)
  local out = out_buf('html', buf)
  local lines = out and vim.api.nvim_buf_get_lines(out, 0, -1, false)
  local modified = out and vim.bo[out].modified
  reset_out()
  cleanup(buf, dir)

  t.ok(out, 'expected the buffer ' .. name)
  t.eq(lines, HTML_LINES, 'the stdout lines, without the final empty one')
  t.eq(modified, false, 'the output buffer must not be left modified')
end

-- B3 ---------------------------------------------------------------------------
suite.test_46_03_options_and_filetype = function(t)
  reset_out()
  local got = {}
  for target, fixture in pairs({ html = 'stdout/html_basico.html', md = 'stdout/gfm_basico.md' }) do
    local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
    export46(t, buf, target, { FAKE_PANDOC_STDOUT = fixture })
    local out = out_buf(target, buf)
    if out then
      local bo = vim.bo[out]
      got[target] = { bo.buftype, bo.swapfile, bo.bufhidden, bo.filetype, bo.modifiable }
    end
    reset_out()
    cleanup(buf, dir)
  end

  t.eq(got, {
    html = { 'nofile', false, 'hide', 'html', true },
    md = { 'nofile', false, 'hide', 'markdown', true },
  })
end

-- B5 ---------------------------------------------------------------------------
suite.test_46_04_split_on_the_right_keeping_the_focus = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', HTML_OUT)
  local out = out_buf('html', buf)
  local wins = out and vim.fn.win_findbuf(out) or {}
  local layout = vim.fn.winlayout()
  local current = vim.api.nvim_get_current_buf()
  local right = layout[1] == 'row' and layout[2][2] and layout[2][2][2]
  reset_out()
  cleanup(buf, dir)

  t.eq(#wins, 1, 'the result must show in a window')
  t.eq(current, buf, 'the focus must stay on the document')
  t.eq(layout[1], 'row', 'split vertical: ' .. vim.inspect(layout))
  t.eq(right, wins[1], 'the result goes on the RIGHT')
end

-- B5, B6 -------------------------------------------------------------------------
suite.test_46_05_exporting_again_reuses = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', { FAKE_PANDOC_STDOUT = 'stdout/gfm_basico.md' }) -- old content
  local first = out_buf('html', buf)
  export46(t, buf, 'html', HTML_OUT)
  local second = out_buf('html', buf)
  local lines = second and vim.api.nvim_buf_get_lines(second, 0, -1, false)
  local wins = second and #vim.fn.win_findbuf(second) or 0
  local total = #vim.api.nvim_list_wins()
  reset_out()
  cleanup(buf, dir)

  t.ok(first and first == second, 'the same buffer must be reused')
  t.eq(lines, HTML_LINES, 'the content must be replaced, not appended')
  t.eq({ wins, total }, { 1, 2 }, 'a single window with the result, no extra splits')
end

-- B7 ---------------------------------------------------------------------------
suite.test_46_06_error_without_buffer = function(t)
  reset_out()
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', {
    FAKE_PANDOC_STDOUT = 'stdout/html_basico.html', -- even with stdout
    FAKE_PANDOC_CODE = '6',
    FAKE_PANDOC_STDERR = 'stderr/opcion_6.txt',
  })
  local out = out_buf('html', buf)
  local title = qf_title()
  reset_qf()
  reset_out()
  cleanup(buf, dir)

  t.eq(out, nil, 'with an error the output buffer must not be created')
  t.eq(title, 'pandoc: html', 'the quickfix works as in file mode')
end

suite.test_46_07_cancelled_without_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'buffer' })
    vim.wait(200) -- let the fake get to write stdout
    pd.cancel()
    t.ok(wait_free(buf), 'it was not cancelled')
  end)
  local out = out_buf('html', buf)
  reset_out()
  cleanup(buf, dir)

  t.eq(out, nil, 'cancelled: the output buffer must not be created')
end

-- B1 (argv rejects binaries) ---------------------------------------------------------
suite.test_46_08_binary_is_an_error = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes, argv = run45(t, buf, 'pdf', { mode = 'buffer' }, false)
  reset_out()
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.ERROR, 'binary'),
    'expected the argv ERROR: ' .. show(notes))
  t.eq(argv, nil, 'pandoc must not start')
end

-- B1 ---------------------------------------------------------------------------
suite.test_46_09_never_opens = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, opened = export46(t, buf, 'html', HTML_OUT, true)
  reset_out()
  cleanup(buf, dir)

  t.eq(opened, {}, 'in buffer mode there is no file to open')
end

-- End to end: menu → m b → buffer with the markdown ----------------------------
suite.test_46_10_menu_to_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_STDOUT = 'stdout/gfm_basico.md' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('m')
    feed('b')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local out = out_buf('md', buf)
  local lines = out and vim.api.nvim_buf_get_lines(out, 0, -1, false)
  reset_out()
  cleanup(buf, dir)

  t.eq(lines, { '# Hola', '', 'Párrafo con tilde.' })
end

-- 5.1 --------------------------------------------------------------------------

-- Argv the fake pandoc got (nil if it did not start), and deletes it for the
-- next export.
local function take_argv(dump)
  if vim.fn.filereadable(dump) == 0 then
    return nil
  end
  local argv = vim.fn.readfile(dump)
  vim.fn.delete(dump)
  return argv
end

-- Open menu (the first float) and its lines.
local function menu_lines()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
    end
  end
  return nil
end

-- S1 ---------------------------------------------------------------------------
suite.test_51_01_saves_what_started = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  run45(t, buf, 'html', { mode = 'file', toggles = { toc = true } }, false)
  local got = pd._last and vim.deepcopy(pd._last[buf])
  cleanup(buf, dir)

  t.ok(type(pd._last) == 'table', 'init.lua must expose M._last')
  t.eq(got, { target = 'html', mode = 'file', toggles = { toc = true } })
end

suite.test_51_02_does_not_save_what_does_not_start = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local got = {}
  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'raro' }) -- invalid mode
    got.raro = pd._last and pd._last[buf]
    pd.run('pdf', { mode = 'buffer' }) -- argv error (binary)
    got.binary = pd._last and pd._last[buf]
    pd.run('html', { mode = 'file' }) -- this one does
    pd.run('md', { mode = 'buffer' }) -- rejected: one is already running
    got.running = pd._last and vim.deepcopy(pd._last[buf])
  end)
  cleanup(buf, dir)

  t.eq(got, { running = { target = 'html', mode = 'file', toggles = {} } },
    'only the export that started must be saved')
end

suite.test_51_03_pandoc_not_found_does_not_save = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local got
  with_fake(t, {}, function()
    set_cfg('cmd', '/no/existe/pandoc') -- with_fake restores it
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    got = pd._last and pd._last[buf]
  end)
  cleanup(buf, dir)
  t.eq(got, nil)
end

-- S3 ---------------------------------------------------------------------------
suite.test_51_04_without_toggles_uses_the_saved_ones = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  run45(t, buf, 'html', { mode = 'file', toggles = { toc = true } }, false)
  local _, _, argv = run45(t, buf, 'html', nil, false)
  cleanup(buf, dir)

  t.ok(vim.tbl_contains(argv or {}, '--toc'),
    'run without toggles must use the saved ones: ' .. vim.inspect(argv))
end

-- S6 ---------------------------------------------------------------------------
suite.test_51_05_saves_a_copy = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local toggles = { toc = true }
  run45(t, buf, 'html', { mode = 'file', toggles = toggles }, false)
  toggles.toc = false
  toggles.citeproc = true
  local got = pd._last and vim.deepcopy(pd._last[buf].toggles)
  cleanup(buf, dir)

  t.eq(got, { toc = true })
end

-- S4 ---------------------------------------------------------------------------
suite.test_51_06_repeat_last_runs_the_same_again = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local first, second
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file', toggles = { toc = true } })
    t.ok(wait_free(buf), 'the first export did not finish')
    first = take_argv(dump)
    pd.repeat_last()
    t.ok(wait_free(buf), 'the repetition did not finish')
    second = take_argv(dump)
  end)
  cleanup(buf, dir)

  t.ok(first, 'the first export did not reach pandoc')
  t.eq(without_log(second), without_log(first), 'repeat_last must run the same command (except the log)')
end

suite.test_51_07_repeat_last_respects_the_mode = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, HTML_OUT, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'buffer' })
    t.ok(wait_free(buf), 'the first export did not finish')
    reset_out() -- delete the output buffer: the repetition must create it again
    vim.api.nvim_set_current_buf(buf)
    pd.repeat_last()
    t.ok(wait_free(buf), 'the repetition did not finish')
  end)
  local out = out_buf('html', buf)
  reset_out()
  cleanup(buf, dir)

  t.ok(out, 'repeating an export to buffer must fill the buffer again')
end

-- S5 ---------------------------------------------------------------------------
suite.test_51_08_repeat_with_nothing_saved = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local running
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function(notes)
    vim.api.nvim_set_current_buf(buf)
    pd.repeat_last()
    running = pd._running[buf]
    t.ok(find_note(notes, vim.log.levels.INFO, 'no previous export'),
      'expected an INFO: ' .. show(notes))
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.eq({ running, argv }, { nil, nil }, 'nothing must start')
end

-- S7 ---------------------------------------------------------------------------
suite.test_51_09_each_buffer_its_own = function(t)
  local a, _, dir_a = file_buffer('a.md', { '# A' }, 'markdown')
  local b, _, dir_b = file_buffer('b.md', { '# B' }, 'markdown')
  run45(t, a, 'html', { mode = 'file' }, false)
  local launched
  with_fake(t, {}, function(notes)
    vim.api.nvim_set_current_buf(b)
    pd.repeat_last()
    launched = pd._running[a] ~= nil or pd._running[b] ~= nil
    t.ok(find_note(notes, vim.log.levels.INFO, 'no previous export'),
      'nothing was exported in b: ' .. show(notes))
  end)
  cleanup(a, dir_a)
  cleanup(b, dir_b)

  t.eq(launched, false, 'repeating in b must not run what a ran')
end

-- S2 ---------------------------------------------------------------------------
suite.test_51_10_menu_opens_with_the_saved_ones = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  run45(t, buf, 'html', { mode = 'file', toggles = { toc = true } }, false)
  vim.api.nvim_set_current_buf(buf)
  pd.open()
  local lines = menu_lines()
  if lines then
    feed('q')
  end
  cleanup(buf, dir)

  t.eq(lines and lines[3], '   t  [x] Table of contents')
end

-- End to end: menu and then :PandocDispatch repeat / the menu's '.' ----------
suite.test_51_11_menu_then_repeat = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local by_cmd, by_dot
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('-')
    feed('t')
    feed('h')
    feed('f')
    t.ok(wait_free(buf), 'the export from the menu did not finish')
    take_argv(dump)

    pd.command({ 'repeat' })
    t.ok(wait_free(buf), 'repeat did not finish')
    by_cmd = take_argv(dump)

    pd.open()
    feed('.')
    t.ok(wait_free(buf), "the '.' did not finish")
    by_dot = take_argv(dump)
  end)
  cleanup(buf, dir)

  -- A list with names and not { repeat_cmd = by_cmd, … }: with nil values that
  -- table would be empty and the loop would check nothing.
  for _, case in ipairs({ { 'repeat', by_cmd }, { 'punto', by_dot } }) do
    local name, argv = case[1], case[2]
    t.ok(vim.tbl_contains(argv or {}, '--toc') and vim.tbl_contains(argv or {}, '--to=html'),
      name .. ': html with --toc should have been repeated: ' .. vim.inspect(argv))
  end
end

-- 5.2 --------------------------------------------------------------------------

-- K1 ---------------------------------------------------------------------------
suite.test_52_01_readers_from_vim_g = function(t)
  local buf, _, dir = file_buffer('notas.qmd', { '# Hola' }, 'quarto')
  local before = vim.g.pandoc_dispatch
  set_cfg('readers', { quarto = 'markdown' })
  local c = pd._command_for(buf, 'html')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.ok(c and vim.tbl_contains(c.cmd, '--from=markdown'),
    'a filetype added in vim.g must give --from: ' .. vim.inspect(c))
end

-- K2 (end to end: vim.g → menu → argv → pandoc) ---------------------------------
suite.test_52_02_new_target_from_the_menu = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local lines
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    set_cfg('targets', {
      epub = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub', binary = true, implicit_standalone = true },
    })
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    lines = menu_lines()
    feed('e')
    feed('f')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.ok(lines and vim.tbl_contains(lines, '   e  EPUB'), 'the menu must show the target: ' .. vim.inspect(lines))
  t.ok(vim.tbl_contains(argv or {}, '--to=epub3') and vim.tbl_contains(argv or {}, '--output=notas.epub'),
    'pandoc should have exported to epub3: ' .. vim.inspect(argv))
end

suite.test_52_03_changed_key = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    set_cfg('targets', { html = { key = 'w' } })
    set_cfg('toggles', { toc = { key = 'i' } })
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('-')
    feed('i')
    feed('w')
    feed('f')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.ok(vim.tbl_contains(argv or {}, '--to=html') and vim.tbl_contains(argv or {}, '--toc'),
    'with the changed keys it should have exported html with --toc: ' .. vim.inspect(argv))
end

suite.test_52_04_new_target_to_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function()
    set_cfg('targets', {
      web = { key = 'x', label = 'Web', writer = 'html5', ext = 'html', binary = false, implicit_standalone = false },
    })
    vim.api.nvim_set_current_buf(buf)
    pd.run('web', { mode = 'buffer' })
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local out = out_buf('web', buf)
  local ft = out and vim.bo[out].filetype
  reset_out()
  cleanup(buf, dir)

  t.eq(ft, 'html', 'the filetype comes from the ext of the configured target')
end

-- K3 ---------------------------------------------------------------------------
suite.test_52_05_invalid_configuration = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local got = {}
  with_fake(t, {}, function(notes)
    set_cfg('timeout', 'mucho')
    vim.api.nvim_set_current_buf(buf)

    pd.run('html')
    got.run = find_note(notes, vim.log.levels.ERROR, 'invalid configuration') ~= nil
    got.timeout = find_note(notes, vim.log.levels.ERROR, 'timeout') ~= nil
    got.running = pd._running[buf] ~= nil

    pd.open()
    got.menu = float_count()
    got.open = #notes >= 2 and notes[#notes].level == vim.log.levels.ERROR
    if got.menu > 0 then
      feed('q')
    end
  end)
  cleanup(buf, dir)

  t.eq(got, { run = true, timeout = true, running = false, menu = 0, open = true })
end

-- 6.1 --------------------------------------------------------------------------

local AVISOS_LOG = {
  FAKE_PANDOC_STDERR = 'stderr/html_avisos_0.txt',
  FAKE_PANDOC_LOG = 'log/html_avisos_0.json',
}

-- The --log= path pandoc got (nil if there was none).
local function log_arg(argv)
  for _, a in ipairs(argv or {}) do
    local path = a:match('^%-%-log=(.+)$')
    if path then
      return path
    end
  end
  return nil
end

-- G1 ---------------------------------------------------------------------------
suite.test_61_01_passes_a_new_log = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  local _, _, first = run45(t, buf, 'html', { mode = 'file' }, false)
  local _, _, second = run45(t, buf, 'html', { mode = 'file' }, false)
  cleanup(buf, dir)

  local a, b = log_arg(first), log_arg(second)
  t.ok(a and a:match('%.json$'), 'expected --log=<something>.json: ' .. vim.inspect(first))
  first = first or {}
  t.eq(first[#first - 2], '--log=' .. tostring(a), '--log goes right before --')
  t.ok(a ~= b, 'each export must use a new log')
end

-- G2, G3 -------------------------------------------------------------------------
suite.test_61_02_warning_with_line_in_the_quickfix = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  export5e(t, buf, AVISOS_LOG)
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  t.eq(#items, 2, vim.inspect(items))
  -- The log says source = 'doc.md', relative to the document folder.
  t.eq({ items[1].bufnr == buf, items[1].lnum, items[1].col, items[1].type },
    { true, 10, 1, 'W' }, 'the duplicate link warning points to doc.md:10:1')
  t.eq({ items[2].bufnr == buf, items[2].lnum }, { true, 0 },
    'the citation one, without position: to the document, as before')
end

suite.test_61_03_deletes_the_log = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, vim.tbl_extend('force', AVISOS_LOG, { FAKE_PANDOC_ARGV = dump }), function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local path = log_arg(take_argv(dump))
  reset_qf()
  cleanup(buf, dir)

  t.ok(path, 'there was no --log')
  t.eq(vim.uv.fs_stat(path or ''), nil, 'the temporary log must be deleted at the end: ' .. tostring(path))
end

suite.test_61_04_corrupt_log_does_not_break = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  local _, notes = export5e(t, buf, {
    FAKE_PANDOC_STDERR = 'stderr/html_avisos_0.txt',
    FAKE_PANDOC_LOG = 'stderr/opcion_6.txt', -- not JSON
  })
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  t.eq(find_note(notes, vim.log.levels.ERROR, ''), nil, 'an unreadable log is not an error: ' .. show(notes))
  t.eq({ #items, items[1] and items[1].lnum }, { 2, 0 }, 'the warnings come out, without position')
end

suite.test_61_05_yaml_error_points_to_the_line = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('yaml.md', { '---', 'title: [mal', '---' }, 'markdown')
  export5e(t, buf, { FAKE_PANDOC_CODE = '64', FAKE_PANDOC_STDERR = 'stderr/yaml_64.txt' })
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  t.eq({ items[1] and items[1].type, items[1] and items[1].bufnr == buf, items[1] and items[1].lnum, items[1] and items[1].col },
    { 'E', true, 1, 1 })
end

-- G3: source wins over the document (e.g. a warning in another input
-- file). Here the document is notas.md and the log says doc.md.
suite.test_61_06_source_other_than_the_document = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, AVISOS_LOG)
  local items = vim.fn.getqflist()
  local first = items[1] and vim.api.nvim_buf_get_name(items[1].bufnr) or ''
  local second = items[2] and items[2].bufnr
  reset_qf()
  cleanup(buf, dir)

  t.eq(vim.uv.fs_realpath(vim.fs.dirname(first)), vim.uv.fs_realpath(dir), 'in the document folder')
  t.eq(vim.fs.basename(first), 'doc.md', 'the warning with source goes to that file')
  t.eq(second, buf, 'the warning without source, to the document')
end

-- 6.2 --------------------------------------------------------------------------

-- X6 ---------------------------------------------------------------------------
suite.test_62_01_actions_without_file = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  local got = {}
  for _, it in ipairs(items) do
    got[#got + 1] = { it.type, it.bufnr == buf, it.bufnr == 0 }
  end
  t.eq(got, {
    { 'E', true, false },
    { 'I', false, true },
    { 'I', false, true },
    { '', false, true },
  })
end

-- End to end: menu → l f → .tex with --standalone -------------------------------
suite.test_62_02_menu_exports_to_latex = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('l')
    feed('f')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local argv = take_argv(dump)
  local exists = vim.uv.fs_stat(dir .. '/notas.latex.tex') ~= nil
  cleanup(buf, dir)

  for _, a in ipairs({ '--to=latex', '--standalone', '--output=notas.latex.tex' }) do
    t.ok(vim.tbl_contains(argv or {}, a), ('%s missing in %s'):format(a, vim.inspect(argv)))
  end
  t.ok(exists, 'the fake pandoc creates the output: the file must exist')
end

-- 7.1 --------------------------------------------------------------------------

-- Document + html target with defaults = 'informe'; yaml (optional) is
-- written as <dir>/informe.yaml. Returns buf, dir and the previous config.
local function doc71(yaml)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  if yaml then
    vim.fn.writefile(vim.split(yaml, '\n'), dir .. '/informe.yaml')
  end
  local before = vim.g.pandoc_dispatch
  set_cfg('targets', { html = { defaults = 'informe' } })
  return buf, dir, before
end

-- Temporary XDG_DATA_HOME with <xdg>/pandoc/defaults/informe.yaml.
local function with_xdg(yaml, body)
  local xdg = vim.fn.tempname()
  vim.fn.mkdir(xdg .. '/pandoc/defaults', 'p')
  vim.fn.writefile(vim.split(yaml, '\n'), xdg .. '/pandoc/defaults/informe.yaml')
  local saved = vim.env.XDG_DATA_HOME
  vim.env.XDG_DATA_HOME = xdg
  local ok, e = pcall(body)
  vim.env.XDG_DATA_HOME = saved
  vim.fn.delete(xdg, 'rf')
  if not ok then
    error(e, 0)
  end
end

-- F1 ---------------------------------------------------------------------------
suite.test_71_01_profile_in_the_document_folder = function(t)
  local buf, dir, before = doc71('citeproc: true\nbibliography: refs.bib')
  local req, err = pd._request_for(buf, 'html', { toggles = { citeproc = true } })
  local plain = pd._request_for(buf, 'pdf')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(err, nil)
  t.eq(req and req.provides, { citeproc = true })
  t.eq(plain and plain.provides, {}, 'pdf has no defaults')
end

suite.test_71_02_profile_in_the_data_directory = function(t)
  local buf, dir, before = doc71(nil)
  local req
  with_xdg('filters:\n  - citeproc', function()
    req = pd._request_for(buf, 'html')
  end)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(req and req.provides, { citeproc = true })
end

suite.test_71_03_the_document_folder_wins = function(t)
  local buf, dir, before = doc71('toc: true')
  local req
  with_xdg('citeproc: true', function()
    req = pd._request_for(buf, 'html')
  end)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(req and req.provides, {}, 'the folder profile has no citeproc')
end

-- F2 ---------------------------------------------------------------------------
suite.test_71_04_missing_profile_is_not_an_error = function(t)
  local buf, dir, before = doc71(nil)
  local req, err
  with_xdg('toc: true', function() -- the data one has the same name, but has no citeproc
    vim.fn.delete(vim.env.XDG_DATA_HOME .. '/pandoc/defaults/informe.yaml')
    req, err = pd._request_for(buf, 'html', { toggles = { citeproc = true } })
  end)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(err, nil)
  t.eq(req and req.provides, {})
end

-- F1 + R14 + R15, end to end with the fake pandoc ---------------------------------
suite.test_71_05_argv_with_profile = function(t)
  local buf, dir, before = doc71('citeproc: true')
  local _, _, argv = run45(t, buf, 'html', { mode = 'file', toggles = { citeproc = true, toc = true } }, false)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  -- The first line of the dump is the folder where the fake ran.
  t.eq(vim.list_slice(without_log(argv) or {}, 2), {
    '--defaults=informe', '--from=markdown', '--to=html', '--standalone', '--toc',
    '--output=notas.html', '--', 'notas.md',
  })
end

-- F3 ---------------------------------------------------------------------------
suite.test_71_06_menu_greys_out_what_the_profile_enables = function(t)
  local buf, dir, before = doc71('citeproc: true')
  vim.api.nvim_set_current_buf(buf)
  pd.open()
  feed('h')
  local lines, inapt = menu_lines() or {}, {}
  local ns = vim.api.nvim_get_namespaces()['pandoc_dispatch']
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      local mbuf = vim.api.nvim_win_get_buf(win)
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(mbuf, ns or -1, 0, -1, { details = true })) do
        if m[4].hl_group == 'PandocDispatchInapt' then
          inapt[#inapt + 1] = lines[m[2] + 1]
        end
      end
    end
  end
  feed('q')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(inapt, { '   c  [ ] Citations (citeproc)' })
end

-- 7.2 ------------------------------------------------------------------------------

local function clear_formats()
  for k in pairs(pd._formats or {}) do
    pd._formats[k] = nil
  end
end

-- Calls output_formats(cmd) n times with the fake's env; returns the
-- results of the last one and how many times the fake was started.
local function formats_calls(t, cmd, n, env)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local count = dir .. '/n.txt'
  local set, err
  with_fake(t, vim.tbl_extend('force', { FAKE_PANDOC_COUNT = count }, env or {}), function()
    for _ = 1, n do
      set, err = pd.output_formats(cmd)
    end
  end)
  local launched = vim.fn.filereadable(count) == 1 and #vim.fn.readfile(count) or 0
  vim.fn.delete(dir, 'rf')
  return set, err, launched
end

-- W3 ---------------------------------------------------------------------------
suite.test_72_01_list_and_cache = function(t)
  clear_formats()
  local fake = t.root .. '/tests/bin/pandoc'
  local set, err, launched = formats_calls(t, fake, 3)
  t.eq(err, nil)
  t.eq({ set and set.html, set and set.latex, set and set.noexiste }, { true, true, nil })
  t.eq(launched, 1, 'three calls, a single pandoc')
  t.ok(type(pd._formats) == 'table' and pd._formats[fake] ~= nil, 'guardado en M._formats[cmd]')
  clear_formats()
end

suite.test_72_02_cache_per_cmd = function(t)
  clear_formats()
  local fake = t.root .. '/tests/bin/pandoc'
  -- The same script with another path: for the cache it is another cmd.
  local other = t.root .. '/tests/bin/../bin/pandoc'
  formats_calls(t, fake, 1)
  local _, _, launched = formats_calls(t, other, 2)
  t.eq(launched, 1, 'another cmd starts its own pandoc, once')
  clear_formats()
end

suite.test_72_03_failure_is_not_stored = function(t)
  clear_formats()
  local fake = t.root .. '/tests/bin/pandoc'
  local set, err, launched = formats_calls(t, fake, 2, { FAKE_PANDOC_CODE = '3' })
  t.eq(set, nil)
  -- Without the cmd path: it could contain a 3 and the test would pass by chance.
  local msg = type(err) == 'string' and err:gsub(vim.pesc(fake), '') or ''
  t.ok(msg:find('3', 1, true), 'the error says the code: ' .. tostring(err))
  t.eq(launched, 2, 'a failure is not stored: it is retried')
  local ok_set = formats_calls(t, fake, 1)
  t.ok(ok_set and ok_set.html, 'cuando pandoc vuelve a funcionar, hay lista')
  clear_formats()
end

suite.test_72_04_not_executable = function(t)
  clear_formats()
  local set, err = pd.output_formats('/no/existe/pandoc')
  t.eq(set, nil)
  t.ok(type(err) == 'string' and err:find('/no/existe/pandoc', 1, true), tostring(err))
  clear_formats()
end

-- 7.3 ---------------------------------------------------------------------------

-- Replaces vim.ui.select: records what it gets and answers choice.
local function with_select(choice, body)
  local real = vim.ui.select
  local calls = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, opts, on_choice)
    calls[#calls + 1] = { items = items, prompt = opts and opts.prompt }
    on_choice(choice, choice and vim.fn.index(items, choice) + 1 or nil)
  end
  local ok, e = pcall(body, calls)
  vim.ui.select = real
  if not ok then
    error(e, 0)
  end
  return calls
end

-- Opens the menu in buf and presses keys (with the fake pandoc already set).
local function menu_keys(buf, keys)
  vim.api.nvim_set_current_buf(buf)
  pd.open()
  for _, k in ipairs(keys) do
    feed(k)
  end
end

-- O6 ---------------------------------------------------------------------------
suite.test_73_01_select_gets_the_sorted_formats = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local calls
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    calls = with_select(nil, function()
      menu_keys(buf, { 'x' })
    end)
  end)
  -- last is set on start, synchronously; the fake's dump might not get
  -- written if with_fake kills it first.
  local launched = vim.fn.filereadable(dump) == 1 or (pd._last[buf] ~= nil)
  cleanup(buf, dir)
  clear_formats()

  local expected = vim.split(vim.trim(t.fixture('stdout/list_output_formats.txt')), '\n')
  table.sort(expected)
  t.eq(#calls, 1, 'one call to vim.ui.select')
  t.eq(calls[1] and calls[1].items, expected)
  t.eq(calls[1] and calls[1].prompt, 'Output format')
  t.eq(float_count(), 0, 'the menu closed')
  t.ok(not launched, 'cancelling does not start pandoc')
end

suite.test_73_02_choosing_exports_with_the_toggles = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    with_select('revealjs', function()
      menu_keys(buf, { '-', 't', 'x' })
    end)
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local argv = take_argv(dump)
  local exists = vim.uv.fs_stat(dir .. '/notas.revealjs.html') ~= nil
  cleanup(buf, dir)
  clear_formats()

  t.eq(vim.list_slice(without_log(argv) or {}, 2), {
    -- revealjs is a slide format: --standalone always (and only once with toc).
    '--from=markdown', '--to=revealjs', '--standalone', '--toc', '--output=notas.revealjs.html', '--', 'notas.md',
  })
  t.ok(exists, 'the output file exists')
end

suite.test_73_03_list_that_fails = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local notes, calls
  with_fake(t, { FAKE_PANDOC_CODE = '3' }, function(n)
    notes = n
    calls = with_select('html', function()
      menu_keys(buf, { 'x' })
    end)
  end)
  cleanup(buf, dir)
  clear_formats()

  t.eq(#calls, 0, 'without a list there is no select')
  t.ok(find_note(notes, vim.log.levels.ERROR, 'list-output-formats'), show(notes))
end

-- O5 ---------------------------------------------------------------------------
suite.test_73_04_repeat_repeats_the_format = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local target = require('pandoc_dispatch.formats').target_for('org')
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('x:org', { target = target, toggles = {} })
    t.ok(wait_free(buf), 'the first one did not finish')
    take_argv(dump)
    pd.repeat_last()
    t.ok(wait_free(buf), 'the repeated one did not finish')
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.eq(vim.list_slice(without_log(argv) or {}, 2), {
    '--from=markdown', '--to=org', '--output=notas.org.org', '--', 'notas.md',
  })
end

suite.test_73_05_does_not_change_the_configuration = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local ids_before, ids_after
  local function ids()
    return vim.tbl_map(function(tg) return tg.id end, assert(require('pandoc_dispatch.config').get()).targets)
  end
  with_fake(t, {}, function()
    ids_before = ids()
    vim.api.nvim_set_current_buf(buf)
    pd.run('x:rst', { target = require('pandoc_dispatch.formats').target_for('rst') })
    t.ok(wait_free(buf), 'the export did not finish')
    ids_after = ids()
  end)
  cleanup(buf, dir)

  t.eq(ids_after, ids_before)
end

suite.test_73_06_without_target_an_x_id_is_unknown = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local notes
  with_fake(t, {}, function(n)
    notes = n
    vim.api.nvim_set_current_buf(buf)
    pd.run('x:rst')
  end)
  cleanup(buf, dir)
  t.ok(find_note(notes, vim.log.levels.ERROR, 'x:rst'), show(notes))
end


-- v0.2: the end event --------------------------------------------------------------

-- Runs body() with a recorder of PandocDispatchDone; returns the events'
-- data (copies). The autocommand is always deleted.
local function done_events(body)
  local events = {}
  local id = vim.api.nvim_create_autocmd('User', {
    pattern = 'PandocDispatchDone',
    callback = function(ev) events[#events + 1] = vim.deepcopy(ev.data) end,
  })
  local ok, e = pcall(body)
  vim.api.nvim_del_autocmd(id)
  if not ok then
    error(e, 0)
  end
  return events
end

-- N1, N4 -----------------------------------------------------------------------------
suite.test_n_01_success_to_file = function(t)
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_fake(t, {}, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
  end)
  cleanup(buf, dir)

  t.eq(events, { {
    buf = buf, input = path, target = 'html', mode = 'file', output = dir .. '/notas.html',
    ok = true, cancelled = false, summary = 'ok',
  } })
end

suite.test_n_02_success_to_buffer = function(t)
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events, out
  with_fake(t, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { mode = 'buffer' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
    out = vim.fn.bufnr('pandoc://html/' .. path)
  end)
  if out ~= -1 then
    vim.cmd('only')
    vim.api.nvim_buf_delete(out, { force = true })
  end
  cleanup(buf, dir)

  t.ok(out ~= -1, 'precondition: the output buffer exists')
  t.eq(events, { {
    buf = buf, input = path, target = 'html', mode = 'buffer', output_buf = out,
    ok = true, cancelled = false, summary = 'ok',
  } })
end

suite.test_n_03_error = function(t)
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_fake(t, { FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt', FAKE_PANDOC_CODE = '43' }, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
  end)
  reset_qf()
  cleanup(buf, dir)

  t.eq(events, { {
    buf = buf, input = path, target = 'html', mode = 'file',
    ok = false, cancelled = false, summary = 'missing footnote.sty',
  } }, 'no output on error: the file may be old or missing')
end

suite.test_n_04_cancelled = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { mode = 'file' })
      pd.cancel()
      t.ok(wait_free(buf), 'it did not finish on cancel')
    end)
  end)
  cleanup(buf, dir)

  t.eq(#events, 1, 'one event: ' .. vim.inspect(events))
  t.eq({ events[1].ok, events[1].cancelled, events[1].summary }, { false, true, 'cancelled' })
end

-- N3 ---------------------------------------------------------------------------------
suite.test_n_05_no_event_if_it_does_not_start = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_fake(t, {}, function()
    set_cfg('cmd', '/no/existe/pandoc') -- with_fake restores it
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html')
      vim.wait(200)
    end)
  end)
  cleanup(buf, dir)

  t.eq(events, {}, 'pandoc not found: no event')
end

suite.test_n_06_a_rejected_export_fires_nothing = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html')
      pd.run('html') -- rejected: already running
      pd.cancel()
      t.ok(wait_free(buf), 'it did not finish on cancel')
      vim.wait(200)
    end)
  end)
  cleanup(buf, dir)

  t.eq(#events, 1, 'only the export that started: ' .. vim.inspect(events))
end

-- N2, N5 -----------------------------------------------------------------------------
suite.test_n_07_the_handler_sees_the_final_state = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local seen, opened = nil, {}
  local saved_open = vim.ui.open
  ---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
  vim.ui.open = function(p) opened[#opened + 1] = p; return nil, nil end
  local id = vim.api.nvim_create_autocmd('User', {
    pattern = 'PandocDispatchDone',
    callback = function()
      seen = {
        qf_title = vim.fn.getqflist({ title = 0 }).title,
        running = pd._running[buf],
        opened = #opened,
      }
    end,
  })
  local ok, e = pcall(with_fake, t, { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'open' })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.wait(100)
  end)
  vim.api.nvim_del_autocmd(id)
  vim.ui.open = saved_open
  reset_qf()
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.eq(seen, { qf_title = 'pandoc: html', running = nil, opened = 1 },
    'the quickfix list and vim.ui.open are done, and running is free')
end

-- N6 ---------------------------------------------------------------------------------
suite.test_n_08_a_failing_handler_does_not_break_the_export = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local notes, fired = nil, 0
  local id = vim.api.nvim_create_autocmd('User', {
    pattern = 'PandocDispatchDone',
    callback = function()
      fired = fired + 1
      error('boom')
    end,
  })
  local ok, e = pcall(with_fake, t, {}, function(n)
    notes = n
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.wait(100)
  end)
  vim.api.nvim_del_autocmd(id)
  local exists = vim.uv.fs_stat(dir .. '/notas.html') ~= nil
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.eq(fired, 1, 'the handler ran once')
  t.ok(exists, 'the export finished: the output is there')
  t.eq(pd._running[buf], nil, 'and running is free')
  t.eq(find_note(notes, vim.log.levels.ERROR, 'PandocDispatchDone'), nil,
    'Neovim reports the error; the plugin adds nothing: ' .. show(notes))
end

-- N4 (the 'x' key) -------------------------------------------------------------------
suite.test_n_09_synthesised_target = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local target = require('pandoc_dispatch.formats').target_for('rst')
  local events
  with_fake(t, {}, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('x:rst', { target = target, mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
  end)
  cleanup(buf, dir)

  t.eq(#events, 1)
  t.eq({ events[1].target, events[1].output }, { 'x:rst', dir .. '/notas.' .. target.ext })
end


-- v0.2: a viewer per target ---------------------------------------------------------

-- Runs body(ctx) with the fake pandoc, open = true, the html target with
-- viewer (nil = the fake viewer with '{output}') and vim.ui.open recorded.
-- ctx = { notes, opened (vim.ui.open calls), log (path of the viewer log) }.
-- Every viewer still alive is killed at the end.
local function with_viewer(t, viewer, env, body)
  local ctx = { opened = {} }
  ctx.log = vim.fn.tempname()
  local real_open = vim.ui.open
  local full_env = vim.tbl_extend('force', { FAKE_VIEWER_LOG = ctx.log }, env or {})
  local ok, e = pcall(with_fake, t, full_env, function(n)
    ctx.notes = n
    set_cfg('open', true)
    set_cfg('targets', { html = { viewer = viewer or { t.root .. '/tests/bin/viewer', '{output}' } } })
    ---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
    vim.ui.open = function(p) ctx.opened[#ctx.opened + 1] = p; return nil, nil end
    body(ctx)
  end)
  vim.ui.open = real_open
  for _, pid in pairs(pd._viewers or {}) do
    vim.uv.kill(pid, 9)
  end
  if pd._viewers then
    for k in pairs(pd._viewers) do
      pd._viewers[k] = nil
    end
  end
  vim.fn.delete(ctx.log)
  if not ok then
    error(e, 0)
  end
end

-- Lines of the viewer log, once there are at least n (it starts async).
local function viewer_calls(log, n)
  local function read()
    return vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or {}
  end
  vim.wait(WAIT_MS, function() return #read() >= (n or 0) end, 10)
  return read()
end

local function export_html(t, buf, mode)
  vim.api.nvim_set_current_buf(buf)
  pd.run('html', { mode = mode })
  t.ok(wait_free(buf), 'the export did not finish')
end

local function alive(pid)
  return pid ~= nil and vim.uv.kill(pid, 0) == 0
end

-- P1 ----------------------------------------------------------------------------------
suite.test_p_01_without_viewer_vim_ui_open = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened
  with_viewer(t, nil, {}, function(ctx)
    set_cfg('targets', nil) -- the default html target: no viewer
    export_html(t, buf)
    opened = ctx.opened
  end)
  cleanup(buf, dir)

  t.eq(opened, { dir .. '/notas.html' })
  t.eq(next(pd._viewers or {}), nil, 'no viewer recorded')
end

-- P2 ----------------------------------------------------------------------------------
suite.test_p_02_starts_the_viewer_instead = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened, calls, pid
  with_viewer(t, nil, {}, function(ctx)
    export_html(t, buf)
    calls = viewer_calls(ctx.log, 1)
    opened = ctx.opened
    pid = pd._viewers[dir .. '/notas.html']
    t.ok(alive(pid), 'the viewer is alive and recorded: ' .. vim.inspect(pd._viewers))
  end)
  cleanup(buf, dir)

  t.eq(calls, { dir .. '/notas.html' })
  t.eq(opened, {}, 'vim.ui.open is not called')
end

suite.test_p_03_detached_and_without_shell = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local seen
  local real_system = vim.system
  local viewer = t.root .. '/tests/bin/viewer'
  ---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
  vim.system = function(cmd, opts, on_exit)
    if cmd[1] == viewer then
      seen = { cmd = vim.deepcopy(cmd), detach = opts and opts.detach }
    end
    return real_system(cmd, opts, on_exit)
  end
  local ok, e = pcall(with_viewer, t, { viewer, '--file={output}', 'x y' }, {}, function()
    export_html(t, buf)
  end)
  vim.system = real_system
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.eq(seen, { cmd = { viewer, '--file=' .. dir .. '/notas.html', 'x y' }, detach = true },
    '{output} replaced inside elements, arguments untouched, detached')
end

-- P3 ----------------------------------------------------------------------------------
suite.test_p_04_alive_viewer_is_not_started_again = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local calls, pid1, pid2
  with_viewer(t, nil, {}, function(ctx)
    export_html(t, buf)
    viewer_calls(ctx.log, 1)
    pid1 = pd._viewers[dir .. '/notas.html']
    export_html(t, buf)
    vim.wait(300)
    calls = viewer_calls(ctx.log)
    pid2 = pd._viewers[dir .. '/notas.html']
  end)
  cleanup(buf, dir)

  t.eq(#calls, 1, 'one viewer for two exports: ' .. vim.inspect(calls))
  t.eq(pid2, pid1)
end

suite.test_p_05_dead_viewer_is_started_again = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local calls, pid1, pid2
  with_viewer(t, nil, {}, function(ctx)
    export_html(t, buf)
    viewer_calls(ctx.log, 1)
    pid1 = pd._viewers[dir .. '/notas.html']
    vim.uv.kill(pid1, 15) -- the user closes the viewer
    t.ok(vim.wait(WAIT_MS, function() return not alive(pid1) end, 10), 'the viewer did not die')
    export_html(t, buf)
    calls = viewer_calls(ctx.log, 2)
    pid2 = pd._viewers[dir .. '/notas.html']
  end)
  cleanup(buf, dir)

  t.eq(#calls, 2, 'started again: ' .. vim.inspect(calls))
  t.ok(pid2 ~= pid1, 'a new pid')
end

suite.test_p_06_one_viewer_per_output = function(t)
  local buf1, _, dir1 = file_buffer('uno.md', { '# Uno' }, 'markdown')
  local buf2, _, dir2 = file_buffer('dos.md', { '# Dos' }, 'markdown')
  local calls
  with_viewer(t, nil, {}, function(ctx)
    export_html(t, buf1)
    viewer_calls(ctx.log, 1)
    export_html(t, buf2)
    calls = viewer_calls(ctx.log, 2)
  end)
  cleanup(buf1, dir1)
  cleanup(buf2, dir2)

  t.eq(calls, { dir1 .. '/uno.html', dir2 .. '/dos.html' })
end

-- P4 ----------------------------------------------------------------------------------
suite.test_p_07_viewer_that_does_not_start = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local notes, events
  with_viewer(t, { '/no/existe/visor', '{output}' }, {}, function(ctx)
    notes = ctx.notes
    events = done_events(function() export_html(t, buf) end)
  end)
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.WARN, 'could not start the viewer /no/existe/visor'), show(notes))
  t.eq(#events, 1)
  t.eq(events[1].ok, true, 'the export itself is a success')
end

-- P5 ----------------------------------------------------------------------------------
suite.test_p_08_not_on_error = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local calls
  with_viewer(t, nil, { FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt', FAKE_PANDOC_CODE = '43' }, function(ctx)
    export_html(t, buf)
    vim.wait(300)
    calls = viewer_calls(ctx.log)
  end)
  reset_qf()
  cleanup(buf, dir)

  t.eq(calls, {})
end

suite.test_p_09_not_with_open_false_or_to_buffer = function(t)
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local calls
  with_viewer(t, nil, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function(ctx)
    export_html(t, buf, 'file')
    export_html(t, buf, 'buffer')
    set_cfg('open', false)
    export_html(t, buf)
    vim.wait(300)
    calls = viewer_calls(ctx.log)
  end)
  local out = vim.fn.bufnr('pandoc://html/' .. path)
  if out ~= -1 then
    vim.cmd('only')
    vim.api.nvim_buf_delete(out, { force = true })
  end
  cleanup(buf, dir)

  t.eq(calls, {})
end

-- P6 ----------------------------------------------------------------------------------
suite.test_p_10_viewer_before_the_event = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local seen
  local id = vim.api.nvim_create_autocmd('User', {
    pattern = 'PandocDispatchDone',
    callback = function(ev) seen = pd._viewers and pd._viewers[ev.data.output] end,
  })
  local ok, e = pcall(with_viewer, t, nil, {}, function() export_html(t, buf) end)
  vim.api.nvim_del_autocmd(id)
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.ok(type(seen) == 'number', 'the handler sees the viewer pid: ' .. vim.inspect(seen))
end


-- v0.2: diagnostics in the buffer ---------------------------------------------------

local function ns()
  return vim.api.nvim_create_namespace('pandoc_dispatch') -- the same id every time
end

-- The buffer's diagnostics in our namespace, only the fields of Q1.
local function diags(buf)
  return vim.tbl_map(function(d)
    return { lnum = d.lnum, col = d.col, severity = d.severity, message = d.message, source = d.source }
  end, vim.diagnostic.get(buf, { namespace = ns() }))
end

-- Twelve lines: the warning of the log fixture is at line 10.
local function doc_lines()
  local lines = {}
  for i = 1, 12 do
    lines[i] = 'línea ' .. i
  end
  return lines
end

-- Exports buf to html in file mode with env; returns the notes.
local function export_q(t, buf, env, cfg)
  local notes
  with_fake(t, env, function(n)
    notes = n
    for k, v in pairs(cfg or {}) do
      set_cfg(k, v)
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  reset_qf()
  return notes
end

local WARN, ERROR = vim.diagnostic.severity.WARN, vim.diagnostic.severity.ERROR

-- Q1 ----------------------------------------------------------------------------------
suite.test_q_01_warning_with_position = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  export_q(t, buf, AVISOS_LOG)
  local got = diags(buf)
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)

  t.eq(got, { {
    lnum = 9, col = 0, severity = WARN, source = 'pandoc',
    message = "Duplicate link reference '[dup]' at doc.md line 10 column 1",
  } }, 'only the positioned one; the citation warning has no line (Q2)')
end

suite.test_q_02_yaml_error = function(t)
  local buf, _, dir = file_buffer('yaml.md', { '---', 'title: [a', '---' }, 'markdown')
  export_q(t, buf, { FAKE_PANDOC_STDERR = 'stderr/yaml_64.txt', FAKE_PANDOC_CODE = '64' })
  local got = diags(buf)
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)

  t.eq(#got, 1, vim.inspect(got))
  t.eq({ got[1].lnum, got[1].col, got[1].severity, got[1].source }, { 0, 0, ERROR, 'pandoc' })
  t.ok(got[1].message:find('Error parsing YAML metadata', 1, true), got[1].message)
end

-- Q2 ----------------------------------------------------------------------------------
suite.test_q_03_latex_error_only_in_the_quickfix = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  local qf
  with_fake(t, LATEX_43, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    qf = #vim.fn.getqflist()
  end)
  reset_qf()
  local got = diags(buf)
  cleanup(buf, dir)

  t.ok(qf > 0, 'precondition: the quickfix list has the error')
  t.eq(got, {}, 'l.NN is a line of the .tex, not of the document')
end

suite.test_q_04_another_file_is_not_the_buffer = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  export_q(t, buf, { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt', FAKE_PANDOC_LOG = 'log/html_aviso_otro_0.json' })
  local got = diags(buf)
  cleanup(buf, dir)

  t.eq(got, {}, 'the warning is in capitulos/incluido.md')
end

-- Q3 ----------------------------------------------------------------------------------
suite.test_q_05_a_clean_export_clears_them = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  export_q(t, buf, AVISOS_LOG)
  local before = #diags(buf)
  export_q(t, buf, {})
  local after = diags(buf)
  cleanup(buf, dir)

  t.eq(before, 1, 'precondition')
  t.eq(after, {})
end

suite.test_q_06_cancelling_does_not_touch_them = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  export_q(t, buf, AVISOS_LOG)
  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    pd.cancel()
    t.ok(wait_free(buf), 'it did not finish on cancel')
  end)
  local got = diags(buf)
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)

  t.eq(#got, 1, 'the earlier diagnostic stays: ' .. vim.inspect(got))
end

-- Q4 ----------------------------------------------------------------------------------
suite.test_q_07_diagnostics_false = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  export_q(t, buf, AVISOS_LOG)
  local before = #diags(buf)
  export_q(t, buf, AVISOS_LOG, { diagnostics = false })
  local after = diags(buf)
  local qf_note = vim.diagnostic.get(buf) -- nothing in any namespace of ours
  cleanup(buf, dir)

  t.eq(before, 1, 'precondition')
  t.eq(after, {}, 'none published, and the earlier one cleared')
  t.eq(#qf_note, 0)
end

-- Q5 ----------------------------------------------------------------------------------
suite.test_q_08_buffer_deleted_during_the_export = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  vim.v.errmsg = ''
  with_fake(t, vim.tbl_extend('force', AVISOS_LOG, { FAKE_PANDOC_SLEEP = '1' }), function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    vim.api.nvim_buf_delete(buf, { force = true })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.wait(100)
  end)
  reset_qf()
  local errmsg = vim.v.errmsg
  cleanup(buf, dir)

  t.eq(errmsg, '', 'no error when the export ends')
end

-- Q6 ----------------------------------------------------------------------------------
suite.test_q_09_published_before_the_event = function(t)
  local buf, _, dir = file_buffer('doc.md', doc_lines(), 'markdown')
  local seen
  local id = vim.api.nvim_create_autocmd('User', {
    pattern = 'PandocDispatchDone',
    callback = function(ev) seen = #vim.diagnostic.get(ev.data.buf, { namespace = ns() }) end,
  })
  local ok, e = pcall(export_q, t, buf, AVISOS_LOG)
  vim.api.nvim_del_autocmd(id)
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.eq(seen, 1)
end


-- v0.2: exporting a range of lines --------------------------------------------------

local SEL_DOC = {
  '---',            -- 1
  'title: Informe', -- 2
  '---',            -- 3
  '',               -- 4
  '# Uno',          -- 5
  'texto uno',      -- 6
  'más texto',      -- 7
  '# Dos',          -- 8
  'texto dos',      -- 9
}

-- Exports buf to target with opts; returns what pandoc read, its argv and
-- the notes. env is added to FAKE_PANDOC_STDIN / FAKE_PANDOC_ARGV.
local function run_range(t, buf, target, opts, env)
  local dir = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ':h')
  local stdin, dump = dir .. '/stdin.txt', dir .. '/argv.txt'
  local notes
  with_fake(t, vim.tbl_extend('force', { FAKE_PANDOC_STDIN = stdin, FAKE_PANDOC_ARGV = dump }, env or {}),
    function(n)
      notes = n
      vim.api.nvim_set_current_buf(buf)
      pd.run(target, opts)
      wait_free(buf)
    end)
  local read = vim.fn.filereadable(stdin) == 1 and vim.fn.readfile(stdin, 'b') or nil
  vim.fn.delete(stdin)
  return read, take_argv(dump), notes
end

-- Z2 ---------------------------------------------------------------------------------
suite.test_z_01_the_selection_goes_through_stdin = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local read, argv = run_range(t, buf, 'html', { range = { 8, 9 }, mode = 'file' })
  -- Real paths, before cleanup deletes dir: the temporary directory may be
  -- a symbolic link (macOS), and the shell reports the physical path.
  local cwd = argv and vim.uv.fs_realpath(argv[1])
  local real_dir = vim.uv.fs_realpath(dir)
  cleanup(buf, dir)

  t.eq(read, { '---', 'title: Informe', '---', '# Dos', 'texto dos', '' },
    'the YAML block, the lines and a final newline')
  t.eq(cwd, real_dir, 'cwd is the document folder')
  t.ok(argv and not vim.tbl_contains(argv, '--'), 'no -- input: ' .. vim.inspect(argv))
  t.ok(argv and vim.tbl_contains(argv, '--output=doc.L8-9.html'), vim.inspect(argv))
end

suite.test_z_02_unsaved_changes_are_saved_first = function(t)
  local buf, path, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  vim.api.nvim_buf_set_lines(buf, 8, 9, false, { 'texto dos, cambiado' })
  local read = run_range(t, buf, 'html', { range = { 9, 9 }, mode = 'file' })
  local on_disk = vim.fn.readfile(path)[9]
  cleanup(buf, dir)

  t.eq(read and read[4], 'texto dos, cambiado')
  t.eq(on_disk, 'texto dos, cambiado', 'saved as in I5')
end

suite.test_z_03_invalid_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local read, argv, notes = run_range(t, buf, 'html', { range = { 5, 20 } })
  cleanup(buf, dir)

  t.eq({ read, argv }, { nil, nil }, 'pandoc was not started')
  t.ok(find_note(notes, vim.log.levels.ERROR, '5-20'), show(notes))
end

-- Z3 ---------------------------------------------------------------------------------
suite.test_z_04_positions_point_to_the_document = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local qf, dg
  with_fake(t, { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt', FAKE_PANDOC_LOG = 'log/stdin_aviso_0.json' },
    function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { range = { 6, 9 }, mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
      qf = vim.fn.getqflist()
    end)
  reset_qf()
  dg = diags(buf)
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)

  -- stdin: 3 lines of YAML + lines 6–9; pandoc's line 5 is line 7.
  t.eq(#qf, 1, vim.inspect(qf))
  t.eq({ qf[1].bufnr == buf, qf[1].lnum, qf[1].col }, { true, 7, 3 })
  t.eq({ #dg, dg[1] and dg[1].lnum }, { 1, 6 })
end

suite.test_z_05_yaml_error_inside_the_prepended_block = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local qf
  with_fake(t, { FAKE_PANDOC_STDERR = 'stderr/yaml_stdin_64.txt', FAKE_PANDOC_CODE = '64' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { range = { 8, 9 }, mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    qf = vim.fn.getqflist()
  end)
  reset_qf()
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)

  t.eq({ qf[1] and qf[1].bufnr == buf, qf[1] and qf[1].lnum }, { true, 1 }, 'line 1 of the document: the YAML')
end

-- Z4 ---------------------------------------------------------------------------------
suite.test_z_06_progress_and_event = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local texts, events
  with_progress(t, {}, function(ev)
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { range = { 5, 7 }, mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
    texts = vim.tbl_map(function(e) return e.text end, ev)
  end)
  cleanup(buf, dir)

  t.eq(texts, { 'html (lines 5–7): exporting…', 'html (lines 5–7): ok' })
  t.eq({ events[1] and events[1].range, events[1] and events[1].output }, { { 5, 7 }, dir .. '/doc.L5-7.html' })
end

suite.test_z_07_no_range_in_the_event_without_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local events
  with_fake(t, {}, function()
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
  end)
  cleanup(buf, dir)

  t.eq(events[1] and events[1].range, nil)
end

-- Z5 ---------------------------------------------------------------------------------
suite.test_z_08_output_buffer_name = function(t)
  local buf, path, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local out
  with_fake(t, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { range = { 5, 7 }, mode = 'buffer' })
    t.ok(wait_free(buf), 'the export did not finish')
    out = vim.fn.bufnr('pandoc://html/' .. path .. ':5-7')
  end)
  if out ~= -1 then
    vim.cmd('only')
    vim.api.nvim_buf_delete(out, { force = true })
  end
  cleanup(buf, dir)

  t.ok(out ~= -1, 'expected the buffer pandoc://html/<path>:5-7')
end

-- Z6 ---------------------------------------------------------------------------------
suite.test_z_09_last_saves_the_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local ranged, whole
  with_fake(t, {}, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { range = { 5, 7 }, mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    ranged = vim.deepcopy(pd._last[buf])
    pd.run('docx', { mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    whole = vim.deepcopy(pd._last[buf])
  end)
  cleanup(buf, dir)

  t.eq({ ranged and ranged.target, ranged and ranged.range }, { 'html', { 5, 7 } })
  t.eq({ whole and whole.target, whole and whole.range }, { 'docx', nil }, 'the whole document again: no range')
end

-- Z1 ---------------------------------------------------------------------------------
suite.test_z_10_command_with_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  if vim.fn.exists(':PandocDispatch') ~= 2 then
    vim.g.loaded_pandoc_dispatch = nil
    dofile(t.root .. '/plugin/pandoc_dispatch.lua')
  end
  local stdin = dir .. '/stdin.txt'
  with_fake(t, { FAKE_PANDOC_STDIN = stdin }, function()
    vim.api.nvim_set_current_buf(buf)
    vim.cmd('5,6PandocDispatch run html')
    t.ok(wait_free(buf), 'the export did not finish')
  end)
  local read = vim.fn.filereadable(stdin) == 1 and vim.fn.readfile(stdin) or nil
  local made = vim.uv.fs_stat(dir .. '/doc.L5-6.html') ~= nil
  cleanup(buf, dir)

  t.eq(read, { '---', 'title: Informe', '---', '# Uno', 'texto uno' })
  t.ok(made, 'doc.L5-6.html')
end

suite.test_z_11_command_without_range_is_unchanged = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local made
  with_fake(t, {}, function()
    vim.api.nvim_set_current_buf(buf)
    pd.command({ 'run', 'html' }, nil)
    t.ok(wait_free(buf), 'the export did not finish')
    made = vim.uv.fs_stat(dir .. '/doc.html') ~= nil
  end)
  cleanup(buf, dir)

  t.ok(made, 'the whole document, as before')
end

suite.test_z_12_range_with_repeat_or_cancel = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local notes, repeated = nil, 0
  local real_repeat = pd.repeat_last
  ---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
  pd.repeat_last = function() repeated = repeated + 1 end
  local ok, e = pcall(with_fake, t, {}, function(n)
    notes = n
    vim.api.nvim_set_current_buf(buf)
    pd.command({ 'repeat' }, { 5, 6 })
    pd.command({ 'cancel' }, { 5, 6 })
  end)
  pd.repeat_last = real_repeat
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  notes = notes or {}
  t.ok(find_note(notes, vim.log.levels.WARN, 'repeat uses the range of the last export'), show(notes))
  t.ok(find_note(notes, vim.log.levels.WARN, 'cancel takes no range'), show(notes))
  t.eq(repeated, 0, 'repeat did not run')
end

-- Part 2 -------------------------------------------------------------------------------

-- Title of the open menu (the first float), as a string; nil without one.
local function menu_title()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local cfg = vim.api.nvim_win_get_config(win)
    if cfg.relative ~= '' then
      return cfg.title and cfg.title[1] and cfg.title[1][1]
    end
  end
  return nil
end

-- Replaces pd.run with a recorder while body runs; returns the calls.
local function recording_run(body)
  local calls, real = {}, pd.run
  ---@diagnostic disable-next-line: duplicate-set-field (replacing it is the point)
  pd.run = function(id, opts) calls[#calls + 1] = { id = id, opts = vim.deepcopy(opts) } end
  local ok, e = pcall(body)
  pd.run = real
  if not ok then
    error(e, 0)
  end
  return calls
end

local function load_plugin(t)
  if vim.fn.exists(':PandocDispatch') ~= 2 or vim.fn.maparg('<Plug>(PandocDispatch)', 'x') == '' then
    vim.g.loaded_pandoc_dispatch = nil
    dofile(t.root .. '/plugin/pandoc_dispatch.lua')
  end
end

-- Z7, Z8 -------------------------------------------------------------------------------
suite.test_z_13_menu_with_a_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  load_plugin(t)
  local ranged, plain, via_menu
  with_fake(t, {}, function()
    vim.api.nvim_set_current_buf(buf)
    vim.cmd('5,7PandocDispatch')
    ranged = menu_title()
    feed('q')
    vim.cmd('6,8PandocDispatch menu')
    via_menu = menu_title()
    feed('q')
    vim.cmd('PandocDispatch')
    plain = menu_title()
    feed('q')
  end)
  cleanup(buf, dir)

  t.eq({ ranged, via_menu, plain }, { ' pandoc · lines 5–7 ', ' pandoc · lines 6–8 ', ' pandoc ' })
end

-- Z9 -----------------------------------------------------------------------------------
suite.test_z_14_menu_actions_carry_the_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local calls
  with_fake(t, {}, function()
    calls = recording_run(function()
      vim.api.nvim_set_current_buf(buf)
      pd.open({ range = { 5, 7 } })
      feed('h')
      feed('f')
    end)
  end)
  cleanup(buf, dir)

  t.eq(#calls, 1, vim.inspect(calls))
  t.eq({ calls[1].id, calls[1].opts.mode, calls[1].opts.range }, { 'html', 'file', { 5, 7 } })
end

suite.test_z_15_other_format_carries_the_range = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local calls
  with_fake(t, {}, function()
    calls = recording_run(function()
      with_select('rst', function()
        vim.api.nvim_set_current_buf(buf)
        pd.open({ range = { 5, 7 } })
        feed('x')
      end)
    end)
  end)
  cleanup(buf, dir)

  t.eq({ calls[1] and calls[1].id, calls[1] and calls[1].opts.range }, { 'x:rst', { 5, 7 } })
end

-- Z10 ----------------------------------------------------------------------------------
suite.test_z_16_dot_repeats_what_was_saved = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local calls
  with_fake(t, {}, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('docx', { mode = 'file' }) -- saved: the whole document
    t.ok(wait_free(buf), 'the export did not finish')
    calls = recording_run(function()
      pd.open({ range = { 5, 7 } })
      feed('.')
    end)
  end)
  cleanup(buf, dir)

  t.eq(#calls, 1, vim.inspect(calls))
  t.eq({ calls[1].id, calls[1].opts.range }, { 'docx', nil }, 'not the range of the menu')
end

-- Z11 ----------------------------------------------------------------------------------
suite.test_z_17_repeat_exports_the_same_lines = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local stdin = dir .. '/stdin.txt'
  local read
  with_fake(t, { FAKE_PANDOC_STDIN = stdin }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { range = { 8, 9 }, mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.fn.delete(stdin)
    vim.api.nvim_buf_set_lines(buf, 8, 9, false, { 'texto dos, nuevo' })
    pd.repeat_last()
    t.ok(wait_free(buf), 'the repeat did not finish')
    read = vim.fn.filereadable(stdin) == 1 and vim.fn.readfile(stdin) or nil
  end)
  cleanup(buf, dir)

  t.eq(read, { '---', 'title: Informe', '---', '# Dos', 'texto dos, nuevo' }, 'lines 8–9 as they are now')
end

suite.test_z_18_repeat_with_a_range_that_no_longer_fits = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  local notes, argv
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function(n)
    notes = n
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { range = { 8, 9 }, mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.fn.delete(dump)
    vim.api.nvim_buf_set_lines(buf, 5, -1, false, {}) -- 5 lines left
    pd.repeat_last()
    wait_free(buf)
    argv = take_argv(dump)
  end)
  cleanup(buf, dir)

  t.ok(find_note(notes or {}, vim.log.levels.ERROR, '8-9'), show(notes))
  t.eq(argv, nil, 'no process')
end

-- Z12 ----------------------------------------------------------------------------------
suite.test_z_19_visual_plug_mapping = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  load_plugin(t)
  local title, mode_after
  with_fake(t, {}, function()
    vim.api.nvim_set_current_buf(buf)
    vim.api.nvim_win_set_cursor(0, { 5, 0 })
    feed('vjj<Plug>(PandocDispatch)') -- charwise: still whole lines 5–7
    title = menu_title()
    feed('q')
    mode_after = vim.api.nvim_get_mode().mode
  end)
  cleanup(buf, dir)

  t.eq(title, ' pandoc · lines 5–7 ')
  t.eq(mode_after, 'n', 'visual mode was left')
end


-- v0.3: exporting on save ------------------------------------------------------------

-- Writes buf as :w would, whatever the current buffer is.
local function save(buf)
  vim.api.nvim_buf_call(buf, function() vim.cmd('silent write') end)
end

-- Runs body(ctx) with the fake pandoc counting the exports and dumping the
-- argv. ctx = { notes, runs() → number of exports, argv = dump path }.
-- Every watch is stopped before the fake configuration is restored, so no
-- late save exports with the real pandoc.
local function with_watch(t, env, body)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local ctx = { count = dir .. '/runs.txt', argv = dir .. '/argv.txt' }
  function ctx.runs()
    return vim.fn.filereadable(ctx.count) == 1 and #vim.fn.readfile(ctx.count) or 0
  end
  local full = vim.tbl_extend('force', { FAKE_PANDOC_RUNS = ctx.count, FAKE_PANDOC_ARGV = ctx.argv }, env or {})
  with_fake(t, full, function(notes)
    ctx.notes = notes
    local ok, e = pcall(body, ctx)
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if pd.watching and pd.watching(b) then
        pd.unwatch(b)
      end
    end
    if not ok then
      error(e, 0)
    end
  end)
  vim.fn.delete(dir, 'rf')
end

-- Waits until there are n exports and buf is free, then a little longer
-- to see that no more come. Returns the final count.
local function settle(ctx, buf, n)
  vim.wait(WAIT_MS, function() return ctx.runs() >= n and pd._running[buf] == nil end, 10)
  vim.wait(400, function() return ctx.runs() > n end, 10)
  return ctx.runs()
end

-- T1 ----------------------------------------------------------------------------------
suite.test_t_01_watch_the_last_export = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before, after, args, note
  with_watch(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('docx', { mode = 'file', toggles = { toc = true } })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.fn.delete(ctx.argv)
    pd.watch(buf)
    note = find_note(ctx.notes, vim.log.levels.INFO, 'watching: docx')
    before = ctx.runs()
    save(buf)
    after = settle(ctx, buf, before + 1)
    args = take_argv(ctx.argv)
  end)
  cleanup(buf, dir)

  t.ok(note, 'INFO "watching: docx"')
  t.eq(after - before, 1, 'one export per save')
  t.ok(args and vim.tbl_contains(args, '--to=docx'), 'the same target: ' .. vim.inspect(args))
  t.ok(args and vim.tbl_contains(args, '--toc'), 'the same toggles: ' .. vim.inspect(args))
end

suite.test_t_02_nothing_to_watch = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local scratch = vim.api.nvim_create_buf(false, true)
  local watching, watching_scratch, warn, err
  with_watch(t, {}, function(ctx)
    pd.watch(buf)
    watching = pd.watching(buf)
    warn = find_note(ctx.notes, vim.log.levels.WARN, 'nothing to watch')
    pd.watch(scratch, 'html')
    watching_scratch = pd.watching(scratch)
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'pandoc-dispatch: ')
  end)
  cleanup(buf, dir)
  cleanup(scratch)

  t.eq(watching, nil, 'no previous export: not watching')
  t.ok(warn, 'WARN "nothing to watch"')
  t.eq(watching_scratch, nil, 'a buffer that is not a file: not watching')
  t.ok(err, 'ERROR for a buffer that is not a file')
end

-- T2 ----------------------------------------------------------------------------------
suite.test_t_03_watch_with_a_target = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local first, second, changed, count, args
  with_watch(t, {}, function(ctx)
    pd.watch(buf, 'html') -- no previous export needed
    first = pd.watching(buf)
    pd.watch(buf, 'docx')
    changed = pd.watching(buf)
    save(buf)
    count = settle(ctx, buf, 1)
    args = take_argv(ctx.argv)
    second = pd.watching(buf)
  end)
  cleanup(buf, dir)

  t.eq(first, 'html')
  t.eq(changed, 'docx', 'watching already: the target changes')
  t.eq(second, 'docx', 'it stays on')
  t.eq(count, 1, 'one export per save, not one per watch call')
  t.ok(args and vim.tbl_contains(args, '--to=docx'), vim.inspect(args))
end

suite.test_t_04_unknown_target = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local err, watching
  with_watch(t, {}, function(ctx)
    pd.watch(buf, 'html')
    pd.watch(buf, 'nope')
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'nope')
    watching = pd.watching(buf)
  end)
  cleanup(buf, dir)

  t.ok(err, 'ERROR that names the target')
  t.eq(watching, 'html', 'nothing changes')
end

-- T3 ----------------------------------------------------------------------------------
suite.test_t_05_unwatch_is_per_buffer = function(t)
  local a, _, dir_a = file_buffer('a.md', { '# A' }, 'markdown')
  local b, _, dir_b = file_buffer('b.md', { '# B' }, 'markdown')
  local wa, wb, note, count
  with_watch(t, {}, function(ctx)
    pd.watch(a, 'html')
    pd.watch(b, 'html')
    pd.unwatch(a)
    wa, wb = pd.watching(a), pd.watching(b)
    note = find_note(ctx.notes, vim.log.levels.INFO, 'stopped watching')
    save(a)
    count = settle(ctx, a, 0)
  end)
  cleanup(a, dir_a)
  cleanup(b, dir_b)

  t.eq({ wa, wb }, { nil, 'html' })
  t.ok(note, 'INFO "stopped watching"')
  t.eq(count, 0, 'writing a buffer no longer watched exports nothing')
end

suite.test_t_06_deleting_the_buffer_stops_it = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local left
  with_watch(t, {}, function()
    pd.watch(buf, 'html')
    vim.api.nvim_buf_delete(buf, { force = true })
    local ok, list = pcall(vim.api.nvim_get_autocmds, { group = 'pandoc_dispatch_watch' })
    left = ok and vim.tbl_filter(function(au) return au.buffer == buf end, list) or {}
  end)
  cleanup(buf, dir)

  t.eq(pd.watching(buf), nil)
  t.eq(left, {}, 'no autocommand left for the deleted buffer')
end

-- T4 ----------------------------------------------------------------------------------
suite.test_t_07_turning_it_on_does_not_export = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local other, _, dir_o = file_buffer('otro.md', { '# Otro' }, 'markdown')
  local on, unwatched
  with_watch(t, {}, function(ctx)
    pd.watch(buf, 'html')
    on = settle(ctx, buf, 0)
    save(other)
    unwatched = settle(ctx, other, 0)
  end)
  cleanup(buf, dir)
  cleanup(other, dir_o)

  t.eq(on, 0, 'watch waits for the next write')
  t.eq(unwatched, 0, 'a buffer that is not watched exports nothing')
end

suite.test_t_08_exports_the_written_buffer_not_the_current_one = function(t)
  -- Neovim runs BufWritePost with the written buffer as the current one,
  -- also for :wall; the pending export, though, starts when the process
  -- ends, whatever buffer the user is in by then.
  local buf, _, dir = file_buffer('a.md', { '# A' }, 'markdown')
  local other, _, dir_o = file_buffer('b.md', { '# B' }, 'markdown')
  local args, count, started
  with_watch(t, { FAKE_PANDOC_SLEEP = '0.3' }, function(ctx)
    pd.watch(buf, 'html')
    vim.api.nvim_set_current_buf(other)
    vim.api.nvim_buf_set_lines(buf, -1, -1, false, { 'más' })
    vim.cmd('silent wall') -- writes a.md from b.md
    started = pd._running[buf] ~= nil
    save(buf) -- pending: it starts when the first one ends, with b.md current
    count = settle(ctx, buf, 2)
    args = take_argv(ctx.argv)
  end)
  cleanup(buf, dir)
  cleanup(other, dir_o)

  t.ok(started, ':wall from another buffer exports the watched one')
  t.eq(count, 2)
  t.eq(args and args[#args], 'a.md', 'the pending export is of a.md too: ' .. vim.inspect(args))
end

-- T5 ----------------------------------------------------------------------------------
suite.test_t_09_opens_only_through_the_viewer = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local calls, opened
  with_viewer(t, nil, {}, function(ctx)
    pd.watch(buf, 'html')
    save(buf)
    t.ok(vim.wait(WAIT_MS, function() return pd._running[buf] == nil end, 10), 'first export')
    calls = viewer_calls(ctx.log, 1)
    save(buf)
    t.ok(vim.wait(WAIT_MS, function() return pd._running[buf] == nil end, 10), 'second export')
    vim.wait(200)
    calls = viewer_calls(ctx.log, 1)
    opened = ctx.opened
    pd.unwatch(buf)
  end)
  cleanup(buf, dir)

  t.eq(#calls, 1, 'the viewer is started once and reloads by itself')
  t.eq(opened, {}, 'vim.ui.open is not used')
end

suite.test_t_10_without_viewer_nothing_opens = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened
  with_viewer(t, nil, {}, function(ctx)
    set_cfg('targets', nil) -- html without viewer; open = true
    pd.watch(buf, 'html')
    save(buf)
    t.ok(vim.wait(WAIT_MS, function() return pd._running[buf] == nil end, 10))
    vim.wait(200)
    opened = ctx.opened
    pd.unwatch(buf)
  end)
  cleanup(buf, dir)

  t.eq(opened, {}, 'no browser tab on every write')
end

suite.test_t_11_buffer_mode_is_kept = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  reset_out()
  local refreshed
  with_watch(t, HTML_OUT, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'buffer' })
    t.ok(wait_free(buf), 'the first export did not finish')
    vim.api.nvim_buf_delete(assert(out_buf('html', buf), 'precondition: the output buffer'), { force = true })
    pd.watch(buf)
    save(buf)
    settle(ctx, buf, 2)
    local ob = out_buf('html', buf)
    refreshed = ob and vim.api.nvim_buf_get_lines(ob, 0, -1, false)
  end)
  reset_out()
  cleanup(buf, dir)

  t.eq(refreshed, HTML_LINES, 'the output buffer comes back with the result')
end

-- T6 ----------------------------------------------------------------------------------
suite.test_t_12_writes_during_an_export_coalesce = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local count, warn
  with_watch(t, { FAKE_PANDOC_SLEEP = '0.3' }, function(ctx)
    pd.watch(buf, 'html')
    save(buf)
    t.ok(pd._running[buf], 'precondition: the first export is running')
    save(buf)
    save(buf)
    save(buf)
    count = settle(ctx, buf, 2)
    warn = find_note(ctx.notes, vim.log.levels.WARN, 'already running')
  end)
  cleanup(buf, dir)

  t.eq(count, 2, 'the running one plus ONE more for all the writes in between')
  t.eq(warn, nil, 'no "already running" warning')
end

-- T7 ----------------------------------------------------------------------------------
suite.test_t_13_errors_do_not_open_the_quickfix = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  reset_qf()
  local title, size, window
  with_watch(t, LATEX_43, function(ctx)
    pd.watch(buf, 'html')
    save(buf)
    settle(ctx, buf, 1)
    title = qf_title()
    size = #vim.fn.getqflist()
    window = qf_window_open()
  end)
  reset_qf()
  cleanup(buf, dir)

  t.eq(title, 'pandoc: html', 'the quickfix list is filled')
  t.ok(size > 0, 'with the items')
  t.eq(window, false, 'its window does not open')
end

-- T8 ----------------------------------------------------------------------------------
suite.test_t_14_ranges_are_not_watched = function(t)
  local buf, _, dir = file_buffer('doc.md', SEL_DOC, 'markdown')
  load_plugin(t)
  local refused, warn, with_target, args, by_command
  with_watch(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file', range = { 8, 9 } })
    t.ok(wait_free(buf), 'the export did not finish')
    pd.watch(buf)
    refused = pd.watching(buf)
    warn = find_note(ctx.notes, vim.log.levels.WARN, 'watch exports the whole document')

    vim.fn.delete(ctx.argv)
    pd.watch(buf, 'html')
    with_target = pd.watching(buf)
    save(buf)
    settle(ctx, buf, 2)
    args = take_argv(ctx.argv)
    pd.unwatch(buf)

    for i = #ctx.notes, 1, -1 do
      ctx.notes[i] = nil
    end
    vim.cmd('5,7PandocDispatch watch')
    by_command = { pd.watching(buf), find_note(ctx.notes, vim.log.levels.WARN, 'watch exports the whole document') ~= nil }
  end)
  cleanup(buf, dir)

  t.eq(refused, nil, 'the last export was a range: not watching')
  t.ok(warn, 'WARN "watch exports the whole document"')
  t.eq(with_target, 'html')
  t.ok(args and args[#args] == 'doc.md' and args[#args - 1] == '--',
    'with a target, the whole document: ' .. vim.inspect(args))
  t.eq(by_command, { nil, true }, ':[range]PandocDispatch watch warns and does not watch')
end

-- T9 ----------------------------------------------------------------------------------
suite.test_t_15_the_plugins_own_save_does_not_trigger = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local count, warn
  with_watch(t, {}, function(ctx)
    pd.watch(buf, 'html')
    vim.api.nvim_buf_set_lines(buf, -1, -1, false, { 'más texto' })
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' }) -- saves first (I5)
    count = settle(ctx, buf, 1)
    warn = find_note(ctx.notes, vim.log.levels.WARN, 'already running')
  end)
  cleanup(buf, dir)

  t.eq(count, 1, 'one export: the run, not the run plus the watch')
  t.eq(warn, nil, show({ warn }))
end

-- T10 ---------------------------------------------------------------------------------
suite.test_t_16_command_toggles = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  load_plugin(t)
  local states = {}
  with_watch(t, {}, function()
    vim.api.nvim_set_current_buf(buf)
    vim.cmd('PandocDispatch watch html')
    states[1] = pd.watching(buf)
    vim.cmd('PandocDispatch watch')
    states[2] = pd.watching(buf) or false
    pd.run('docx', { mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    vim.cmd('PandocDispatch watch')
    states[3] = pd.watching(buf)
  end)
  cleanup(buf, dir)

  t.eq(states, { 'html', false, 'docx' }, 'on with a target, off, on with the last export')
  t.ok(vim.tbl_contains(pd.subcommand_names(), 'watch'), 'completed like the others')
end

suite.test_t_17_the_event_says_watch = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_watch(t, {}, function(ctx)
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
      pd.watch(buf, 'html')
      save(buf)
      settle(ctx, buf, 2)
    end)
  end)
  cleanup(buf, dir)

  t.eq(#events, 2)
  t.eq({ events[1] and events[1].watch, events[2] and events[2].watch }, { nil, true })
end


-- v0.4: the section at the cursor -----------------------------------------------------

local SEC_DOC = {
  '---',              -- 1
  'title: Tesis',     -- 2
  '---',              -- 3
  '',                 -- 4
  'Preámbulo.',       -- 5
  '',                 -- 6
  '# Introducción',   -- 7
  '',                 -- 8
  'texto intro',      -- 9
  '',                 -- 10
  '## Motivación',    -- 11
  '',                 -- 12
  'texto motivación', -- 13
  '',                 -- 14
  '# Métodos',        -- 15
  '',                 -- 16
  'texto métodos',    -- 17
}
local YAML = { '---', 'title: Tesis', '---' }

-- The YAML block and lines first..last of SEC_DOC: what pandoc should read.
local function sec_stdin(first, last)
  return vim.list_extend(vim.deepcopy(YAML), vim.list_slice(SEC_DOC, first, last))
end

-- Runs body(ctx) with the fake pandoc dumping argv and stdin.
-- ctx = { notes, read() → stdin lines or nil (and deletes it), argv() }.
local function with_sec(t, env, body)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local ctx = { stdin = dir .. '/stdin.txt', dump = dir .. '/argv.txt' }
  function ctx.read()
    local r = vim.fn.filereadable(ctx.stdin) == 1 and vim.fn.readfile(ctx.stdin) or nil
    vim.fn.delete(ctx.stdin)
    return r
  end
  function ctx.argv() return take_argv(ctx.dump) end
  with_fake(t, vim.tbl_extend('force', { FAKE_PANDOC_STDIN = ctx.stdin, FAKE_PANDOC_ARGV = ctx.dump }, env or {}),
    function(notes)
      ctx.notes = notes
      body(ctx)
    end)
  vim.fn.delete(dir, 'rf')
end

local function at(buf, lnum)
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_win_set_cursor(0, { lnum, 0 })
end

-- Z20 ---------------------------------------------------------------------------------
suite.test_z_20_section_command_exports_the_section = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  load_plugin(t)
  local read, made
  with_sec(t, {}, function(ctx)
    at(buf, 13)
    vim.cmd('PandocDispatch section html')
    t.ok(wait_free(buf), 'the export did not finish')
    read = ctx.read()
    made = vim.uv.fs_stat(dir .. '/doc.motivación.html') ~= nil
  end)
  cleanup(buf, dir)

  t.eq(read, sec_stdin(11, 14), 'the YAML block and the section of line 13')
  t.ok(made, 'doc.motivación.html (R18)')
  t.ok(vim.tbl_contains(pd.subcommand_names(), 'section'))
end

suite.test_z_21_section_menu_and_plug = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  load_plugin(t)
  local by_command, by_plug
  with_sec(t, {}, function()
    at(buf, 13)
    vim.cmd('PandocDispatch section')
    by_command = menu_title()
    feed('q')
    at(buf, 9)
    feed('<Plug>(PandocDispatchSection)')
    by_plug = menu_title()
    feed('q')
  end)
  cleanup(buf, dir)

  t.eq(by_command, ' pandoc · § Motivación ')
  t.eq(by_plug, ' pandoc · § Introducción ', 'line 9: the chapter')
end

-- Z21 ---------------------------------------------------------------------------------
suite.test_z_22_only_markdown = function(t)
  local rst, _, dir_r = file_buffer('doc.rst', { 'Título', '======', '', 'texto' }, 'rst')
  local pdc, _, dir_p = file_buffer('doc.txt', SEC_DOC, 'pandoc')
  load_plugin(t)
  local err, argv_rst, title_pdc
  with_sec(t, {}, function(ctx)
    at(rst, 4)
    vim.cmd('PandocDispatch section html')
    wait_free(rst)
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'sections need markdown (this buffer is read as rst)')
    argv_rst = ctx.argv()
    set_cfg('readers', { pandoc = 'markdown-citations' }) -- starts with markdown
    at(pdc, 13)
    vim.cmd('PandocDispatch section')
    title_pdc = menu_title()
    feed('q')
  end)
  cleanup(rst, dir_r)
  cleanup(pdc, dir_p)

  t.ok(err, 'ERROR for a buffer read as rst')
  t.eq(argv_rst, nil, 'no process')
  t.eq(title_pdc, ' pandoc · § Motivación ', 'a reader that starts with markdown')
end

suite.test_z_23_no_section_at_the_cursor = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  load_plugin(t)
  local err, title, argv
  with_sec(t, {}, function(ctx)
    at(buf, 5)
    vim.cmd('PandocDispatch section')
    title = menu_title()
    vim.cmd('PandocDispatch section html')
    wait_free(buf)
    argv = ctx.argv()
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'line 5')
  end)
  cleanup(buf, dir)

  t.ok(err, 'ERROR that names the line')
  t.eq({ title, argv }, { nil, nil }, 'no menu, no process')
end

-- Z22, Z27 ----------------------------------------------------------------------------
suite.test_z_24_run_finds_the_section_by_id = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local read, events, err, argv, menu, menu_err
  with_sec(t, {}, function(ctx)
    events = done_events(function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { section = 'métodos', mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
    end)
    read = ctx.read()
    ctx.argv() -- the first export's
    pd.run('html', { section = 'nope', mode = 'file' })
    wait_free(buf)
    argv = ctx.argv()
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'section not found: nope')
    for i = #ctx.notes, 1, -1 do
      ctx.notes[i] = nil
    end
    pd.open({ section = 'nope' })
    menu = menu_title()
    if menu then
      feed('q')
    end
    menu_err = find_note(ctx.notes, vim.log.levels.ERROR, 'section not found: nope')
  end)
  cleanup(buf, dir)

  t.eq(menu, nil, 'M.open: no menu for a section that does not exist')
  t.ok(menu_err, 'M.open: the same ERROR')
  t.eq(read, sec_stdin(15, 17))
  t.eq(events[1] and { events[1].section, events[1].range, events[1].output },
    { 'métodos', { 15, 17 }, dir .. '/doc.métodos.html' })
  t.ok(err, 'ERROR "section not found: nope"')
  t.eq(argv, nil, 'no process for a section that does not exist')
end

-- Z23 ---------------------------------------------------------------------------------
suite.test_z_25_progress_and_output_buffer = function(t)
  local buf, path, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local texts, out
  with_progress(t, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function(ev)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { section = 'motivación', mode = 'buffer' })
    t.ok(wait_free(buf), 'the export did not finish')
    texts = vim.tbl_map(function(e) return e.text end, ev)
    out = vim.fn.bufnr('pandoc://html/' .. path .. '#motivación')
  end)
  if out ~= -1 then
    vim.cmd('only')
    vim.api.nvim_buf_delete(out, { force = true })
  end
  cleanup(buf, dir)

  t.eq(texts, { 'html (§ Motivación): exporting…', 'html (§ Motivación): ok' }, 'the title, not the id')
  t.ok(out ~= -1, 'expected the buffer pandoc://html/<path>#motivación')
end

-- Z24 ---------------------------------------------------------------------------------
suite.test_z_26_menu_actions_carry_the_section = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local calls, other
  with_fake(t, {}, function()
    calls = recording_run(function()
      vim.api.nvim_set_current_buf(buf)
      pd.open({ section = 'introducción' })
      feed('h')
      feed('f')
    end)
    other = recording_run(function()
      with_select('rst', function()
        pd.open({ section = 'introducción' })
        feed('x')
      end)
    end)
  end)
  cleanup(buf, dir)

  t.eq(calls[1] and { calls[1].id, calls[1].opts.mode, calls[1].opts.section, calls[1].opts.range },
    { 'html', 'file', 'introducción', nil })
  t.eq(other[1] and { other[1].id, other[1].opts.section }, { 'x:rst', 'introducción' })
end

-- Z25 ---------------------------------------------------------------------------------
suite.test_z_27_repeat_follows_the_heading = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local saved, read, events, after_whole
  with_sec(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { section = 'métodos', mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    saved = vim.deepcopy(pd._last[buf])
    ctx.read()
    vim.api.nvim_buf_set_lines(buf, 5, 5, false, { 'dos líneas', 'nuevas' }) -- above the section
    events = done_events(function()
      pd.repeat_last()
      t.ok(wait_free(buf), 'the repeat did not finish')
    end)
    read = ctx.read()
    pd.run('html', { mode = 'file' })
    t.ok(wait_free(buf), 'the whole export did not finish')
    after_whole = pd._last[buf].section
  end)
  cleanup(buf, dir)

  t.eq(saved and { saved.section, saved.range }, { 'métodos', { 15, 17 } })
  t.eq(read, sec_stdin(15, 17), 'the same section, two lines further down')
  t.eq(events[1] and { events[1].section, events[1].range }, { 'métodos', { 17, 19 } })
  t.eq(after_whole, nil, 'an export of the whole document forgets the section')
end

suite.test_z_28_repeat_when_the_section_is_gone = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local err, argv
  with_sec(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { section = 'métodos', mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    ctx.argv()
    vim.api.nvim_buf_set_lines(buf, 14, 15, false, { '# Resultados' })
    pd.repeat_last()
    wait_free(buf)
    argv = ctx.argv()
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'section not found: métodos')
  end)
  cleanup(buf, dir)

  t.ok(err, 'ERROR "section not found: métodos"')
  t.eq(argv, nil, 'no process')
end

-- Z26 ---------------------------------------------------------------------------------
suite.test_z_29_watch_follows_the_section = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local stdin = dir .. '/stdin.txt'
  local watching, read, whole
  with_watch(t, { FAKE_PANDOC_STDIN = stdin }, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { section = 'motivación', mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    pd.watch(buf)
    watching = pd.watching(buf)
    vim.fn.delete(stdin)
    vim.api.nvim_buf_set_lines(buf, 5, 5, false, { 'nueva' })
    save(buf)
    settle(ctx, buf, 2)
    read = vim.fn.filereadable(stdin) == 1 and vim.fn.readfile(stdin) or nil
    vim.fn.delete(ctx.argv)
    pd.watch(buf, 'html') -- a target: the whole document
    save(buf)
    settle(ctx, buf, 3)
    whole = take_argv(ctx.argv)
  end)
  cleanup(buf, dir)

  t.eq(watching, 'html')
  t.eq(read, sec_stdin(11, 14), 'the section, found again after the new line')
  t.ok(whole and whole[#whole] == 'doc.md', 'watch {target}: the whole document: ' .. vim.inspect(whole))
end

suite.test_z_30_watch_when_the_section_is_gone = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  local err, still
  with_watch(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { section = 'métodos', mode = 'file' })
    t.ok(wait_free(buf), 'the export did not finish')
    pd.watch(buf)
    vim.api.nvim_buf_set_lines(buf, 14, 15, false, { '# Resultados' })
    save(buf)
    settle(ctx, buf, 1)
    err = find_note(ctx.notes, vim.log.levels.ERROR, 'section not found: métodos')
    still = pd.watching(buf)
  end)
  cleanup(buf, dir)

  t.ok(err, 'ERROR on the write')
  t.eq(still, 'html', 'the watch goes on')
end

-- Z28 ---------------------------------------------------------------------------------
suite.test_z_31_section_takes_no_range = function(t)
  local buf, _, dir = file_buffer('doc.md', SEC_DOC, 'markdown')
  load_plugin(t)
  local warn, title, argv
  with_sec(t, {}, function(ctx)
    at(buf, 13)
    vim.cmd('5,7PandocDispatch section')
    title = menu_title()
    vim.cmd('5,7PandocDispatch section html')
    wait_free(buf)
    argv = ctx.argv()
    warn = find_note(ctx.notes, vim.log.levels.WARN, 'section takes no range')
  end)
  cleanup(buf, dir)

  t.ok(warn, 'WARN "section takes no range"')
  t.eq({ title, argv }, { nil, nil }, 'no menu, no process')
end

-- Z29 ---------------------------------------------------------------------------------
local NOTE_DOC = {
  '---',                       -- 1
  'title: Tesis',              -- 2
  '---',                       -- 3
  '',                          -- 4
  '# Introducción',            -- 5
  '',                          -- 6
  'Texto[^a] y un [enlace].',  -- 7
  '',                          -- 8
  '# Métodos',                 -- 9
  '',                          -- 10
  'Sin notas.',                -- 11
  '',                          -- 12
  '[^a]: Nota a.',             -- 13
  '',                          -- 14
  '[enlace]: https://e.org',   -- 15
}
local NOTE_DEFS = { '', '[^a]: Nota a.', '', '[enlace]: https://e.org' }

-- The YAML block, lines first..last of NOTE_DOC and, after them, defs.
local function note_stdin(first, last, defs)
  local out = vim.list_extend(vim.deepcopy(YAML), vim.list_slice(NOTE_DOC, first, last))
  return vim.list_extend(out, defs or {})
end

suite.test_z_32_definitions_go_with_the_section = function(t)
  local buf, _, dir = file_buffer('doc.md', NOTE_DOC, 'markdown')
  local sec, range, own
  with_sec(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { section = 'introducción', mode = 'file' })
    wait_free(buf)
    sec = ctx.read()
    vim.cmd('7PandocDispatch run html')
    wait_free(buf)
    range = ctx.read()
    -- Métodos has the definitions, and uses none: they go blank.
    pd.run('html', { section = 'métodos', mode = 'file' })
    wait_free(buf)
    own = ctx.read()
  end)
  cleanup(buf, dir)

  t.eq(sec, note_stdin(5, 8, NOTE_DEFS), 'section')
  t.eq(range, note_stdin(7, 7, NOTE_DEFS), 'range')
  t.eq(own, vim.list_extend(note_stdin(9, 12), { '', '', '' }), 'nothing to add, two to drop')
end

suite.test_z_33_only_for_markdown = function(t)
  local buf, _, dir = file_buffer('doc.rst', NOTE_DOC, 'rst')
  local got
  with_sec(t, {}, function(ctx)
    vim.api.nvim_set_current_buf(buf)
    vim.cmd('7PandocDispatch run html')
    wait_free(buf)
    got = ctx.read()
  end)
  cleanup(buf, dir)

  t.eq(got, note_stdin(7, 7), 'as before: no definitions')
end

suite.test_z_34_positions_inside_a_definition = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', NOTE_DOC, 'markdown')
  local qf
  -- stdin: YAML 1–3, lines 5–8 at 4–7, blank 8, the note (line 13) at 9.
  with_fake(t, { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt', FAKE_PANDOC_LOG = 'log/stdin_aviso_nota_0.json' },
    function()
      vim.api.nvim_set_current_buf(buf)
      pd.run('html', { section = 'introducción', mode = 'file' })
      t.ok(wait_free(buf), 'the export did not finish')
      qf = vim.fn.getqflist()
    end)
  reset_qf()
  local dg = diags(buf)
  vim.diagnostic.reset(ns(), buf)
  cleanup(buf, dir)

  t.eq(#qf, 1, vim.inspect(qf))
  t.eq({ qf[1].bufnr == buf, qf[1].lnum, qf[1].col }, { true, 13, 3 })
  t.eq({ #dg, dg[1] and dg[1].lnum }, { 1, 12 })
end

-- OD1, OD2 ---------------------------------------------------------------------------
local function export_od(t, buf, output_dir, ctx_body)
  local argv, notes
  with_sec(t, {}, function(ctx)
    set_cfg('output_dir', output_dir)
    vim.api.nvim_set_current_buf(buf)
    if ctx_body then
      ctx_body(ctx)
    else
      pd.run('html', { mode = 'file' })
      wait_free(buf)
    end
    argv, notes = ctx.argv(), ctx.notes
  end)
  return argv and without_log(argv), notes
end

local function output_arg(argv)
  for _, a in ipairs(argv or {}) do
    local out = a:match('^%-%-output=(.*)$')
    if out then
      return out
    end
  end
  return nil
end

suite.test_od_01_relative_to_the_document = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# T' }, 'markdown')
  local argv = export_od(t, buf, 'build/html')
  local made = vim.uv.fs_stat(dir .. '/build/html/doc.html') ~= nil
  cleanup(buf, dir)

  t.eq(output_arg(argv), dir .. '/build/html/doc.html')
  t.ok(made, 'build/html created, with its parent, and the file in it')
end

suite.test_od_02_absolute_and_home = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# T' }, 'markdown')
  local other = vim.fn.tempname()
  local abs = export_od(t, buf, other .. '/out/')
  local home = vim.env.HOME
  vim.env.HOME = other
  local ok, tilde = pcall(export_od, t, buf, '~/exports')
  vim.env.HOME = home
  local made = vim.uv.fs_stat(other .. '/exports/doc.html') ~= nil
  cleanup(buf, dir)
  vim.fn.delete(other, 'rf')

  t.eq(output_arg(abs), other .. '/out/doc.html')
  t.ok(ok, tostring(tilde))
  t.eq(output_arg(tilde), other .. '/exports/doc.html')
  t.ok(made, '~/exports created')
end

suite.test_od_03_cannot_create = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# T' }, 'markdown')
  vim.fn.writefile({ 'a file' }, dir .. '/build') -- a file where the directory should be
  local argv, notes = export_od(t, buf, 'build')
  cleanup(buf, dir)

  t.eq(argv, nil, 'no process')
  t.ok(find_note(notes or {}, vim.log.levels.ERROR, 'cannot create the output directory ' .. dir .. '/build'),
    show(notes or {}))
end

suite.test_od_04_buffer_mode_creates_nothing = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# T' }, 'markdown')
  local argv = export_od(t, buf, 'build', function()
    pd.run('html', { mode = 'buffer' })
    wait_free(buf)
  end)
  local made = vim.uv.fs_stat(dir .. '/build') ~= nil
  cleanup(buf, dir)
  reset_out()

  t.eq(output_arg(argv), nil)
  t.ok(not made, 'no directory')
end

-- OD3 ---------------------------------------------------------------------------------
suite.test_od_05_event_and_viewer = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# T' }, 'markdown')
  local calls
  local events = done_events(function()
    with_viewer(t, nil, {}, function(ctx)
      set_cfg('output_dir', 'build')
      export_html(t, buf) -- no mode: the result opens
      calls = viewer_calls(ctx.log, 1)
    end)
  end)
  cleanup(buf, dir)

  t.eq(events[1] and events[1].output, dir .. '/build/doc.html')
  t.eq(calls, { dir .. '/build/doc.html' }, 'the viewer gets the file in the directory')
end

return suite
