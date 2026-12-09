-- tests/unit/test_diagnose.lua — specification of diagnose.parse()
--
-- Each case: a vim.system result ({ code, signal, stderr }) and the
-- expected diagnosis. The stderr comes from a real pandoc fixture
-- (tests/fixtures/stderr/) or is written inline.
-- Rules D1–D14 are in the header of lua/pandoc_dispatch/diagnose.lua.

local function E(text) return { type = 'E', text = text } end
local function W(text) return { type = 'W', text = text } end
local function C(text) return { type = '', text = text } end
local function I(text) return { type = 'I', text = text } end
local EXPORT_TEX = 'export to LaTeX (key l) with the same toggles to see the .tex'

local CASES = {
  -- Success (D1, D2, D3) -------------------------------------------------------
  {
    name = '01_ok_without_stderr',
    res = { code = 0, signal = 0, stderr = '' },
    ok = true, summary = 'ok', items = {},
  },
  {
    name = '02_ok_stderr_nil',
    res = { code = 0, signal = 0, stderr = nil },
    ok = true, summary = 'ok', items = {},
  },
  {
    -- Only spaces and newlines: there is nothing to report.
    name = '03_ok_blank_stderr',
    res = { code = 0, signal = 0, stderr = '  \n\n' },
    ok = true, summary = 'ok', items = {},
  },

  -- Warnings (D4) ---------------------------------------------------------------
  {
    -- Real fixture: a 3-line warning; the first line ends in a space.
    name = '04_real_multiline_warning',
    res = { code = 0, signal = 0, fixture = 'stderr/html_aviso_0.txt' },
    ok = true, summary = '1 warning',
    items = {
      W([[Could not convert TeX math \nabla^2 \mathbf{E} - \frac{1}{c^2}\frac{\partial^2 \mathbf{E}}{\partial t^2} = 0 , rendering as TeX]]),
    },
  },
  {
    name = '05_two_warnings_plural',
    res = { code = 0, signal = 0, stderr = '[WARNING] uno\n[WARNING] dos\n' },
    ok = true, summary = '2 warnings', items = { W('uno'), W('dos') },
  },
  {
    -- A line without '[WARNING] ' (e.g. with --verbose) is a warning too.
    name = '06_line_without_prefix_is_a_warning',
    res = { code = 0, signal = 0, stderr = '[INFO] Running filter\n[WARNING] dos' },
    ok = true, summary = '2 warnings', items = { W('[INFO] Running filter'), W('dos') },
  },

  -- Known errors (D6, D7) -------------------------------------------------------
  {
    -- The useful line is the one starting with '! ', not the first one.
    name = '07_real_latex_43',
    res = { code = 43, signal = 0, fixture = 'stderr/pdf_latex_43.txt' },
    -- Since 6.2 (D11, D13): without TeX noise and with the actions.
    ok = false, summary = 'missing footnote.sty',
    items = {
      E("LaTeX Error: File `footnote.sty' not found."),
      I("missing footnote.sty: sudo dnf install 'tex(footnote.sty)' (TeX Live: tlmgr search --global --file footnote.sty)"),
      I(EXPORT_TEX),
      C([[l.87 \makesavenoteenv]]),
    },
  },
  {
    name = '08_real_engine_47',
    res = { code = 47, signal = 0, fixture = 'stderr/pdf_motor_47.txt' },
    ok = false, summary = 'PDF engine not found',
    items = { E('tectonic not found. Please select a different --pdf-engine or install tectonic') },
  },
  {
    name = '09_real_option_6',
    res = { code = 6, signal = 0, fixture = 'stderr/opcion_6.txt' },
    ok = false, summary = 'invalid option',
    items = {
      E('Argument of --pdf-engine must be one of weasyprint, wkhtmltopdf, pagedjs-cli, prince, pdflatex, lualatex, xelatex, latexmk, tectonic, pdfroff, groff, typst, context'),
    },
  },
  {
    -- 43 without any '! ' line: the first one is used… after removing the
    -- noise (D11), so 'Error producing PDF.' does not count.
    name = '10_latex_43_without_exclamation_line',
    res = { code = 43, signal = 0, stderr = 'Error producing PDF.\nalgo raro\n' },
    ok = false, summary = 'LaTeX error',
    items = { E('algo raro'), I(EXPORT_TEX) },
  },

  -- Generic errors (D6, D7) -----------------------------------------------------
  {
    name = '11_unknown_code',
    res = { code = 2, signal = 0, stderr = 'algo falló\n  detalle\n' },
    ok = false, summary = 'pandoc exited with code 2',
    items = { E('algo falló'), C('detalle') },
  },
  {
    name = '12_error_without_stderr_uses_summary',
    res = { code = 2, signal = 0, stderr = '' },
    ok = false, summary = 'pandoc exited with code 2',
    items = { E('pandoc exited with code 2') },
  },

  -- Signals (D1, D5) -------------------------------------------------------------
  {
    -- What vim.system gives when the timeout expires.
    name = '13_timeout',
    res = { code = 124, signal = 15, stderr = '' },
    ok = false, summary = 'timed out', items = { E('timed out') },
  },
  {
    -- What vim.system gives after obj:kill(15): code = 0 but it is NOT a success.
    name = '14_cancelled_with_code_0_is_not_ok',
    res = { code = 0, signal = 15, stderr = '' },
    ok = false, summary = 'cancelled', items = {}, cancelled = true,
  },
  {
    -- 124 without a signal came from pandoc, not vim.system: not a timeout.
    name = '15_124_without_signal_is_not_a_timeout',
    res = { code = 124, signal = 0, stderr = '' },
    ok = false, summary = 'pandoc exited with code 124',
    items = { E('pandoc exited with code 124') },
  },
}

