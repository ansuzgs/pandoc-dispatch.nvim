-- tests/unit/test_config.lua — specification of config.lua
--
-- Rules C1–C11 and L1–L9 are in the header of lua/pandoc_dispatch/config.lua.
-- config uses vim (validate, deepcopy, vim.g): it is loaded with require.

local config = require('pandoc_dispatch.config')
local catalog = require('pandoc_dispatch.targets')

local function ids(list)
  local out = {}
  for i, item in ipairs(list or {}) do
    out[i] = item.id
  end
  return out
end

---@return any
local function by_id(list, id)
  for _, item in ipairs(list or {}) do
    if item.id == id then
      return item
    end
  end
  return nil
end

-- resolve without throwing: the contract is to return nil, err.
---@return any cfg
---@return string|nil err
local function resolve(t, user)
  local ok, cfg, err = pcall(config.resolve, user)
  t.ok(ok, 'resolve must not throw: ' .. tostring(cfg))
  return cfg, err
end

local EPUB = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub', binary = true, implicit_standalone = true }

local suite = {}

-- C1 ---------------------------------------------------------------------------
suite.test_01_no_configuration_means_the_defaults = function(t)
  local cfg = resolve(t, nil)
  t.eq(cfg, {
    cmd = 'pandoc',
    pdf_engine = 'xelatex',
    timeout = 120000,
    open = true,
    diagnostics = true,
    readers = catalog.readers,
    targets = catalog.targets,
    toggles = catalog.toggles,
  })
  t.eq(config.defaults, cfg, 'defaults must be the same')

  cfg.targets[1].key = 'z'
  cfg.readers.markdown = 'other'
  t.eq({ config.defaults.targets[1].key, config.defaults.readers.markdown }, { 'h', 'markdown' },
    'resolve must return a COPY of defaults')
end

-- C2 ---------------------------------------------------------------------------
suite.test_02_simple_values_are_replaced = function(t)
  local cfg = resolve(t, { cmd = '/opt/pandoc', pdf_engine = 'lualatex', timeout = 5, open = false })
  t.eq({ cfg.cmd, cfg.pdf_engine, cfg.timeout, cfg.open }, { '/opt/pandoc', 'lualatex', 5, false })
  t.eq(cfg.targets, catalog.targets, 'what is not given stays as in defaults')
end

suite.test_02b_diagnostics = function(t)
  t.eq(resolve(t, nil).diagnostics, true, 'on by default')
  t.eq(resolve(t, { diagnostics = false }).diagnostics, false)
  local cfg, err = config.resolve({ diagnostics = 'no' })
  t.eq(cfg, nil)
  t.ok(type(err) == 'string' and err:find('diagnostics', 1, true), tostring(err))
end

-- C3 ---------------------------------------------------------------------------
suite.test_03_readers_merge_and_false_removes = function(t)
  local cfg = resolve(t, { readers = { quarto = 'markdown', org = false, tex = 'context' } })
  t.eq(cfg.readers, { markdown = 'markdown', rst = 'rst', tex = 'context', quarto = 'markdown' })
end

-- C4 ---------------------------------------------------------------------------
suite.test_04_changing_a_field_keeps_the_rest_and_the_place = function(t)
  local cfg = resolve(t, { targets = { html = { key = 'w' } } })
  local expected = vim.deepcopy(catalog.targets)
  expected[1].key = 'w'
  t.eq(cfg.targets, expected)
end

suite.test_05_new_ones_at_the_end_sorted_by_id = function(t)
  -- Several ids: with two, pairs might return them sorted by chance.
  local targets = { epub = EPUB }
  for i, id in ipairs({ 'zz', 'odt', 'beamer', 'rtf', 'asciidoc', 'man', 'texto' }) do
    targets[id] = vim.tbl_extend('force', EPUB, { key = tostring(i), label = id })
  end
  local cfg = resolve(t, { targets = targets })
  t.eq(ids(cfg.targets),
    { 'html', 'pdf', 'docx', 'md', 'latex', 'asciidoc', 'beamer', 'epub', 'man', 'odt', 'rtf', 'texto', 'zz' })
  t.eq(by_id(cfg.targets, 'epub'), vim.tbl_extend('force', EPUB, { id = 'epub' }),
    'the new one gets its id = the key of the map')
end

suite.test_06_false_removes = function(t)
  local cfg = resolve(t, { targets = { docx = false } })
  t.eq(ids(cfg.targets), { 'html', 'pdf', 'md', 'latex' })
