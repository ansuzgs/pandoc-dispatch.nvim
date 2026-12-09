-- tests/unit/test_health.lua — specification of :checkhealth pandoc_dispatch
--
--   H1  Section 'pandoc': the CONFIGURED cmd. Executable → ok with its path and
--       the first line of '<cmd> --version'. Otherwise → error.
--   H2  Section 'PDF engine': the configured pdf_engine. Executable → ok;
--       otherwise → warn, only if some target has writer 'pdf'.
--   H3  Section 'Configuration': one entry for each entry of
--       config.lint(vim.g.pandoc_dispatch), with its level.
--   H4  With an invalid configuration, H1 and H2 use the defaults and H3
--       shows the error: the health check never breaks.
--   H5  (7.2) In the 'pandoc' section, after H1 if cmd is executable, with
--       init.output_formats(cmd): one warn per target of formats.unknown,
--       "target <id>: your pandoc has no writer '<writer>'", with the
--       advice 'pandoc --list-output-formats'; if there are none, an ok
--       "<N> targets, all with a known writer"; if the list fails, a warn
--       that starts with 'could not get the list of formats'.
--   H7  (v0.2) In the 'pandoc' section, after H1: if the first line of
--       --version is 'pandoc X.Y…' with X.Y < 3.0 → warn "pandoc X.Y is
--       older than 3.0, the minimum this plugin is tested with". A version
--       that cannot be read → nothing.
--   H6  (v0.2) Section 'Viewers', only if some target has viewer: per
--       target with viewer, sorted by id, viewer[1] executable → ok
--       'target <id>: <exepath>'; otherwise → warn
--       "target <id>: viewer '<viewer[1]>' not found".
--
-- vim.health.* is replaced by functions that record what is printed.

local health = require('pandoc_dispatch.health')