-- Copies res replacing fixture with its content.
local function resolve(t, res)
  local r = { code = res.code, signal = res.signal, stderr = res.stderr }
  if res.fixture then
    r.stderr = t.fixture(res.fixture)
  end
  return r
end

local suite = {}

for _, c in ipairs(CASES) do
  suite['test_' .. c.name] = function(t)
    local diagnose = t.load_pure('pandoc_dispatch.diagnose')
    local got = diagnose.parse(resolve(t, c.res))
    -- cancelled is only written in the case that sets it (D8)
    t.eq(got, { ok = c.ok, summary = c.summary, items = c.items, cancelled = c.cancelled or false })
  end
end

suite.test_16_parse_does_not_modify_its_argument = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = { code = 43, signal = 0, stderr = t.fixture('stderr/pdf_latex_43.txt') }
  local before = vim.deepcopy(res)
  diagnose.parse(res)
  t.eq(res, before)
end

-- If someone opens a fixture and their editor strips trailing spaces,
-- case 04 would still pass (D2 strips them) but would test nothing.
suite.test_17_warning_fixture_intact = function(t)
  local s = t.fixture('stderr/html_aviso_0.txt')
  t.ok(s:find('TeX math \n', 1, true), 'html_aviso_0.txt lost the trailing space of line 1')
end

-- D9, D10 (6.1) -------------------------------------------------------------------

local function log_fixture(t)
  return vim.json.decode(t.fixture('log/html_avisos_0.json'))
end

local AVISOS = { code = 0, signal = 0 } -- stderr: the fixture html_avisos_0
local DUP = "Duplicate link reference '[dup]' at doc.md line 10 column 1"
local CITE = 'Citeproc: citation knuth84 not found'

suite.test_18_warning_with_position_from_the_log = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local d = diagnose.parse(res, log_fixture(t))
  -- The log also has 2 INFO entries: if they counted, the numbers would not match.
  t.eq(d.items, {
    { type = 'W', text = DUP, source = 'doc.md', lnum = 10, col = 1 },
    { type = 'W', text = CITE }, -- its log entry has no source
  })
  t.eq(d.summary, '2 warnings')
end

suite.test_19_different_counts_do_not_pair = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local log = log_fixture(t)
  table.remove(log, 2) -- the citation warning is missing: 1 WARNING for 2 warnings
  t.eq(diagnose.parse(res, log).items, { W(DUP), W(CITE) })
end

suite.test_20_without_log_as_before = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local expected = { W(DUP), W(CITE) }
  t.eq(diagnose.parse(res).items, expected, 'without log')
  t.eq(diagnose.parse(res, {}).items, expected, 'empty log: 0 WARNING for 2 warnings')
end

suite.test_21_yaml_error_with_position = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 64, signal = 0, stderr = t.fixture('stderr/yaml_64.txt') })
  t.eq(d.ok, false)
  t.eq(d.items[1], {
    type = 'E',
    text = 'Error parsing YAML metadata at "yaml.md" (line 1, column 1):',
    source = 'yaml.md', lnum = 1, col = 1,
  })
  t.eq(d.items[2], C('YAML parse exception at line 2, column 0,'), 'the context gets no position')
