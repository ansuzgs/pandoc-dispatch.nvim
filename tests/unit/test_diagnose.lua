-- tests/unit/test_diagnose.lua — especificación de diagnose.parse()
--
-- Cada caso: un resultado de vim.system ({ code, signal, stderr }) y el
-- diagnóstico esperado. El stderr sale de un fixture real de pandoc
-- (tests/fixtures/stderr/) o va escrito en línea.
-- Las reglas D1–D7 están en la cabecera de lua/pandoc_dispatch/diagnose.lua.

local function E(text) return { type = 'E', text = text } end
local function W(text) return { type = 'W', text = text } end
local function C(text) return { type = '', text = text } end
local function I(text) return { type = 'I', text = text } end
local EXPORT_TEX = 'exporta a LaTeX (tecla l) con los mismos conmutadores para ver el .tex'

local CASES = {
  -- Éxito (D1, D2, D3) -------------------------------------------------------
  {
    name = '01_ok_sin_stderr',
    res = { code = 0, signal = 0, stderr = '' },
    ok = true, summary = 'ok', items = {},
  },
  {
    name = '02_ok_stderr_nil',
    res = { code = 0, signal = 0, stderr = nil },
    ok = true, summary = 'ok', items = {},
  },
  {
    -- Solo espacios y saltos de línea: no hay nada que contar.
    name = '03_ok_stderr_en_blanco',
    res = { code = 0, signal = 0, stderr = '  \n\n' },
    ok = true, summary = 'ok', items = {},
  },

  -- Avisos (D4) ---------------------------------------------------------------
  {
    -- Fixture real: aviso de 3 líneas; la primera acaba en un espacio.
    name = '04_aviso_multilinea_real',
    res = { code = 0, signal = 0, fixture = 'stderr/html_aviso_0.txt' },
    ok = true, summary = '1 aviso',
    items = {
      W([[Could not convert TeX math \nabla^2 \mathbf{E} - \frac{1}{c^2}\frac{\partial^2 \mathbf{E}}{\partial t^2} = 0 , rendering as TeX]]),
    },
  },
  {
    name = '05_dos_avisos_en_plural',
    res = { code = 0, signal = 0, stderr = '[WARNING] uno\n[WARNING] dos\n' },
    ok = true, summary = '2 avisos', items = { W('uno'), W('dos') },
  },
  {
    -- Una línea sin '[WARNING] ' (p. ej. con --verbose) también es un aviso.
    name = '06_linea_sin_prefijo_es_aviso',
    res = { code = 0, signal = 0, stderr = '[INFO] Running filter\n[WARNING] dos' },
    ok = true, summary = '2 avisos', items = { W('[INFO] Running filter'), W('dos') },
  },

  -- Errores conocidos (D6, D7) -------------------------------------------------
  {
    -- La línea útil es la que empieza por '! ', no la primera.
    name = '07_latex_43_real',
    res = { code = 43, signal = 0, fixture = 'stderr/pdf_latex_43.txt' },
    -- Desde 6.2 (D11, D13): sin el ruido de TeX y con las acciones.
    ok = false, summary = 'falta footnote.sty',
    items = {
      E("LaTeX Error: File `footnote.sty' not found."),
      I("falta footnote.sty: sudo dnf install 'tex(footnote.sty)' (TeX Live: tlmgr search --global --file footnote.sty)"),
      I(EXPORT_TEX),
      C([[l.87 \makesavenoteenv]]),
    },
  },
  {
    name = '08_motor_47_real',
    res = { code = 47, signal = 0, fixture = 'stderr/pdf_motor_47.txt' },
    ok = false, summary = 'motor de PDF no encontrado',
    items = { E('tectonic not found. Please select a different --pdf-engine or install tectonic') },
  },
  {
    name = '09_opcion_6_real',
    res = { code = 6, signal = 0, fixture = 'stderr/opcion_6.txt' },
    ok = false, summary = 'opción no válida',
    items = {
      E('Argument of --pdf-engine must be one of weasyprint, wkhtmltopdf, pagedjs-cli, prince, pdflatex, lualatex, xelatex, latexmk, tectonic, pdfroff, groff, typst, context'),
    },
  },
  {
    -- 43 sin ninguna línea '! ': se usa la primera… después de quitar el
    -- ruido (D11), así que 'Error producing PDF.' no cuenta.
    name = '10_latex_43_sin_linea_con_exclamacion',
    res = { code = 43, signal = 0, stderr = 'Error producing PDF.\nalgo raro\n' },
    ok = false, summary = 'error de LaTeX',
    items = { E('algo raro'), I(EXPORT_TEX) },
  },

  -- Errores genéricos (D6, D7) -------------------------------------------------
  {
    name = '11_codigo_desconocido',
    res = { code = 2, signal = 0, stderr = 'algo falló\n  detalle\n' },
    ok = false, summary = 'pandoc salió con código 2',
    items = { E('algo falló'), C('detalle') },
  },
  {
    name = '12_error_sin_stderr_usa_summary',
    res = { code = 2, signal = 0, stderr = '' },
    ok = false, summary = 'pandoc salió con código 2',
    items = { E('pandoc salió con código 2') },
  },

  -- Señales (D1, D5) -------------------------------------------------------------
  {
    -- Lo que da vim.system al vencer el timeout.
    name = '13_timeout',
    res = { code = 124, signal = 15, stderr = '' },
    ok = false, summary = 'tiempo agotado', items = { E('tiempo agotado') },
  },
  {
    -- Lo que da vim.system tras obj:kill(15): code = 0 pero NO es éxito.
    name = '14_cancelado_con_code_0_no_es_ok',
    res = { code = 0, signal = 15, stderr = '' },
    ok = false, summary = 'cancelado', items = {}, cancelled = true,
  },
  {
    -- 124 sin señal lo devolvió pandoc, no vim.system: no es un timeout.
    name = '15_124_sin_senal_no_es_timeout',
    res = { code = 124, signal = 0, stderr = '' },
    ok = false, summary = 'pandoc salió con código 124',
    items = { E('pandoc salió con código 124') },
  },
}

