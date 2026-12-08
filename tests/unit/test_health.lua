-- tests/unit/test_health.lua — especificación de :checkhealth pandoc_dispatch
--
--   H1  Sección 'pandoc': el cmd CONFIGURADO. Ejecutable → ok con su ruta y la
--       primera línea de '<cmd> --version'. Si no → error.
--   H2  Sección 'Motor de PDF': el pdf_engine configurado. Ejecutable → ok;
--       si no → warn, solo si algún destino tiene writer 'pdf'.
--   H3  Sección 'Configuración': una entrada por cada una de
--       config.lint(vim.g.pandoc_dispatch), con su nivel.
--   H4  Con una configuración inválida, H1 y H2 usan los valores por defecto y
--       H3 muestra el error: el health nunca se rompe.
--   H5  (7.2) En la sección 'pandoc', tras H1 si cmd es ejecutable, con
--       init.output_formats(cmd): un warn por destino de formats.unknown,
--       "destino <id>: tu pandoc no tiene el writer '<writer>'", con el
--       consejo 'pandoc --list-output-formats'; si no hay ninguno, un ok
--       "<N> destinos, todos con writer conocido"; si la lista falla, un warn
--       que empieza por 'no se pudo obtener la lista de formatos'.
--
-- vim.health.* se sustituye por funciones que registran lo que se pinta.

local health = require('pandoc_dispatch.health')

-- Ejecuta health.check() con vim.g.pandoc_dispatch = user y devuelve lo
-- pintado: { { section = 'pandoc', level = 'ok', msg = '…' }, … }.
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
    start = function(name) section = name end,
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
suite.test_01_cmd_configurado = function(t)
  local out = check({ cmd = fake(t) })
  local e = find(out, 'pandoc', 'ok', fake(t))
  t.ok(e, 'se esperaba un ok con la ruta del cmd configurado: ' .. vim.inspect(out))
  t.ok(e and e.msg:find('0.0-falso', 1, true), 'y con su versión: ' .. vim.inspect(e))
end

suite.test_02_cmd_inexistente = function(t)
  local out = check({ cmd = '/no/existe/pandoc' })
  t.ok(find(out, 'pandoc', 'error', '/no/existe/pandoc'),
    'se esperaba un error con el cmd: ' .. vim.inspect(in_section(out, 'pandoc')))
end

-- H2 ---------------------------------------------------------------------------
suite.test_03_motor_de_pdf = function(t)
  local engine = '/no/existe/motor'
  local with_pdf = check({ cmd = fake(t), pdf_engine = engine })
  local without_pdf = check({ cmd = fake(t), pdf_engine = engine, targets = { pdf = false } })
  local here = check({ cmd = fake(t), pdf_engine = fake(t) }) -- algo ejecutable

  t.ok(find(with_pdf, 'Motor de PDF', 'warn', engine),
    'motor inexistente con destino pdf → warn: ' .. vim.inspect(in_section(with_pdf, 'Motor de PDF')))
  t.eq(find(without_pdf, 'Motor de PDF', 'warn', engine), nil, 'sin destinos pdf no hay nada que avisar')
  t.ok(find(here, 'Motor de PDF', 'ok', fake(t)),
    'motor ejecutable → ok: ' .. vim.inspect(in_section(here, 'Motor de PDF')))
end

-- H3 ---------------------------------------------------------------------------
suite.test_04_lint_en_configuracion = function(t)
  local user = { cmd = fake(t), pdf_engin = 'x', targets = { web = { key = 'h', label = 'W', writer = 'html', ext = 'w.html', binary = false, implicit_standalone = false } } }
  local out = in_section(check(user), 'Configuración')
  local expected = {}
  for _, e in ipairs(require('pandoc_dispatch.config').lint(user)) do
    expected[#expected + 1] = { section = 'Configuración', level = e.level, msg = e.msg }
  end
  t.eq(out, expected)
end

-- H4 ---------------------------------------------------------------------------
suite.test_05_configuracion_invalida_no_rompe = function(t)
  local out = check({ timeout = 'mucho' })
  t.ok(#in_section(out, 'pandoc') > 0, 'la sección pandoc debe seguir (con los valores por defecto)')
  t.ok(#in_section(out, 'Motor de PDF') > 0, 'la sección del motor debe seguir')
  t.ok(find(out, 'Configuración', 'error', 'timeout'), 'y el error en Configuración: ' .. vim.inspect(out))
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

suite.test_h5_01_todos_conocidos = function(t)
  local out = check_clean({ cmd = fake(t) })
  local n = #require('pandoc_dispatch.config').defaults.targets
  t.ok(find(out, 'pandoc', 'ok', n .. ' destinos, todos con writer conocido'), vim.inspect(in_section(out, 'pandoc')))
end

suite.test_h5_02_writer_desconocido = function(t)
  local out = check_clean({ cmd = fake(t), targets = {
    raro = { key = 'r', label = 'Raro', writer = 'noexiste+smart', ext = 'raro', binary = false,
      implicit_standalone = false },
  } })
  t.ok(find(out, 'pandoc', 'warn', "destino raro: tu pandoc no tiene el writer 'noexiste+smart'"),
    vim.inspect(in_section(out, 'pandoc')))
  t.eq(#vim.tbl_filter(function(e) return e.level == 'warn' end, in_section(out, 'pandoc')), 1,
    'solo el destino raro')
  t.ok(not find(out, 'pandoc', 'ok', 'todos con writer conocido'), 'con un desconocido no hay ok')
end

suite.test_h5_03_lista_que_falla = function(t)
  local saved = vim.env.FAKE_PANDOC_CODE
  vim.env.FAKE_PANDOC_CODE = '3' -- --version sale con 0 igualmente
  local ok, out = pcall(check_clean, { cmd = fake(t) })
  vim.env.FAKE_PANDOC_CODE = saved
  if not ok then
    error(out, 0)
  end
  t.ok(find(out, 'pandoc', 'ok', '0.0-falso'), 'H1 sigue igual')
  t.ok(find(out, 'pandoc', 'warn', 'no se pudo obtener la lista de formatos'), vim.inspect(in_section(out, 'pandoc')))
end

suite.test_h5_04_sin_pandoc_no_se_pide_la_lista = function(t)
  local out = check_clean({ cmd = '/no/existe/pandoc' })
  t.eq(#in_section(out, 'pandoc'), 1, 'solo el error de H1: ' .. vim.inspect(in_section(out, 'pandoc')))
end

return suite