-- Runs health.check() with vim.g.pandoc_dispatch = user and returns what
-- was printed: { { section = 'pandoc', level = 'ok', msg = '…' }, … }.
local function check(user)
  local saved_g, saved_health = vim.g.pandoc_dispatch, vim.health
  local out, section = {}, nil
  local function record(level)
    return function(msg)
      out[#out + 1] = { section = section, level = level, msg = msg }
    end
  end
  vim.g.pandoc_dispatch = user
  vim.health = {
    start = function(name)
      section = name
      out.sections = out.sections or {}
      table.insert(out.sections, name)
    end,
    ok = record('ok'),
    info = record('info'),
    warn = record('warn'),
    error = record('error'),
  }
  local ok, e = pcall(health.check)
  vim.health = saved_health
  vim.g.pandoc_dispatch = saved_g
  if not ok then
    error(e, 0)
  end
  return out
end

local function in_section(out, name)
  local got = {}
  for _, e in ipairs(out) do
    if e.section == name then
      got[#got + 1] = e
    end
  end
  return got
end

local function find(out, section, level, text)
  for _, e in ipairs(out) do
    if e.section == section and e.level == level and e.msg:find(text, 1, true) then
      return e
    end
  end
  return nil
end

local function fake(t)
  return t.root .. '/tests/bin/pandoc'
end

local suite = {}

-- H1 ---------------------------------------------------------------------------
suite.test_01_configured_cmd = function(t)
  local out = check({ cmd = fake(t) })
  local e = find(out, 'pandoc', 'ok', fake(t))
  t.ok(e, 'expected an ok with the path of the configured cmd: ' .. vim.inspect(out))
  t.ok(e and e.msg:find('3.7-fake', 1, true), 'and with its version: ' .. vim.inspect(e))
end

suite.test_02_missing_cmd = function(t)
  local out = check({ cmd = '/no/existe/pandoc' })
  t.ok(find(out, 'pandoc', 'error', '/no/existe/pandoc'),
    'expected an error with the cmd: ' .. vim.inspect(in_section(out, 'pandoc')))
end

-- H2 ---------------------------------------------------------------------------
suite.test_03_pdf_engine = function(t)
  local engine = '/no/existe/motor'
  local with_pdf = check({ cmd = fake(t), pdf_engine = engine })
  local without_pdf = check({ cmd = fake(t), pdf_engine = engine, targets = { pdf = false } })
  local here = check({ cmd = fake(t), pdf_engine = fake(t) }) -- something executable

  t.ok(find(with_pdf, 'PDF engine', 'warn', engine),
    'missing engine with a pdf target → warn: ' .. vim.inspect(in_section(with_pdf, 'PDF engine')))
  t.eq(find(without_pdf, 'PDF engine', 'warn', engine), nil, 'without pdf targets there is nothing to warn about')
  t.ok(find(here, 'PDF engine', 'ok', fake(t)),
    'executable engine → ok: ' .. vim.inspect(in_section(here, 'PDF engine')))
end

-- H3 ---------------------------------------------------------------------------
suite.test_04_lint_in_configuration = function(t)
  local user = { cmd = fake(t), pdf_engin = 'x', targets = { web = { key = 'h', label = 'W', writer = 'html', ext = 'w.html', binary = false, implicit_standalone = false } } }
  local out = in_section(check(user), 'Configuration')
  local expected = {}
  for _, e in ipairs(require('pandoc_dispatch.config').lint(user)) do
    expected[#expected + 1] = { section = 'Configuration', level = e.level, msg = e.msg }
  end
  t.eq(out, expected)
end

-- H4 ---------------------------------------------------------------------------
suite.test_05_invalid_configuration_does_not_break = function(t)
  local out = check({ timeout = 'mucho' })
  t.ok(#in_section(out, 'pandoc') > 0, 'the pandoc section must still be there (with the defaults)')
  t.ok(#in_section(out, 'PDF engine') > 0, 'the engine section must still be there')
  t.ok(find(out, 'Configuration', 'error', 'timeout'), 'and the error in Configuration: ' .. vim.inspect(out))
end

-- H5 ---------------------------------------------------------------------------

local pd = require('pandoc_dispatch')

local function clear_formats()
  for k in pairs(pd._formats or {}) do
    pd._formats[k] = nil
  end
end

local function check_clean(user)
  clear_formats()
  local ok, out = pcall(check, user)
  clear_formats()
  if not ok then
    error(out, 0)
  end
  return out
end

suite.test_h5_01_all_known = function(t)
  local out = check_clean({ cmd = fake(t) })
  local n = #require('pandoc_dispatch.config').defaults.targets
  t.ok(find(out, 'pandoc', 'ok', n .. ' targets, all with a known writer'), vim.inspect(in_section(out, 'pandoc')))
end

suite.test_h5_02_unknown_writer = function(t)
  local out = check_clean({ cmd = fake(t), targets = {
    raro = { key = 'r', label = 'Raro', writer = 'noexiste+smart', ext = 'raro', binary = false,
      implicit_standalone = false },
  } })
  t.ok(find(out, 'pandoc', 'warn', "target raro: your pandoc has no writer 'noexiste+smart'"),
    vim.inspect(in_section(out, 'pandoc')))
  t.eq(#vim.tbl_filter(function(e) return e.level == 'warn' end, in_section(out, 'pandoc')), 1,
    'only the odd target')
  t.ok(not find(out, 'pandoc', 'ok', 'all with a known writer'), 'with an unknown one there is no ok')
end

suite.test_h5_03_list_that_fails = function(t)
  local saved = vim.env.FAKE_PANDOC_CODE
  vim.env.FAKE_PANDOC_CODE = '3' -- --version exits with 0 anyway
  local ok, out = pcall(check_clean, { cmd = fake(t) })
  vim.env.FAKE_PANDOC_CODE = saved
  if not ok then
    error(out, 0)
  end
  t.ok(find(out, 'pandoc', 'ok', '3.7-fake'), 'H1 unchanged')
  t.ok(find(out, 'pandoc', 'warn', 'could not get the list of formats'), vim.inspect(in_section(out, 'pandoc')))
end

suite.test_h5_04_without_pandoc_the_list_is_not_asked = function(t)
  local out = check_clean({ cmd = '/no/existe/pandoc' })
  t.eq(#in_section(out, 'pandoc'), 1, 'only the error of H1: ' .. vim.inspect(in_section(out, 'pandoc')))
end


-- H6 (v0.2) --------------------------------------------------------------------------
suite.test_h6_01_no_viewers_no_section = function(t)
  local out = check({ cmd = fake(t) })
  t.ok(not vim.tbl_contains(out.sections or {}, 'Viewers'), vim.inspect(out.sections))
end

suite.test_h6_02_viewers = function(t)
  local out = check({ cmd = fake(t), targets = {
    pdf = { viewer = { 'sh', '{output}' } },
    docx = { viewer = { '/no/existe/visor', '{output}' } },
  } })
  -- docx comes after pdf in the catalog: the order is by id, not by catalog.
  t.eq(in_section(out, 'Viewers'), {
    { section = 'Viewers', level = 'warn', msg = "target docx: viewer '/no/existe/visor' not found" },
    { section = 'Viewers', level = 'ok', msg = 'target pdf: ' .. vim.fn.exepath('sh') },
  })
end

-- H7 (v0.2) --------------------------------------------------------------------------
local function check_version(t, version)
  local saved = vim.env.FAKE_PANDOC_VERSION
  vim.env.FAKE_PANDOC_VERSION = version
  local ok, out = pcall(check, { cmd = fake(t) })
  vim.env.FAKE_PANDOC_VERSION = saved
  if not ok then
    error(out, 0)
  end
  return out
end

suite.test_h7_01_old_pandoc = function(t)
  local out = check_version(t, '2.19.2')
  t.ok(find(out, 'pandoc', 'warn', 'pandoc 2.19 is older than 3.0, the minimum this plugin is tested with'),
    vim.inspect(in_section(out, 'pandoc')))
end

suite.test_h7_02_new_enough_or_unreadable = function(t)
  for _, v in ipairs({ '3.0', '3.14', '10.1', 'raro' }) do
    local out = check_version(t, v)
    t.eq(find(out, 'pandoc', 'warn', 'older than'), nil, v)
  end
end

return suite