-- Copia res cambiando fixture por su contenido.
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
    -- cancelled solo se escribe en el caso que lo activa (D8)
    t.eq(got, { ok = c.ok, summary = c.summary, items = c.items, cancelled = c.cancelled or false })
  end
end

suite.test_16_parse_no_modifica_su_argumento = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = { code = 43, signal = 0, stderr = t.fixture('stderr/pdf_latex_43.txt') }
  local before = vim.deepcopy(res)
  diagnose.parse(res)
  t.eq(res, before)
end

-- Si alguien abre un fixture y su editor quita los espacios finales, el
-- caso 04 seguiría pasando (D2 los quita) pero ya no probaría nada.
suite.test_17_fixture_de_aviso_intacto = function(t)
  local s = t.fixture('stderr/html_aviso_0.txt')
  t.ok(s:find('TeX math \n', 1, true), 'html_aviso_0.txt perdió el espacio final de la línea 1')
end

-- D9, D10 (6.1) -------------------------------------------------------------------

local function log_fixture(t)
  return vim.json.decode(t.fixture('log/html_avisos_0.json'))
end

local AVISOS = { code = 0, signal = 0 } -- stderr: el fixture de html_avisos_0
local DUP = "Duplicate link reference '[dup]' at doc.md line 10 column 1"
local CITE = 'Citeproc: citation knuth84 not found'

suite.test_18_aviso_con_posicion_del_log = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local d = diagnose.parse(res, log_fixture(t))
  -- El log trae además 2 entradas INFO: si contaran, no casarían los números.
  t.eq(d.items, {
    { type = 'W', text = DUP, source = 'doc.md', lnum = 10, col = 1 },
    { type = 'W', text = CITE }, -- su entrada del log no tiene source
  })
  t.eq(d.summary, '2 avisos')
