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

return suite
