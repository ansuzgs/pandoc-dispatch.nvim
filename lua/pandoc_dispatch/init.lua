local M = {}

local config = require('pandoc_dispatch.config')
local defaults = require('pandoc_dispatch.defaults')

-- At the very top: functions all over the file use it (M.open too).
local function notify(msg, level)
  vim.notify('pandoc-dispatch: ' .. msg, level)
end

-- 5.2: the user's configuration (vim.g.pandoc_dispatch), resolved. It is
-- read once per action and passed down: a running export does not change
-- even if the user touches vim.g meanwhile.
---@return pd.Config|nil
---@return string|nil err
local function get_config()
  local cfg, err = config.get()
  if not cfg then
    return nil, 'invalid configuration: ' .. err
  end
  return cfg
end

-- 5.1: the last export of each buffer: buf → { target, mode, toggles }.
-- At the very top: M.open, M.run and M.repeat_last use it. Not cleaned up
-- when buffers close: Neovim does not reuse buffer numbers.
local last = {}
M._last = last -- the SAME table, for the tests

-- 7.2 (W3): cmd → output formats of that pandoc. Once per session and per
-- cmd; failures are not cached. The SAME table in M._formats, for the tests.
local formats_cache = {}
M._formats = formats_cache

--- The output formats cmd has ('<cmd> --list-output-formats').
---@param cmd string
---@return table<string, true>|nil set
---@return string|nil err
function M.output_formats(cmd)
  if formats_cache[cmd] then
    return formats_cache[cmd]
  end
  if vim.fn.executable(cmd) ~= 1 then
    return nil, cmd .. ' is not executable'
  end
  -- Synchronous: :checkhealth and the menu (7.3) need the answer to go on.
  -- pandoc takes milliseconds; 5 s is a ceiling.
  local res = vim.system({ cmd, '--list-output-formats' }, { text = true }):wait(5000)
  if res.code ~= 0 then
    local why = res.code == 124 and 'did not answer within 5 s' or ('exited with code %d'):format(res.code)
    return nil, ('%s --list-output-formats %s'):format(cmd, why)
  end
  formats_cache[cmd] = require('pandoc_dispatch.formats').parse(res.stdout)
  return formats_cache[cmd]
end

-- 7.1 (F1): what the target's defaults file already enables, looked up from
-- dir. {} if the target has no defaults or the file is missing (F2: pandoc
-- will say so). The first readable candidate wins, as in pandoc.
---@param target? pd.Target
---@param dir string
---@return table<string, boolean>
local function provides_for(target, dir)
  if not (target and target.defaults) then
    return {}
  end
  local env = { XDG_DATA_HOME = vim.env.XDG_DATA_HOME, HOME = vim.env.HOME }
  for _, path in ipairs(defaults.candidates(target.defaults, dir, env)) do
    if vim.fn.filereadable(path) == 1 then
      local text = table.concat(vim.fn.readfile(path), '\n')
      return defaults.provides_citeproc(text) and { citeproc = true } or {}
    end
  end
  return {}
end

---@param cfg pd.Config
---@param id string
---@return pd.Target|nil
local function find_target(cfg, id)
  for _, target in ipairs(cfg.targets) do
    if target.id == id then
      return target
    end
  end
end

-- T9: buffers the plugin is writing itself (I5): their write does not
-- trigger the watch.
local saving = {}

-- OD1: output_dir, absolute: relative to the document's directory, '~'
-- expanded. nil without one.
---@param cfg pd.Config
---@param doc_dir string
---@return string|nil
local function output_dir_for(cfg, doc_dir)
  if not cfg.output_dir then
    return nil
  end
  local d = vim.fs.normalize(cfg.output_dir)
  if d:sub(1, 1) ~= '/' then
    d = vim.fs.normalize(doc_dir .. '/' .. d)
  end
  return d
end