end

suite.test_07_toggles_same_rules = function(t)
  local cfg = resolve(t, {
    toggles = {
      citeproc = { key = 'b' },
      standalone = false,
      lof = { key = 'l', label = 'List of figures', flag = '--list-of-figures', applies_to = { 'pdf' } },
    },
  })
  t.eq(ids(cfg.toggles), { 'toc', 'number_sections', 'citeproc', 'embed_resources', 'lof' })
  t.eq(by_id(cfg.toggles, 'citeproc').key, 'b')
  t.eq(by_id(cfg.toggles, 'citeproc').flag, '--citeproc', 'the other fields are kept')
end

-- C5, C6 -------------------------------------------------------------------------
suite.test_08_invalid_ones_name_the_path = function(t)
  local no_writer = vim.deepcopy(EPUB)
  no_writer.writer = nil
  local cases = {
    { 'x', 'pandoc_dispatch' },
    { { cmd = 1 }, 'cmd' },
    { { pdf_engine = false }, 'pdf_engine' },
    { { timeout = 'mucho' }, 'timeout' },
    { { open = 'yes' }, 'open' },
    { { readers = 'x' }, 'readers' },
    { { readers = { quarto = 1 } }, 'readers.quarto' },
    { { targets = 'x' }, 'targets' },
    { { targets = { html = true } }, 'targets.html' },
    { { targets = { html = { key = 1 } } }, 'targets.html.key' },
    { { targets = { html = { key = 'ab' } } }, 'targets.html.key' },
    { { targets = { html = { binary = 'no' } } }, 'targets.html.binary' },
    { { targets = { epub = no_writer } }, 'targets.epub.writer' }, -- new and incomplete
    { { toggles = { toc = { flag = 2 } } }, 'toggles.toc.flag' },
    { { toggles = { toc = { applies_to = 'html' } } }, 'toggles.toc.applies_to' },
    { { toggles = { toc = { applies_to = { 1 } } } }, 'toggles.toc.applies_to' },
    { { toggles = { x = { key = 'x', label = 'X' } } }, 'toggles.x.flag' },
  }
  for _, case in ipairs(cases) do
    local user, path = case[1], case[2]
    local cfg, err = resolve(t, user)
    t.eq(cfg, nil, 'should have been invalid: ' .. vim.inspect(user))
    t.ok(type(err) == 'string' and err:find(path, 1, true),
      ('the error of %s should name "%s"; it was: %s'):format(vim.inspect(user), path, tostring(err)))
  end
end

-- C1 ---------------------------------------------------------------------------
suite.test_09_does_not_modify_the_user_table = function(t)
  local user = { targets = { epub = vim.deepcopy(EPUB), html = { key = 'w' } }, readers = { org = false } }
  local before = vim.deepcopy(user)
  resolve(t, user)
  t.eq(user, before)
end

-- M.get --------------------------------------------------------------------------
suite.test_10_get_reads_vim_g = function(t)
  local saved = vim.g.pandoc_dispatch
  vim.g.pandoc_dispatch = { pdf_engine = 'tectonic', targets = { pdf = { key = 'P' } } }
  local ok, cfg = pcall(config.get) ---@type boolean, any
  vim.g.pandoc_dispatch = saved

  t.ok(ok, tostring(cfg))
  t.eq({ cfg.pdf_engine, by_id(cfg.targets, 'pdf').key }, { 'tectonic', 'P' })
end

-- C7 ---------------------------------------------------------------------------
suite.test_11_unknown_keys_are_ignored = function(t)
  local cfg, err = resolve(t, { pdf_engin = 'lualatex', targets = { html = { kye = 'w' } } })
  t.eq(err, nil)
  t.eq({ cfg.pdf_engine, cfg.targets[1].key }, { 'xelatex', 'h' })
end

-- lint (5.3) ----------------------------------------------------------------------

-- A complete new target with that key.
local function target(key)
  return { key = key, label = 'X', writer = 'html', ext = 'x.html', binary = false, implicit_standalone = false }
end

local function lint(t, user)
  local ok, out = pcall(config.lint, user)
  t.ok(ok, 'lint must not throw: ' .. tostring(out))
  return out
end

local function levels(entries)
  local out = {}
  for i, e in ipairs(entries or {}) do
    out[i] = e.level
  end
  return out
end

