-- tests/unit/test_argv.lua — specification of argv.build()
--
-- Each case is a row of data: request (only what changes with respect to
-- the base) and expected result, or the pattern the error must contain.
-- Rules R1–R19 are in the header of lua/pandoc_dispatch/argv.lua.
--
-- Names carry zero-padded numbers: the runner sorts alphabetically and
-- without zeros test_10 would come before test_2.

local READERS = { markdown = 'markdown', org = 'org', rst = 'rst', tex = 'latex' }

-- Base request: each case copies it and overrides what it needs.
local BASE = {
  path = '/tmp/doc/ejemplo.md',
  filetype = 'markdown',
  target_id = 'html',
  mode = 'file',
  toggles = {},
  pdf_engine = 'xelatex',
  readers = READERS,
}

local function request(overrides)
  local req = {}
  for k, v in pairs(BASE) do
    req[k] = v
  end
  for k, v in pairs(overrides or {}) do
    req[k] = v
  end
  return req
end

-- Test catalog for R9: a target whose extension is the same as the
-- input's. The real catalog does not allow it (test_targets.lua), but
-- build must protect itself anyway: users can define targets (phase 5).
local SAME_EXT_TARGETS = {
  {
    id = 'gfm_md', key = 'g', label = 'GFM a .md',
    writer = 'gfm', ext = 'md',
    binary = false, implicit_standalone = false,
  },
}