end

suite.test_19_numeros_distintos_no_empareja = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local log = log_fixture(t)
  table.remove(log, 2) -- falta el aviso de la cita: 1 WARNING para 2 avisos
  t.eq(diagnose.parse(res, log).items, { W(DUP), W(CITE) })
end

suite.test_20_sin_log_como_antes = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local res = vim.tbl_extend('force', AVISOS, { stderr = t.fixture('stderr/html_avisos_0.txt') })
  local expected = { W(DUP), W(CITE) }
  t.eq(diagnose.parse(res).items, expected, 'sin log')
  t.eq(diagnose.parse(res, {}).items, expected, 'log vacío: 0 WARNING para 2 avisos')
end

suite.test_21_error_de_yaml_con_posicion = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 64, signal = 0, stderr = t.fixture('stderr/yaml_64.txt') })
  t.eq(d.ok, false)
  t.eq(d.items[1], {
    type = 'E',
    text = 'Error parsing YAML metadata at "yaml.md" (line 1, column 1):',
    source = 'yaml.md', lnum = 1, col = 1,
  })
  t.eq(d.items[2], C('YAML parse exception at line 2, column 0,'), 'el contexto no gana posición')
end

suite.test_22_parse_no_modifica_el_log = function(t)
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
  t.eq(d.summary, 'falta el idioma basque')
  t.eq(d.items, {
    E("Package babel Error: Unknown option 'basque'."),
    I("falta el idioma basque de babel: sudo dnf install 'tex(basque.ldf)'"),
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

suite.test_24_comando_desconocido = function(t)
  local d = parse43(t, 'stderr/pdf_undefined_43.txt')
  t.eq(d.summary, 'comando LaTeX desconocido')
  t.eq(d.items, {
    E('Undefined control sequence.'),
    I('comando LaTeX desconocido: mira la línea 56 del .tex'),
    I(EXPORT_TEX),
    C([[l.56 \unacomandoquenoexiste]]),
  })
end

suite.test_25_comando_desconocido_sin_linea = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 43, signal = 0, stderr = '! Undefined control sequence.\n' })
  t.eq(d.items, { E('Undefined control sequence.'), I('comando LaTeX desconocido'), I(EXPORT_TEX) })
end

suite.test_26_otro_error_de_latex = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 43, signal = 0, stderr = 'Error producing PDF.\n! Algo raro.\nl.3 foo\n' })
  t.eq(d.summary, 'error de LaTeX')
  t.eq(d.items, { E('Algo raro.'), I(EXPORT_TEX), C('l.3 foo') })
end

suite.test_27_el_ruido_solo_se_quita_en_43 = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 2, signal = 0, stderr = 'Error producing PDF.\nEnter file name:\n(babel) x\n' })
  t.eq(d.items, { E('Error producing PDF.'), C('Enter file name:'), C('(babel) x') })
end

-- D14 (7.1) -----------------------------------------------------------------------

suite.test_28_defaults_no_encontrado = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 1, signal = 0, stderr = t.fixture('stderr/defaults_1.txt') })
  t.eq(d.summary, 'defaults file no encontrado: noexiste.yaml')
  t.eq(d.items, { E('pandoc: noexiste.yaml: withBinaryFile: does not exist (No such file or directory)') },
    'sin el backtrace de Haskell')
end

suite.test_29_backtrace_fuera_con_cualquier_codigo = function(t)
  local diagnose = t.load_pure('pandoc_dispatch.diagnose')
  local d = diagnose.parse({ code = 2, signal = 0, stderr = 'algo falló\ndetalle\nHasCallStack backtrace:\n  foo, called at x\n' })
  t.eq(d.summary, 'pandoc salió con código 2')
  t.eq(d.items, { E('algo falló'), C('detalle') })
end

return suite