end

suite.test_22_parse_does_not_modify_the_log = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local log = log_fixture(t)
  local before = vim.deepcopy(log)
  diagnose.parse(res, log)
  t.eq(log, before)
end

-- D11–D13 (6.2) ---------------------------------------------------------------------

local function parse43(t, fixture)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  return diagnose.parse({ code = 43, signal = 0, stderr = t.fixture(fixture) })
end

suite.test_23_babel = function(t)
  local d = parse43(t, 'stderr/pdf_babel_43.txt')
  t.eq(d.summary, 'missing language basque')
  t.eq(d.items, {
    E("Package babel Error: Unknown option 'basque'."),
    I("missing babel language basque: sudo dnf install 'tex(basque.ldf)'"),
    I(EXPORT_TEX),
    C('Suggested actions:'),
    C('* Make sure you haven’t misspelled it'),
    C("* Check in the babel manual that it's supported"),
    C("* If supported and it's a language, you may"),
    C('need in some distributions a separate'),
    C('installation'),
    C('* If installed, check there isn’t an old'),
    C('version of the required files in your system'),
    C("* If it's an unsupported language, create it with"),
    C([[\babelprovide(see the manual).]]),
    C([[l.4330 \bbl@tempb]]),
  })
end

suite.test_24_unknown_command = function(t)
  local d = parse43(t, 'stderr/pdf_undefined_43.txt')
  t.eq(d.summary, 'unknown LaTeX command')
  t.eq(d.items, {
    E('Undefined control sequence.'),
    I('unknown LaTeX command: see line 56 of the .tex'),
    I(EXPORT_TEX),
    C([[l.56 \unacomandoquenoexiste]]),
  })
end

suite.test_25_unknown_command_without_line = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 43, signal = 0, stderr = '! Undefined control sequence.\n' })
  t.eq(d.items, { E('Undefined control sequence.'), I('unknown LaTeX command'), I(EXPORT_TEX) })
end

suite.test_26_other_latex_error = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 43, signal = 0, stderr = 'Error producing PDF.\n! Algo raro.\nl.3 foo\n' })
  t.eq(d.summary, 'LaTeX error')
  t.eq(d.items, { E('Algo raro.'), I(EXPORT_TEX), C('l.3 foo') })
end

suite.test_27_noise_is_only_removed_on_43 = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 2, signal = 0, stderr = 'Error producing PDF.\nEnter file name:\n(babel) x\n' })
  t.eq(d.items, { E('Error producing PDF.'), C('Enter file name:'), C('(babel) x') })
end

-- D14 (7.1) -----------------------------------------------------------------------

suite.test_28_defaults_not_found = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 1, signal = 0, stderr = t.fixture('stderr/defaults_1.txt') })
  t.eq(d.summary, 'defaults file not found: noexiste.yaml')
  t.eq(d.items, { E('pandoc: noexiste.yaml: withBinaryFile: does not exist (No such file or directory)') },
    'without the Haskell backtrace')
end

suite.test_29_backtrace_removed_with_any_code = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 2, signal = 0, stderr = 'algo falló\ndetalle\nHasCallStack backtrace:\n  foo, called at x\n' })
  t.eq(d.summary, 'pandoc exited with code 2')
  t.eq(d.items, { E('algo falló'), C('detalle') })
end


-- D15 (v0.2) --------------------------------------------------------------------
suite.test_30_yaml_error_from_stdin = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 64, signal = 0, stderr = t.fixture('stderr/yaml_stdin_64.txt') })
  t.eq(d.items[1], {
    type = 'E',
    text = 'Error parsing YAML metadata at (line 1, column 1):',
    source = '', lnum = 1, col = 1,
  })
end

-- D14 (v0.2): pandoc 3.14 drops the 'pandoc: ' prefix and the extension ------------
suite.test_31_defaults_not_found_pandoc_3_14 = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 1, signal = 0, stderr = t.fixture('stderr/defaults_314_1.txt') })
  t.eq(d.summary, 'defaults file not found: informe')
  t.eq(d.items, { E('informe: withBinaryFile: does not exist (No such file or directory)') })
end

suite.test_32_a_missing_file_with_extension_is_not_a_profile = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 1, signal = 0,
    stderr = 'doc.md: withBinaryFile: does not exist (No such file or directory)\n' })
  t.eq(d.summary, 'pandoc exited with code 1')
end

return suite