-- 5a: request (pd.Request) from a buffer.
-- 4.5: opts = { mode = 'file'|'buffer', toggles } (default file and {}).
---@param buf integer
---@param target_id string
-- 5.2: opts.config, the configuration already resolved (else config.get()).
-- 6.1: opts.log, the path of the JSON log pandoc must write.
---@param opts? { mode?: string, toggles?: table<string, boolean>, config?: pd.Config, log?: string, range?: integer[], section?: string }
---@return pd.Request|nil
---@return string|nil err
function M._request_for(buf, target_id, opts)
  opts = opts or {}
  local cfg, cfg_err = opts.config, nil
  if not cfg then
    cfg, cfg_err = get_config()
    if not cfg then
      return nil, cfg_err
    end
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' then
    return nil, 'the buffer has no file: save it before exporting'
  end
  if vim.bo[buf].buftype ~= '' then
    return nil, ('the buffer is not a regular file (buftype=%s)'):format(vim.bo[buf].buftype)
  end

  -- pandoc reads from disk: save the changes, in the context of buf.
  saving[buf] = true
  local ok, e = pcall(vim.api.nvim_buf_call, buf, function()
    vim.cmd('silent update')
  end)
  saving[buf] = nil
  if not ok then
    error(e, 0)
  end

  return {
    path = vim.fn.fnamemodify(name, ':p'),
    filetype = vim.bo[buf].filetype,
    target_id = target_id,
    mode = opts.mode or 'file',
    -- A copy: the request must not change if the caller reuses its table.
    toggles = vim.deepcopy(opts.toggles or {}),
    pdf_engine = cfg.pdf_engine,
    readers = cfg.readers,
    log = opts.log,
    range = opts.range, -- R16, R17
    section = opts.section, -- R18
    output_dir = output_dir_for(cfg, vim.fn.fnamemodify(name, ':p:h')), -- OD1
    provides = provides_for(find_target(cfg, target_id), vim.fn.fnamemodify(name, ':p:h')),
  }
end