local CASES = {
  -- One case per target, no toggles (R2, R4, R5, R8, R9, R10) ---------------
  {
    name = '01_html',
    req = {},
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '02_pdf_has_engine',
    req = { target_id = 'pdf' },
    cmd = { 'pandoc', '--from=markdown', '--to=pdf', '--pdf-engine=xelatex', '--output=ejemplo.pdf', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.pdf',
  },
  {
    name = '03_docx',
    req = { target_id = 'docx' },
    cmd = { 'pandoc', '--from=markdown', '--to=docx', '--output=ejemplo.docx', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.docx',
  },
  {
    name = '04_md_uses_gfm_and_compound_ext',
    req = { target_id = 'md' },
    cmd = { 'pandoc', '--from=markdown', '--to=gfm', '--output=ejemplo.gfm.md', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.gfm.md',
  },

  -- Toggles (R6, R7) ----------------------------------------------------------
  {
    name = '05_toc_in_html_adds_standalone',
    req = { toggles = { toc = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '06_toc_in_pdf_without_standalone',
    req = { target_id = 'pdf', toggles = { toc = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=pdf', '--toc', '--pdf-engine=xelatex', '--output=ejemplo.pdf', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.pdf',
  },
  {
    name = '07_standalone_and_toc_not_duplicated',
    req = { toggles = { standalone = true, toc = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '08_number_sections_does_not_apply_to_gfm',
    req = { target_id = 'md', toggles = { number_sections = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=gfm', '--output=ejemplo.gfm.md', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.gfm.md',
  },
  {
    -- The state is walked in catalog order, not in the state's order.
    name = '09_flags_in_catalog_order',
    req = { toggles = { citeproc = true, number_sections = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--number-sections', '--citeproc', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },

  -- Input format (R4) ---------------------------------------------------------
  {
    name = '10_org_uses_reader_org',
    req = { path = '/tmp/doc/ejemplo.org', filetype = 'org' },
    cmd = { 'pandoc', '--from=org', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.org' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '11_unknown_filetype_without_from',
    req = { path = '/tmp/doc/notas.txt', filetype = 'text' },
    cmd = { 'pandoc', '--to=html', '--output=notas.html', '--', 'notas.txt' },
    cwd = '/tmp/doc', output = '/tmp/doc/notas.html',
  },

  -- Paths (R1, R2, R9) --------------------------------------------------------
  {
    -- Each path with spaces is ONE argv element: there is no shell.
    name = '12_paths_with_spaces',
    req = { path = '/tmp/mis docs/mi informe.md' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=mi informe.html', '--', 'mi informe.md' },
    cwd = '/tmp/mis docs', output = '/tmp/mis docs/mi informe.html',
  },
  {
    name = '13_only_the_last_extension_is_removed',
    req = { path = '/tmp/doc/notas.v2.md' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=notas.v2.html', '--', 'notas.v2.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/notas.v2.html',
  },

  -- Errors (R1, R3, R6, R9) ---------------------------------------------------
  { name = '14_unknown_target', req = { target_id = 'epub' }, err = 'epub' },
  { name = '15_unknown_toggle', req = { toggles = { tco = true } }, err = 'tco' },
  { name = '16_relative_path', req = { path = 'doc/x.md' }, err = 'doc/x%.md' },

  -- Buffer mode (R9) ----------------------------------------------------------
  {
    name = '17_html_to_buffer_without_output',
    req = { mode = 'buffer' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = nil,
  },
  { name = '18_pdf_to_buffer_is_an_error', req = { target_id = 'pdf', mode = 'buffer' }, err = 'pdf' },

  -- Protecting the input (R9) -------------------------------------------------
  {
    name = '19_output_equal_to_input_is_an_error',
    req = { target_id = 'gfm_md' },
    targets = SAME_EXT_TARGETS,
    err = 'overwrite',
  },

  -- State with false values (R6) ----------------------------------------------
  {
    name = '20_toggle_false_is_like_absent',
    req = { toggles = { toc = false } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },

  -- Extra cases of R7 that the design table did not cover ---------------------
  {
    name = '21_standalone_alone',
    req = { toggles = { standalone = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--standalone', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    -- pdf is already standalone: asking for it explicitly adds no flag.
    name = '22_standalone_in_pdf_is_not_emitted',
    req = { target_id = 'pdf', toggles = { standalone = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=pdf', '--pdf-engine=xelatex', '--output=ejemplo.pdf', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.pdf',
  },
  {
    name = '23_number_sections_applies_to_docx',
    req = { target_id = 'docx', toggles = { number_sections = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=docx', '--number-sections', '--output=ejemplo.docx', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.docx',
  },

  -- Edge cases found in review ------------------------------------------------
  -- (27, pdf_engine = nil, is separate: a nil cannot be expressed in req)
  { name = '25_unknown_mode_is_an_error', req = { mode = 'files' }, err = 'files' },
  { name = '26_path_without_file_name', req = { path = '/tmp/doc/' }, err = '/tmp/doc/' },
  {
    -- At the root, output must not end up as '//ejemplo.html'.
    name = '28_file_at_the_root',
    req = { path = '/ejemplo.md' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/', output = '/ejemplo.html',
  },
}

-- Runs a case: either build returns exactly {cmd, cwd, output} and no
-- error, or it returns nil and an error that matches c.err.
local function run_case(t, c)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local targets = c.targets or catalog.targets

  local got, err = argv.build(request(c.req), targets, catalog.toggles)

  if c.err then
    t.eq(got, nil, 'expected an error, not a command')
    t.ok(type(err) == 'string' and err:find(c.err),
      ('the error should contain "%s"; it was: %s'):format(c.err, tostring(err)))
  else
    t.eq(err, nil, 'error inesperado')
    t.eq(got, { cmd = c.cmd, cwd = c.cwd, output = c.output })
  end
end

local suite = {}

for _, c in ipairs(CASES) do
  suite['test_' .. c.name] = function(t)
    run_case(t, c)
  end
end

-- Cross-cutting property: build does not touch its arguments (neither the
-- user's state nor the catalog, which require shares between all modules).
suite.test_24_build_does_not_modify_its_arguments = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ target_id = 'pdf', toggles = { toc = true, citeproc = true } })

  local before = vim.deepcopy({ req = req, targets = catalog.targets, toggles = catalog.toggles })
  argv.build(req, catalog.targets, catalog.toggles)

  t.eq({ req = req, targets = catalog.targets, toggles = catalog.toggles }, before)
end

-- request({ pdf_engine = nil }) removes nothing: pairs never sees nil keys.
-- The field has to be deleted by hand after copying the base.
suite.test_27_pdf_without_engine_is_an_error = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ target_id = 'pdf' })
  req.pdf_engine = nil

  local ok, got, err = pcall(argv.build, req, catalog.targets, catalog.toggles)

  t.ok(ok, 'build must not throw but return nil, err: ' .. tostring(got))
  t.eq(got, nil, 'expected an error, not a command')
  t.ok(type(err) == 'string' and err:find('pdf_engine'),
    'the error should contain "pdf_engine"; it was: ' .. tostring(err))
end

-- argv.applies is public: render.lua gets it injected to grey out what
-- does not apply, with the SAME rule build uses (R6).
suite.test_29_applies_is_public = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  t.ok(type(argv.applies) == 'function', 'argv must export M.applies')

  local todos = { id = 'toc', flag = '--toc' }
  local algunos = { id = 'number_sections', flag = '--number-sections', applies_to = { 'html', 'pdf' } }
  t.eq({
    argv.applies(todos, 'gfm'),
    argv.applies(algunos, 'html'),
    argv.applies(algunos, 'gfm'),
  }, { true, true, false })
end

-- R12 ---------------------------------------------------------------------------
suite.test_30_log_right_before_the_separator = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local with = argv.build(request({ log = '/tmp/pd/log.json' }), catalog.targets, catalog.toggles)
  local without = argv.build(request(), catalog.targets, catalog.toggles)

  t.ok(with, 'expected a command')
  local n = #with.cmd
  t.eq({ with.cmd[n - 2], with.cmd[n - 1] }, { '--log=/tmp/pd/log.json', '--' })
  for _, a in ipairs(without.cmd) do
    t.ok(not a:find('^%-%-log'), 'without req.log there is no --log: ' .. table.concat(without.cmd, ' '))
  end
end

-- R13 ---------------------------------------------------------------------------
suite.test_31_standalone_target = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local plain = argv.build(request({ target_id = 'latex' }), catalog.targets, catalog.toggles)
  local both = argv.build(request({ target_id = 'latex', toggles = { standalone = true, toc = true } }),
    catalog.targets, catalog.toggles)

  t.eq(plain and plain.cmd, {
    'pandoc', '--from=markdown', '--to=latex', '--standalone', '--output=ejemplo.latex.tex', '--', 'ejemplo.md',
  })
  t.eq(both and both.cmd, {
    'pandoc', '--from=markdown', '--to=latex', '--standalone', '--toc', '--output=ejemplo.latex.tex', '--', 'ejemplo.md',
  }, '--standalone once even if the toggle asks for it too')
end

-- R14 ---------------------------------------------------------------------------
suite.test_32_defaults_first = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local targets = vim.deepcopy(catalog.targets)
  targets[1].defaults = 'informe' -- html
  local got = argv.build(request({ toggles = { toc = true } }), targets, catalog.toggles)
  local plain = argv.build(request(), catalog.targets, catalog.toggles)

  t.eq(got and got.cmd, {
    'pandoc', '--defaults=informe', '--from=markdown', '--to=html', '--standalone', '--toc',
    '--output=ejemplo.html', '--', 'ejemplo.md',
  })
  for _, a in ipairs(plain.cmd) do
    t.ok(not a:find('^%-%-defaults'), 'without defaults there is no --defaults')
  end
end

-- R15 ---------------------------------------------------------------------------
suite.test_33_provides_removes_the_flag = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ toggles = { citeproc = true, toc = true }, provides = { citeproc = true } })
  local got = argv.build(req, catalog.targets, catalog.toggles)
  t.eq(got and got.cmd, {
    'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--output=ejemplo.html', '--', 'ejemplo.md',
  }, 'the profile enables citeproc: no --citeproc')
end


-- R16, R17 (v0.2) ------------------------------------------------------------------
suite.test_34_range_reads_stdin = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local got = argv.build(request({ range = { 10, 40 } }), catalog.targets, catalog.toggles)
  t.eq(got and { got.cmd, got.cwd, got.output }, {
    { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.L10-40.html' },
    '/tmp/doc', '/tmp/doc/ejemplo.L10-40.html',
  })
end

suite.test_35_range_compound_ext_and_log = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local got = argv.build(request({ target_id = 'md', range = { 3, 3 }, log = '/tmp/l.json' }),
    catalog.targets, catalog.toggles)
  t.eq(got and got.cmd, {
    'pandoc', '--from=markdown', '--to=gfm', '--output=ejemplo.L3-3.gfm.md', '--log=/tmp/l.json',
  })
end

suite.test_36_range_to_buffer = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local got = argv.build(request({ mode = 'buffer', range = { 1, 5 } }), catalog.targets, catalog.toggles)
  t.eq(got and { got.cmd, got.output }, { { 'pandoc', '--from=markdown', '--to=html' }, nil })
end

suite.test_37_range_does_not_change_the_request = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ range = { 2, 4 } })
  argv.build(req, catalog.targets, catalog.toggles)
  t.eq(req.range, { 2, 4 })
end


-- R18 --------------------------------------------------------------------------
suite.test_38_section_names_the_output = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local got = argv.build(request({ range = { 7, 14 }, section = 'introducción' }), catalog.targets, catalog.toggles)
  t.eq(got and { got.cmd, got.output }, {
    { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.introducción.html' },
    '/tmp/doc/ejemplo.introducción.html',
  }, 'the id, not the lines; stdin as with any range')
end

suite.test_39_section_compound_ext_and_buffer = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local md = argv.build(request({ target_id = 'md', range = { 3, 9 }, section = 'v1.2' }),
    catalog.targets, catalog.toggles)
  t.eq(md and md.output, '/tmp/doc/ejemplo.v1.2.gfm.md')
  local buf = argv.build(request({ mode = 'buffer', range = { 3, 9 }, section = 'x' }),
    catalog.targets, catalog.toggles)
  t.eq(buf and { buf.cmd, buf.output }, { { 'pandoc', '--from=markdown', '--to=html' }, nil })
end

-- R19 ---------------------------------------------------------------------------
local function build19(t, overrides, targets)
  local catalog = t.load_pure('pandoc_dispatch.targets')
  return t.load_pure('pandoc_dispatch.argv').build(request(overrides), targets or catalog.targets, catalog.toggles)
end

suite.test_40_output_dir = function(t)
  local got = build19(t, { output_dir = '/tmp/doc/build' })
  t.eq(got and { got.cmd, got.cwd, got.output }, {
    { 'pandoc', '--from=markdown', '--to=html', '--output=/tmp/doc/build/ejemplo.html', '--', 'ejemplo.md' },
    '/tmp/doc', '/tmp/doc/build/ejemplo.html',
  }, 'pandoc still runs next to the document')
  local slash = build19(t, { output_dir = '/srv/out/' })
  t.eq(slash and slash.output, '/srv/out/ejemplo.html', 'trailing slash')
end

suite.test_41_output_dir_with_range_and_section = function(t)
  local range = build19(t, { output_dir = '/out', range = { 3, 9 } })
  t.eq(range and range.output, '/out/ejemplo.L3-9.html')
  local sec = build19(t, { output_dir = '/out', range = { 3, 9 }, section = 'intro', target_id = 'pdf' })
  t.eq(sec and sec.cmd[#sec.cmd], '--output=/out/ejemplo.intro.pdf', 'stdin: the output is the last argument')
end

suite.test_42_output_dir_must_be_absolute = function(t)
  local got, err = build19(t, { output_dir = 'build' })
  t.eq(got, nil)
  t.ok(type(err) == 'string' and err:find('output_dir must be absolute: build', 1, true), tostring(err))
end

suite.test_43_output_dir_and_the_input = function(t)
  -- Another directory: the same name is not the input.
  local other = build19(t, { target_id = 'gfm_md', output_dir = '/tmp/doc/build' }, SAME_EXT_TARGETS)
  t.eq(other and other.output, '/tmp/doc/build/ejemplo.md')
  -- The document's own directory, with or without '/': still the input.
  for _, dir in ipairs({ '/tmp/doc', '/tmp/doc/' }) do
    local got, err = build19(t, { target_id = 'gfm_md', output_dir = dir }, SAME_EXT_TARGETS)
    t.eq(got, nil, dir)
    t.ok(type(err) == 'string' and err:find('overwrite', 1, true), dir .. ' → ' .. tostring(err))
  end
end

suite.test_44_output_dir_in_buffer_mode = function(t)
  local got = build19(t, { mode = 'buffer', output_dir = '/out' })
  t.eq(got and { got.cmd, got.output }, { { 'pandoc', '--from=markdown', '--to=html', '--', 'ejemplo.md' }, nil })
  local rel, err = build19(t, { mode = 'buffer', output_dir = 'build' })
  t.eq({ rel and rel.output, err }, { nil, nil }, 'ignored: not even checked')
end

-- The embed_resources toggle (catalog, R6, R7) ---------------------------------
suite.test_45_embed_resources_in_html = function(t)
  local got = build19(t, { toggles = { embed_resources = true, toc = true } })
  t.eq(got and got.cmd, {
    'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--embed-resources',
    '--output=ejemplo.html', '--', 'ejemplo.md',
  }, 'needs --standalone; last in catalog order')
end

suite.test_46_embed_resources_only_html = function(t)
  for _, id in ipairs({ 'pdf', 'docx', 'md', 'latex' }) do
    local plain = build19(t, { target_id = id })
    local got = build19(t, { target_id = id, toggles = { embed_resources = true } })
    t.eq(got and got.cmd, plain and plain.cmd, id)
  end
end

return suite