local function has(msg, ...)
  for _, part in ipairs({ ... }) do
    if not (type(msg) == 'string' and msg:find(part, 1, true)) then
      return false
    end
  end
  return true
end

-- L8 ---------------------------------------------------------------------------
suite.test_12_lint_without_configuration = function(t)
  t.eq(lint(t, nil), { { level = 'ok', msg = 'valid configuration' } })
end

-- L1 ---------------------------------------------------------------------------
suite.test_13_lint_invalid = function(t)
  local out = lint(t, { timeout = 'mucho', pdf_engin = 'x' })
  t.eq(levels(out), { 'error' }, 'only the error of resolve: ' .. vim.inspect(out))
  t.ok(has(out[1].msg, 'timeout'), out[1].msg)
end

-- L2, L3 -------------------------------------------------------------------------
suite.test_14_lint_unknown_keys_and_fields = function(t)
  local out = lint(t, { pdf_engin = 'lualatex', targets = { html = { kye = 'w', id = 'html' } } })
  t.eq(levels(out), { 'warn', 'warn' }, vim.inspect(out))
  t.ok(has(out[1].msg, 'pdf_engin', 'unknown key', 'pdf_engine'), out[1].msg)
  t.ok(has(out[2].msg, 'targets.html.kye', 'unknown field'), out[2].msg)
end

-- L4 ---------------------------------------------------------------------------
suite.test_15_lint_two_targets_same_key = function(t)
  local out = lint(t, { targets = { web = target('h') } })
  t.eq(levels(out), { 'error' }, vim.inspect(out))
  t.ok(has(out[1].msg, 'targets.html, targets.web', "the same key 'h'"), out[1].msg)
end

-- L5 ---------------------------------------------------------------------------
suite.test_16_lint_two_toggles_same_key = function(t)
  local out = lint(t, { toggles = { citeproc = { key = 't' } } })
  t.eq(levels(out), { 'error' }, vim.inspect(out))
  t.ok(has(out[1].msg, 'toggles.citeproc, toggles.toc', "the same key 't'"), out[1].msg)
end

-- L6 ---------------------------------------------------------------------------
suite.test_17_lint_target_with_reserved_key = function(t)
  local out = lint(t, { targets = {
    a = target('q'), b = target('-'), c = target('.'), d = target('?'), e = target('x'), -- x: 7.3
  } })
  t.eq(levels(out), { 'error', 'error', 'error', 'error', 'error' }, vim.inspect(out))
  for i, id in ipairs({ 'a', 'b', 'c', 'd', 'e' }) do
    t.ok(has(out[i].msg, 'targets.' .. id, 'reserved'), out[i].msg)
  end
end

-- L7 ---------------------------------------------------------------------------
suite.test_18_lint_toggle_with_q = function(t)
  local function toggle(key) return { key = key, label = 'X', flag = '--x' } end
  local out = lint(t, { toggles = { x = toggle('q'), y = toggle('-'), z = toggle('.') } })
  t.eq(levels(out), { 'error' }, 'only q is reserved for toggles: ' .. vim.inspect(out))
  t.ok(has(out[1].msg, 'toggles.x', "'q'", 'reserved'), out[1].msg)
end

-- No false positives -------------------------------------------------------------
suite.test_19_lint_without_false_positives = function(t)
  -- 't' is used by the toc toggle (another screen); 'f' is a mode (only in a group).
  local out = lint(t, { targets = { a = target('t'), b = target('f') } })
  t.eq(out, { { level = 'ok', msg = 'valid configuration' } })
end

suite.test_20_lint_does_not_modify_the_user = function(t)
  local user = { pdf_engin = 'x', targets = { web = target('h'), html = { kye = 'w' } } }
  local before = vim.deepcopy(user)
  lint(t, user)
  t.eq(user, before)
end