-- 5b: from the buffer to the command ready to run (without running it).
---@param buf integer
---@param target_id string
---@param opts? { mode?: string, toggles?: table<string, boolean>, config?: pd.Config, log?: string, range?: integer[], section?: string }
---@return pd.Command|nil
---@return string|nil err
function M._command_for(buf, target_id, opts)
  opts = opts or {}
  local cfg, cfg_err = opts.config, nil
  if not cfg then
    cfg, cfg_err = get_config()
    if not cfg then
      return nil, cfg_err
    end
  end

  local req, err = M._request_for(buf, target_id,
    { mode = opts.mode, toggles = opts.toggles, config = cfg, log = opts.log, range = opts.range,
      section = opts.section })
  if not req then
    return nil, err
  end

  local built, build_err = require('pandoc_dispatch.argv').build(req, cfg.targets, cfg.toggles)
  if not built then
    return nil, build_err
  end

  -- A copy: do not modify what build returned (today they are new tables,
  -- but that is none of init.lua's business).
  local cmd = vim.deepcopy(built.cmd)
  cmd[1] = cfg.cmd

  return { cmd = cmd, cwd = built.cwd, output = built.output }
end

-- O6: the menu's 'x'. The menu is already closed and the current buffer is
-- the document: M.run finds it just as with a target of the catalog.
---@param cfg pd.Config
---@param toggles table<string, boolean>
---@param range? integer[] Z9: the menu's range, if it has one
local function pick_other_format(cfg, toggles, range, section)
  local set, err = M.output_formats(cfg.cmd)
  if not set then
    notify(err, vim.log.levels.ERROR)
    return
  end
  local names = vim.tbl_keys(set)
  table.sort(names)
  vim.ui.select(names, { prompt = 'Output format' }, function(format)
    if not format then
      return -- cancelled
    end
    M.run('x:' .. format, {
      target = require('pandoc_dispatch.formats').target_for(format),
      toggles = toggles,
      range = range,
      section = section, -- Z24
    })
  end)
end


-- Z21, Z22: the section of buf, by its id or around line lnum. Only for a
-- buffer read as markdown.
---@param buf integer
---@param cfg pd.Config
---@param sec_id? string
---@param lnum? integer
---@return pd.Section|nil
---@return string|nil err
local function find_section(buf, cfg, sec_id, lnum)
  local filetype = vim.bo[buf].filetype
  local reader = cfg.readers[filetype]
  if type(reader) ~= 'string' then
    return nil, ('sections need markdown (no reader for filetype "%s")'):format(filetype)
  elseif not reader:match('^markdown') then
    return nil, ('sections need markdown (this buffer is read as %s)'):format(reader)
  end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local sections = require('pandoc_dispatch.sections')
  if sec_id then
    return sections.find_by_id(lines, sec_id)
  end
  return sections.find(lines, assert(lnum, 'find_section: sec_id or lnum'))
end

-- Public API

-- 4.5: opens the menu and dispatches its actions. ui closes the menu BEFORE
-- calling on_action: M.run finds the document as the current buffer.
-- v0.2: opts.range = { first, last } exports only those lines (Z7–Z10).
---@param opts? { range?: integer[], section?: string }
function M.open(opts)
  opts = opts or {}
  local range = opts.range
  local cfg, cfg_err = get_config()
  if not cfg then
    notify(cfg_err, vim.log.levels.ERROR)
    return
  end
  local sec -- Z22: the section must exist before the menu opens
  if opts.section then
    local err
    sec, err = find_section(vim.api.nvim_get_current_buf(), cfg, opts.section)
    if not sec then
      notify(err, vim.log.levels.ERROR)
      return
    end
  end
  local section = sec and sec.id
  local argv_applies = require('pandoc_dispatch.argv').applies
  -- F3: the directory, NOW. While the menu is open the current buffer is
  -- the float, which has no file.
  local dir = vim.fn.expand('%:p:h')
  require('pandoc_dispatch.ui').open({
    catalog = { targets = cfg.targets, toggles = cfg.toggles },
    -- F3: what the target's profile enables is greyed out, like what does not apply.
    applies = function(toggle, writer, target)
      return argv_applies(toggle, writer) and not provides_for(target, dir)[toggle.id]
    end,
    -- S2: the menu opens with the toggles of the last export.
    -- ui (fsm.initial) makes its own copy: what is saved does not change.
    toggles = (last[vim.api.nvim_get_current_buf()] or {}).toggles or {},
    -- Z8: the range is shown in the title; the screens do not change.
    title = sec and (' pandoc · § %s '):format(sec.title) -- Z23
      or range and (' pandoc · lines %d–%d '):format(range[1], range[2]) or nil,
    on_action = function(action)
      if action.kind == 'run' then
        M.run(action.target, { mode = action.mode, toggles = action.toggles, range = range, section = section }) -- Z9, Z24
      elseif action.kind == 'other' then
        pick_other_format(cfg, action.toggles or {}, range, section)
      elseif action.kind == 'repeat' then
        M.repeat_last() -- through M: it can be replaced (tests). Z10: its own range
      end
    end,
  })
end
-- Running exports: buf → job handle. One per buffer.
-- M._running is the SAME table, exposed for the tests (and for cancel).
local running = {}
M._running = running

-- v0.3, T1–T3: watched buffers: buf → { target, mode, target_def, pending }.
-- pending (T6): a write came while that buffer's export was running.
---@type table<integer, { target: string, mode?: string, target_def?: pd.Target, section?: string, pending: boolean }>
local watched = {}

-- P3: output path → pid of the viewer started for it. Exposed for the tests.
local viewers = {}
M._viewers = viewers

-- 5d: progress message (:help progress-message). One id per buffer: the
-- end updates the same message that 'running' created.
---@param buf integer
---@param target_id string
---@param status 'running'|'success'|'failed'
---@param text string
local function progress(buf, target_id, status, text)
  vim.api.nvim_echo({ { target_id .. ': ' .. text } }, status ~= 'running', {
    kind = 'progress',
    id = 'pandoc_dispatch.' .. buf, -- prefixed: the id space is global
    status = status,
    title = 'pandoc',
    source = 'pandoc_dispatch', -- required with kind='progress'; the Progress autocommand filters on it
  })
end

local QF_PREFIX = 'pandoc: '

-- 5e: writes items to the quickfix list without clobbering foreign lists
-- (:grep, LSP…). Our list (title 'pandoc: …') is replaced; if the current
-- one is someone else's, a new one is created and theirs stays below (:colder).
---@param target_id string
---@param items table[]
local function set_qf(target_id, items)
  local current = vim.fn.getqflist({ title = 0 }).title
  local ours = current:sub(1, #QF_PREFIX) == QF_PREFIX
  if #items == 0 and not ours then
    return -- clean success: nothing to say in a list that is not ours
  end
  vim.fn.setqflist({}, ours and 'r' or ' ', { title = QF_PREFIX .. target_id, items = items })
end

-- 4.6: pandoc's stdout to a buffer 'pandoc://<target>/<document>'.
-- A fixed name: exporting again finds the same buffer (B6).
---@param target_id string
---@param input string path of the document
---@param stdout string
---@param targets pd.Target[] the configured ones (user targets included)
---@return integer out the output buffer
local function show_output(target_id, input, stdout, targets)
  local name = ('pandoc://%s/%s'):format(target_id, input)
  local out = vim.fn.bufnr(name) -- -1 if it does not exist
  if out == -1 then
    -- listed, scratch: buftype=nofile, bufhidden=hide, noswapfile (B3), and
    -- never left modified (B4).
    out = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_buf_set_name(out, name)
    for _, target in ipairs(targets) do
      if target.id == target_id then
        -- 'x.gfm.md' → markdown: the extension already gives the filetype.
        vim.bo[out].filetype = vim.filetype.match({ filename = 'x.' .. target.ext }) or ''
      end
    end
  end

  local lines = vim.split(stdout, '\n', { plain = true })
  if lines[#lines] == '' then
    lines[#lines] = nil -- the last '\n' is not one more line
  end
  vim.api.nvim_buf_set_lines(out, 0, -1, false, lines) -- 0, -1: replace everything

  if #vim.fn.win_findbuf(out) == 0 then
    -- false: do not enter the window; win = -1: split the whole screen.
    vim.api.nvim_open_win(out, false, { split = 'right', win = -1 })
  end
  return out
end

-- 6.1 (G2): reads pandoc's JSON log and deletes it. nil if it does not exist
-- or is not JSON: without a log only positions are lost, never the export.
---@param path string
---@return table[]|nil
local function take_log(path)
  local f = io.open(path, 'rb')
  if not f then
    return nil -- e.g. malformed YAML or an invalid option: pandoc does not write it
  end
  local text = f:read('*a')
  f:close()
  os.remove(path)
  local ok, log = pcall(vim.json.decode, text)
  return ok and type(log) == 'table' and log or nil
end

-- Q1: one namespace for every buffer; the same id on every call.
local NS = vim.api.nvim_create_namespace('pandoc_dispatch')
local SEVERITY = { E = vim.diagnostic.severity.ERROR, W = vim.diagnostic.severity.WARN }

-- Q1–Q5: the E and W items with a position in the document, also as
-- vim.diagnostic. Replaces what the previous export left, so an empty
-- list (or diagnostics = false) clears it.
---@param buf integer
---@param input string absolute path of the document
---@param items table[] the quickfix items (1-based lnum and col)
---@param enabled boolean
local function publish_diagnostics(buf, input, items, enabled)
  if not vim.api.nvim_buf_is_valid(buf) then
    return -- Q5: deleted while pandoc ran
  end
  local doc = vim.fs.normalize(input)
  local diags = {}
  for _, it in ipairs(enabled and items or {}) do
    -- Q2: not context, not without line, not another file (an include…).
    if SEVERITY[it.type] and it.lnum and it.filename and vim.fs.normalize(it.filename) == doc then
      diags[#diags + 1] = {
        lnum = it.lnum - 1, -- vim.diagnostic is 0-based
        col = it.col and it.col - 1 or 0,
        severity = SEVERITY[it.type],
        message = it.text,
        source = 'pandoc',
      }
    end
  end
  vim.diagnostic.set(NS, buf, diags)
end

-- Opens a successful result (I23, I24, P1–P5). With a viewer in the target,
-- starts it unless the one started for this output is still alive: viewers
-- reload the file themselves. Without one, vim.ui.open.
---@param target_id string
---@param output string absolute path
---@param cfg pd.Config
local function open_result(target_id, output, cfg)
  local viewer
  for _, tg in ipairs(cfg.targets) do
    if tg.id == target_id then
      viewer = tg.viewer -- nil for 'x:…' targets and for most catalog ones
    end
  end

  if not viewer then
    -- vim.ui.open does not show its errors: it returns them.
    local _, err = vim.ui.open(output)
    if err then
      notify(('could not open %s: %s'):format(output, err), vim.log.levels.WARN)
    end
    return
  end

  local pid = viewers[output]
  if pid and vim.uv.kill(pid, 0) == 0 then
    return -- P3: still open
  end
  -- P2: no shell; gsub with a function so a '%' in the path stays literal.
  local argv = vim.tbl_map(function(arg)
    return (arg:gsub('{output}', function() return output end))
  end, viewer)
  -- vim.system throws if the command cannot start (ENOENT…).
  local ok, obj = pcall(vim.system, argv, { detach = true }) -- P4: outlives Neovim
  if ok then
    viewers[output] = obj.pid
  else
    notify(('could not start the viewer %s: %s'):format(viewer[1], obj), vim.log.levels.WARN)
  end
end

-- Z4: what the progress messages call the export.
---@param target_id string
---@param sel? pd.Selection
---@return string
local function label_for(target_id, sel, sec)
  if sec then
    return ('%s (§ %s)'):format(target_id, sec.title) -- Z23
  end
  return sel and ('%s (lines %d–%d)'):format(target_id, sel.first, sel.last) or target_id
end

-- End of an export: progress, quickfix list and opening the result.
---@param buf integer
---@param target_id string
---@param c pd.Command
---@param res vim.SystemCompleted
---@param input string path of the document, captured at start
---@param open boolean open the result on success (M.run decides)
---@param cfg pd.Config the one in force when it started
---@param log_path string the --log= of this export
---@param sel? pd.Selection the range, if any
---@param watch? boolean started by the watch (T5, T7, T10)
---@param sec? pd.Section the section, if any (Z23, Z27)
local function finish(buf, target_id, c, res, input, open, cfg, log_path, sel, watch, sec)
  local d = require('pandoc_dispatch.diagnose').parse(res, take_log(log_path))

  -- N1–N4: User PandocDispatchDone, on every ending, as the LAST step (N2),
  -- so a handler sees the quickfix list and the output buffer already done.
  -- output and output_buf are filled below, only on success.
  local data = {
    buf = buf, input = input, target = target_id, mode = c.output and 'file' or 'buffer',
    ok = d.ok, cancelled = d.cancelled, summary = d.summary,
    range = sel and { sel.first, sel.last } or nil, -- Z4
    watch = watch or nil, -- T10
    section = sec and sec.id, -- Z27
  }
  local function done()
    -- N6: no pcall. Neovim catches and reports a failing handler itself,
    -- and nothing of the export is left to do at this point.
    vim.api.nvim_exec_autocmds('User', { pattern = 'PandocDispatchDone', data = data })
  end

  -- Cancelled is 'failed' too: 'cancel' is a REQUEST to cancel, not an end.
  progress(buf, label_for(target_id, sel, sec), d.ok and 'success' or 'failed', d.summary)

  if d.cancelled then
    return done() -- the user asked for it: no quickfix, nothing to open
  end

  -- E and W point at the document; context, without a file, shows as a
  -- continuation ('|| text') and cannot be jumped to.
  local items = {}
  for _, item in ipairs(d.items) do
    local source, lnum = item.source, item.lnum
    if sel and source == '' then
      -- Z3: '' is stdin, that is, the selection: back to the document.
      source = nil
      lnum = lnum and require('pandoc_dispatch.selection').map(sel, lnum)
    end
    items[#items + 1] = {
      -- G3: source is relative to the directory where pandoc ran.
      filename = source and vim.fs.joinpath(c.cwd, source)
        or ((item.type == 'E' or item.type == 'W') and input or nil), -- X6: neither context nor actions
      lnum = lnum,
      col = item.col,
      type = item.type,
      text = item.text,
    }
  end
  set_qf(target_id, items)
  publish_diagnostics(buf, input, items, cfg.diagnostics) -- Q6: before the event

  if d.ok and c.output == nil then -- buffer mode (B2)
    -- Z5: the range in the name, apart from the whole document's buffer.
    local shown = sec and ('%s#%s'):format(input, sec.id) -- Z23: stable when lines move
      or sel and ('%s:%d-%d'):format(input, sel.first, sel.last) or input
    data.output_buf = show_output(target_id, shown, res.stdout or '', cfg.targets)
  end

  if not d.ok then
    if not watch then -- T7
      vim.cmd('copen')
      vim.cmd('wincmd p') -- copen moves the cursor; put it back where it was
    end
    return done()
  end

  data.output = c.output -- N4: a file only on success (an old one may be there)
  -- T5: a watched export opens only through a viewer.
  if c.output and open and (not watch or (find_target(cfg, target_id) or {}).viewer) then
    open_result(target_id, c.output, cfg)
  end
  done() -- P6: after the viewer
end

-- 5c: exports the current buffer to target_id in the background.
-- 4.5: opts = { mode = 'file'|'open'|'buffer', toggles } (see I29–I33).
-- v0.2: opts.range = { first, last } exports only those lines (Z1–Z6).
-- v0.3: opts.watch, an export started by a write of a watched buffer.
---@param target_id string
---@param opts? { mode?: string, toggles?: table<string, boolean>, target?: pd.Target, range?: integer[], watch?: boolean, section?: string }
function M.run(target_id, opts)
  opts = opts or {}
  -- Fixed here: when pandoc ends, the user may be in another buffer.
  local buf = vim.api.nvim_get_current_buf()
  -- Also now: if the buffer is closed while pandoc works, the name would be gone.
  local input = vim.api.nvim_buf_get_name(buf)

  local cfg, cfg_err = get_config()
  if not cfg then
    notify(cfg_err, vim.log.levels.ERROR)
    return
  end
  -- O5: a synthesised target (the menu's 'x') is valid only for this
  -- export. Copies: the configured list does not change.
  if opts.target then
    cfg = vim.tbl_extend('force', {}, cfg)
    cfg.targets = vim.list_extend(vim.list_slice(cfg.targets), { opts.target })
  end

  if running[buf] then
    notify('an export is already running in this buffer (:PandocDispatch cancel)',
      vim.log.levels.WARN)
    return
  end

  -- 4.5: the menu's mode → argv mode + open when done?
  -- 'open' is not a pandoc mode: it is 'file' plus a step in finish.
  local open
  if opts.mode == nil then
    open = cfg.open -- :PandocDispatch run html → the default value
  elseif opts.mode == 'file' then
    open = false
  elseif opts.mode == 'open' then
    open = true
  elseif opts.mode == 'buffer' then
    open = false -- no file to open: the result goes to a buffer
  else
    notify(('unknown mode: %s'):format(tostring(opts.mode)), vim.log.levels.ERROR)
    return
  end

  -- Z22: a section is the range of its heading NOW.
  local sec, range = nil, opts.range
  if opts.section then
    local sec_err
    sec, sec_err = find_section(buf, cfg, opts.section)
    if not sec then
      notify(sec_err, vim.log.levels.ERROR)
      return
    end
    range = { sec.first, sec.last }
  end

  -- S3: without explicit toggles, those of the buffer's last export.
  local toggles = opts.toggles or (last[buf] or {}).toggles or {}

  local argv_mode = opts.mode == 'buffer' and 'buffer' or 'file'
  -- G1: a new log per export (two at once in different buffers).
  local log_path = vim.fn.tempname() .. '.json'
  local c, err = M._command_for(buf, target_id,
    { mode = argv_mode, toggles = toggles, config = cfg, log = log_path, range = range,
      section = sec and sec.id })
  if not c then
    notify(err, vim.log.levels.ERROR)
    return
  end

  -- OD2: the output directory, before pandoc needs it.
  if c.output and cfg.output_dir then
    local out_dir = assert(vim.fs.dirname(c.output))
    local ok, mk_err = pcall(vim.fn.mkdir, out_dir, 'p')
    if not ok or vim.fn.isdirectory(out_dir) == 0 then
      notify(('cannot create the output directory %s: %s'):format(out_dir,
        ok and 'not a directory' or tostring(mk_err)), vim.log.levels.ERROR)
      return
    end
  end

  -- Z2: the lines come from the buffer AFTER _command_for, which saved it
  -- (I5): what pandoc reads is what is on disk.
  local sel, stdin
  if range then
    local sel_err
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    -- Z29: the notes and link references it uses, in markdown.
    local reader = cfg.readers[vim.bo[buf].filetype]
    local extra, blank
    if type(reader) == 'string' and reader:match('^markdown') then
      local sections = require('pandoc_dispatch.sections')
      extra = sections.needed(lines, range[1], range[2])
      blank = sections.unused(lines, range[1], range[2]) -- Y7
    end
    sel, sel_err = require('pandoc_dispatch.selection').slice(lines, range[1], range[2], extra, blank)
    if not sel then
      notify(sel_err, vim.log.levels.ERROR)
      return
    end
    stdin = table.concat(sel.lines, '\n') .. '\n'
  end

  local handle, job_err = require('pandoc_dispatch.job').run(
    c.cmd,
    { cwd = c.cwd, timeout = cfg.timeout, stdin = stdin },
    function(res)
      running[buf] = nil -- ALWAYS and first: success, failure, timeout or cancelled
      finish(buf, target_id, c, res, input, open, cfg, log_path, sel, opts.watch, sec)
      local w = watched[buf]
      if w and w.pending then -- T6
        w.pending = false
        M._export_watched(buf)
      end
    end
  )
  if not handle then
    -- job_err has the technical detail (ENOENT…); the user needs to know what to do.
    notify(('pandoc not found: %s (see :checkhealth pandoc_dispatch)'):format(c.cmd[1]),
      vim.log.levels.ERROR)
    vim.api.nvim_echo({ { job_err or '' } }, true, {}) -- detail in :messages
    return
  end

  running[buf] = handle
  -- S1: only here, once the process has started. opts.mode as is (nil
  -- included): repeating a 'run html' still follows the configured open.
  -- O5: target_def so that repeat_last can synthesise it again.
  last[buf] = {
    target = target_id, mode = opts.mode, toggles = vim.deepcopy(toggles), target_def = opts.target,
    range = sel and { sel.first, sel.last } or nil, -- Z6
    section = sec and sec.id, -- Z25
  }
  -- Only now: if it did not start, a 'running' would stay forever.
  progress(buf, label_for(target_id, sel, sec), 'running', 'exporting…')
end

-- 5.1: repeats the current buffer's last export without opening the menu.
-- (:PandocDispatch repeat, <Plug>(PandocDispatchRepeat) and the menu's '.'.)
function M.repeat_last()
  local l = last[vim.api.nvim_get_current_buf()]
  if not l then
    notify('no previous export in this buffer (:PandocDispatch)', vim.log.levels.INFO)
    return
  end
  -- Z11: the same lines, as they are now.
  -- Z25: a section is found again by its id, not by its old lines.
  M.run(l.target, { mode = l.mode, toggles = l.toggles, target = l.target_def,
    range = not l.section and l.range or nil, section = l.section })
end

-- T4, T6: the export of a watched buffer after a write, or the pending one.
-- In the context of buf: the pending one starts when pandoc ends, and the
-- current buffer may be another one by then. In M: M.run, above, calls it.
---@param buf integer
function M._export_watched(buf)
  local w = watched[buf]
  if not w then
    return
  end
  if running[buf] then
    w.pending = true
    return
  end
  vim.api.nvim_buf_call(buf, function()
    M.run(w.target, { mode = w.mode, target = w.target_def, watch = true, section = w.section }) -- Z26
  end)
end

-- T3: forgets buf and deletes its autocommands (buf may be gone already).
---@param buf integer
local function stop(buf)
  watched[buf] = nil
  local ok, aus = pcall(vim.api.nvim_get_autocmds, { group = 'pandoc_dispatch_watch', buffer = buf })
  if ok then
    for _, au in ipairs(aus) do
      vim.api.nvim_del_autocmd(au.id)
    end
  end
end

-- T1, T2: export buf on every write. Without target_id, as its last
-- export; with it, to that target. Calling it again changes the target.
---@param buf? integer 0 or nil: the current buffer
---@param target_id? string
function M.watch(buf, target_id)
  if buf == nil or buf == 0 then
    buf = vim.api.nvim_get_current_buf()
  end
  if vim.api.nvim_buf_get_name(buf) == '' or vim.bo[buf].buftype ~= '' then
    notify('cannot watch a buffer that is not a file', vim.log.levels.ERROR)
    return
  end
  local spec
  if target_id then
    local cfg, err = get_config()
    if not cfg then
      notify(err, vim.log.levels.ERROR)
      return
    end
    if not find_target(cfg, target_id) then
      notify(('unknown target: %s'):format(target_id), vim.log.levels.ERROR)
      return
    end
    spec = { target = target_id }
  else
    local l = last[buf]
    if not l then
      notify('nothing to watch: export once or give a target (:PandocDispatch watch {target})',
        vim.log.levels.WARN)
      return
    end
    if l.range and not l.section then -- Z26: a section is found again on every write
      notify('watch exports the whole document: give a target (:PandocDispatch watch {target})',
        vim.log.levels.WARN)
      return
    end
    spec = { target = l.target, mode = l.mode, target_def = l.target_def, section = l.section }
  end
  -- Once per buffer: watching again changes the spec, not the autocommands.
  if not watched[buf] then
    local group = vim.api.nvim_create_augroup('pandoc_dispatch_watch', { clear = false })
    vim.api.nvim_create_autocmd('BufWritePost', {
      group = group, buffer = buf,
      callback = function()
        if not saving[buf] then -- T9: not the write of a run
          M._export_watched(buf)
        end
      end,
    })
    vim.api.nvim_create_autocmd({ 'BufDelete', 'BufWipeout' }, {
      group = group, buffer = buf, callback = function() stop(buf) end,
    })
  end
  spec.pending = false
  watched[buf] = spec
  notify(('watching: %s'):format(spec.target), vim.log.levels.INFO)
end

-- T3: stop exporting buf on write.
---@param buf? integer 0 or nil: the current buffer
function M.unwatch(buf)
  if buf == nil or buf == 0 then
    buf = vim.api.nvim_get_current_buf()
  end
  stop(buf)
  notify('stopped watching', vim.log.levels.INFO)
end

-- T3: the target buf is watched with, or nil. For a statusline.
---@param buf integer
---@return string|nil
function M.watching(buf)
  local w = watched[buf]
  return w and w.target
end

-- Z20: the section at the cursor: to target_id, or the menu without it.
---@param target_id? string
function M.section(target_id)
  local cfg, cfg_err = get_config()
  if not cfg then
    notify(cfg_err, vim.log.levels.ERROR)
    return
  end
  local sec, err = find_section(vim.api.nvim_get_current_buf(), cfg, nil, vim.api.nvim_win_get_cursor(0)[1])
  if not sec then
    notify(err, vim.log.levels.ERROR) -- Z21
    return
  end
  if target_id then
    M.run(target_id, { section = sec.id })
  else
    M.open({ section = sec.id })
  end
end

-- 5f: cancels the current buffer's export.
-- It only sends the signal: job delivers signal = 15, diagnose marks it as
-- cancelled and finish acts accordingly.
function M.cancel()
  local buf = vim.api.nvim_get_current_buf()
  local handle = running[buf]
  if not handle then
    notify('no export running in this buffer', vim.log.levels.INFO)
    return
  end
  -- 15 (SIGTERM), not 9: pandoc can clean up its temporaries (LaTeX).
  -- running[buf] is NOT touched: only on_done frees it. If it were freed
  -- here, an immediate run would start another process and the late
  -- on_done of this one would delete the new handle.
  handle:kill(15)
end

-- Dispatch table
local subcommands = {
  menu = function(_, range) M.open({ range = range }) end, -- Z7
  ['repeat'] = function(_) M.repeat_last() end, -- 'repeat' is a reserved word in Lua
  cancel = function(_) M.cancel() end,
  run = function(args, range) M.run(args[1], { range = range }) end,
  section = function(args) M.section(args[1]) end, -- Z20
  watch = function(args) -- T10
    local buf = vim.api.nvim_get_current_buf()
    if args[1] then
      M.watch(buf, args[1])
    elseif watched[buf] then
      M.unwatch(buf)
    else
      M.watch(buf)
    end
  end,
}

function M.subcommand_names()
  local names = vim.tbl_keys(subcommands)
  table.sort(names)
  return names
end

---@param fargs string[]
---@param range? integer[] { line1, line2 } when the command was given a range
function M.command(fargs, range)
  local name = fargs[1] or 'menu'
  local handler = subcommands[name]
  if not handler then
    vim.notify(('pandoc-dispatch: unknown subcommand "%s"'):format(name), vim.log.levels.ERROR)
    return
  end
  -- Z1: run and menu take a range; repeat has its own, cancel needs none.
  if range and name == 'repeat' then
    notify('repeat uses the range of the last export', vim.log.levels.WARN)
    return
  elseif range and name == 'cancel' then
    notify('cancel takes no range', vim.log.levels.WARN)
    return
  elseif range and name == 'section' then -- Z28
    notify('section takes no range', vim.log.levels.WARN)
    return
  elseif range and name == 'watch' then -- T8
    notify('watch exports the whole document', vim.log.levels.WARN)
    return
  end
  handler(vim.list_slice(fargs, 2), range)
end

return M