-- Order: by msg, whatever the order of detection. 'zz' is a top-level key
-- (checked first) but goes last.
suite.test_21_lint_sorted_by_msg = function(t)
  local out = lint(t, { zz = 1, targets = { web = target('h'), html = { kye = 'w' } } })
  local msgs = {}
  for i, e in ipairs(out or {}) do
    msgs[i] = e.msg
  end
  local sorted = vim.deepcopy(msgs)
  table.sort(sorted)
  t.eq(#msgs, 3, vim.inspect(out))
  t.eq(msgs, sorted, 'entries must come sorted by msg')
end

-- 6.2: standalone is an optional field of targets.
suite.test_22_optional_standalone = function(t)
  local cfg, err = resolve(t, { targets = { html = { standalone = true } } })
  t.eq({ err, cfg and by_id(cfg.targets, 'html').standalone }, { nil, true })
  local bad, bad_err = resolve(t, { targets = { html = { standalone = 'yes' } } })
  t.eq(bad, nil)
  t.ok(has(bad_err, 'targets.html.standalone'), tostring(bad_err))
  t.eq(lint(t, { targets = { html = { standalone = true } } }),
    { { level = 'ok', msg = 'valid configuration' } }, 'standalone is not an unknown field')
end

-- C8 (7.1) -------------------------------------------------------------------------
suite.test_23_optional_defaults = function(t)
  local cfg, err = resolve(t, { targets = { html = { defaults = 'informe' } } })
  t.eq({ err, cfg and by_id(cfg.targets, 'html').defaults }, { nil, 'informe' })
  local bad, bad_err = resolve(t, { targets = { html = { defaults = true } } })
  t.eq(bad, nil)
  t.ok(has(bad_err, 'targets.html.defaults'), tostring(bad_err))
  t.eq(lint(t, { targets = { html = { defaults = 'informe' } } }),
    { { level = 'ok', msg = 'valid configuration' } }, 'defaults is not an unknown field')
end

-- C9 (8.1) ----------------------------------------------------------------------------
suite.test_24_fields = function(t)
  local config = require('pandoc_dispatch.config')
  local f = config.fields()
  t.eq(f, {
    targets = { 'binary', 'defaults', 'ext', 'implicit_standalone', 'key', 'label', 'standalone', 'viewer', 'writer' },
    toggles = { 'applies_to', 'flag', 'key', 'label', 'needs_standalone' },
  })
  f.targets[1] = 'cambiado'
  t.eq(config.fields().targets[1], 'binary', 'a new table every time')
end


-- C10 (v0.2) -------------------------------------------------------------------------
suite.test_25_optional_viewer = function(t)
  local cfg, err = resolve(t, { targets = { pdf = { viewer = { 'zathura', '{output}' } } } })
  t.eq({ err, cfg and by_id(cfg.targets, 'pdf').viewer }, { nil, { 'zathura', '{output}' } })
  t.eq(cfg and by_id(cfg.targets, 'html').viewer, nil, 'no viewer by default')
end

suite.test_26_invalid_viewer = function(t)
  for _, bad in ipairs({ 'zathura {output}', {}, { 'zathura', 3 }, { cmd = 'zathura' } }) do
    local cfg, err = resolve(t, { targets = { pdf = { viewer = bad } } })
    t.eq(cfg, nil, vim.inspect(bad))
    t.ok(has(err, 'targets.pdf.viewer'), vim.inspect(bad) .. ' → ' .. tostring(err))
  end
end

-- L9 (v0.2) --------------------------------------------------------------------------
suite.test_27_lint_viewer_without_output = function(t)
  t.eq(lint(t, { targets = { pdf = { viewer = { 'zathura', '--fork' } } } }), {
    { level = 'warn', msg = 'targets.pdf.viewer: no {output}, the viewer will not know what to open' },
  })
  t.eq(lint(t, { targets = { pdf = { viewer = { 'sioyek', '--new-window={output}' } } } }),
    { { level = 'ok', msg = 'valid configuration' } }, '{output} inside an element counts')
end

-- C11 --------------------------------------------------------------------------
suite.test_28_output_dir = function(t)
  for _, dir in ipairs({ 'build', '/srv/out', '~/exports' }) do
    local cfg, err = resolve(t, { output_dir = dir })
    t.eq({ err, cfg and cfg.output_dir }, { nil, dir })
  end
  local cfg = resolve(t, nil)
  t.eq(cfg and cfg.output_dir, nil, 'no default')
end

suite.test_29_invalid_output_dir = function(t)
  for _, bad in ipairs({ '', 42, { 'build' }, true }) do
    local cfg, err = resolve(t, { output_dir = bad })
    t.eq(cfg, nil, vim.inspect(bad))
    t.ok(has(err, 'output_dir'), vim.inspect(bad) .. ' → ' .. tostring(err))
  end
end

suite.test_30_output_dir_is_a_known_key = function(t)
  t.eq(levels(lint(t, { output_dir = 'build' })), { 'ok' })
end

return suite
