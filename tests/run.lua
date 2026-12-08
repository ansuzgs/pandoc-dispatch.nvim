-- tests/run.lua — runner de tests mínimo de pandoc-dispatch.nvim
--
-- Uso:
--   make test              todos los ficheros tests/unit/test_*.lua
--   make test T=argv       solo los ficheros cuyo nombre contenga "argv"
--
-- Se ejecuta con: nvim --clean --headless -l tests/run.lua [filtro]
--
-- El runner es "cáscara": puede usar vim.*. Los módulos PUROS (argv, targets…)
-- se cargan con t.load_pure(), en un entorno sin vim, io, os ni require.
--
-- Formato de un fichero de tests: devuelve una tabla de funciones test_*,
-- cada una recibe el objeto t con las aserciones:
--
--   return {
--     test_algo = function(t) t.eq(1 + 1, 2) end,
--   }

-- ── Rutas ────────────────────────────────────────────────────────────────

-- arg[0] es la ruta del script tal como se pasó a nvim -l (relativa al cwd).
local ROOT = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
local UNIT_DIR = ROOT .. '/tests/unit'
local FILTER = arg[1] -- nil si no se pasa filtro

-- Con --clean el runtimepath no incluye el repo: sin esto, require() no
-- encuentra lua/pandoc_dispatch/*. Solo lo usan los tests de módulos
-- impuros; los puros se cargan con t.load_pure, que lee el fichero.
vim.opt.rtp:prepend(ROOT)

-- ── Salida ───────────────────────────────────────────────────────────────

-- Nunca print(): en nvim -l pierde saltos de línea y se desordena al
-- mezclarse con io.write. Todo pasa por aquí.
local function out(s)
  io.stdout:write(s, '\n')
end

-- Sangra cada línea de un texto multilínea (mensajes de fallo, trazas).
local function indent(s)
  return (tostring(s):gsub('[^\n]+', '      %0'))
end

-- Ruta relativa a la raíz del repo, para mensajes más cortos.
local function rel(path)
  if path:sub(1, #ROOT + 1) == ROOT .. '/' then
    return path:sub(#ROOT + 2)
  end
  return path
end

-- ── Aserciones ───────────────────────────────────────────────────────────

-- Prefijo que distingue un fallo de aserción (esperado, se muestra solo el
-- mensaje) de un error inesperado (un bug, se muestra la traza completa).
local ASSERT = 'ASSERT: '

-- Igualdad en profundidad. No maneja tablas con ciclos (aquí no hacen falta).
local function deep_equal(a, b)
  if type(a) ~= type(b) then
    return false
  end
  if type(a) ~= 'table' then
    return a == b
  end
  if a == b then
    return true
  end
  for k, v in pairs(a) do
    if not deep_equal(v, b[k]) then
      return false
    end
  end
  -- Sin esta segunda pasada, {1, 2} sería igual a {1, 2, 3}.
  for k in pairs(b) do
    if a[k] == nil then
      return false
    end
  end
  return true
end

-- ── Cargador aislado de módulos puros ────────────────────────────────────

-- Lo único que un módulo puro puede tocar.
local SAFE = {
  'assert', 'error', 'ipairs', 'next', 'pairs', 'pcall', 'select',
  'tonumber', 'tostring', 'type', 'unpack', 'string', 'table', 'math',
}

local function pure_env()
  local env = {}
  for _, name in ipairs(SAFE) do
    env[name] = _G[name]
  end
  -- Cualquier otra global (vim, io, os, require, print…) es un error con
  -- fichero y línea del módulo.
  return setmetatable(env, {
    __index = function(_, k)
      error('global no permitida en módulo puro: ' .. tostring(k), 2)
    end,
  })
end

-- Quita comentarios conservando los saltos de línea, para que el número de
-- línea de la comprobación estática siga siendo correcto.
local function strip_comments(src)
  src = src:gsub('%-%-%[(=*)%[.-%]%1%]', function(block)
    return (block:gsub('[^\n]', ''))
  end)
  return (src:gsub('%-%-[^\n]*', ''))
end

-- Devuelve el módulo, o nil y un mensaje. Sin caché: cada llamada carga de
-- cero, así un test que modifique el catálogo no contamina a los demás.
local function load_pure_file(path)
  if path:sub(1, 1) ~= '/' then
    path = ROOT .. '/' .. path
  end
  local f = io.open(path, 'r')
  if not f then
    return nil, 'no existe o no se puede leer: ' .. rel(path)
  end
  local src = f:read('*a')
  f:close()

  -- Comprobación estática: detecta vim también en caminos que ningún test
  -- ejecuta. El patrón frontera evita falsos positivos como nvim_x o vimrc.
  local code = strip_comments(src)
  local pos = code:find('%f[%w_]vim%f[^%w_]')
  if pos then
    local _, newlines = code:sub(1, pos):gsub('\n', '')
    return nil, ('%s:%d: un módulo puro no puede usar vim'):format(rel(path), newlines + 1)
  end

  -- '@' + ruta: los errores del módulo dirán "lua/…/argv.lua:12: …".
  local chunk, lerr = loadstring(src, '@' .. rel(path))
  if not chunk then
    return nil, lerr
  end
  setfenv(chunk, pure_env())
  -- Si el módulo usa una global prohibida al cargarse, el error sube tal cual
  -- (y el runner lo muestra con traza): es un fallo del módulo, no del test.
  return chunk()
end

-- ── El objeto t ──────────────────────────────────────────────────────────

-- Un t nuevo por test. error(…, 2) hace que el fallo apunte a la línea del
-- test que llamó a la aserción, no a este fichero.
local function new_t()
  local t = {}

  function t.ok(cond, msg)
    if not cond then
      error(ASSERT .. (msg or 'se esperaba un valor verdadero'), 2)
    end
  end

  function t.eq(got, expected, msg)
    if not deep_equal(got, expected) then
      error(
        ASSERT .. (msg or 'valores distintos')
          .. '\nesperado: ' .. vim.inspect(expected)
          .. '\nobtenido: ' .. vim.inspect(got),
        2
      )
    end
  end

  -- Falla si fn NO lanza error, o si el mensaje no casa con el patrón Lua.
  -- Devuelve el mensaje para poder comprobar más cosas.
  function t.err(fn, pattern)
    local ok, e = pcall(fn)
    if ok then
      error(ASSERT .. 'se esperaba un error y no lo hubo', 2)
    end
    e = tostring(e)
    if pattern and not e:find(pattern) then
      error(ASSERT .. 'el error no casa con "' .. pattern .. '":\n' .. e, 2)
    end
    return e
  end

  -- 'pandoc_dispatch.argv' → lua/pandoc_dispatch/argv.lua
  function t.load_pure(modname)
    local path = 'lua/' .. modname:gsub('%.', '/') .. '.lua'
    local mod, err = load_pure_file(path)
    if mod == nil then
      error(ASSERT .. err, 2)
    end
    return mod
  end

  -- Ruta relativa a la raíz del repo (p. ej. 'tests/fixtures/impuro.lua').
  function t.load_pure_file(path)
    local mod, err = load_pure_file(path)
    if mod == nil then
      error(ASSERT .. err, 2)
    end
    return mod
  end

  -- Raíz absoluta del repo, para tests que lanzan procesos (cwd distinto).
  t.root = ROOT

  -- Contenido exacto de tests/fixtures/<name> ('rb': sin tocar los bytes).
  function t.fixture(name)
    local f, err = io.open(ROOT .. '/tests/fixtures/' .. name, 'rb')
    if not f then
      error(ASSERT .. 'no se puede leer el fixture: ' .. tostring(err), 2)
    end
    local data = f:read('*a')
    f:close()
    return data
  end

  return t
end

-- ── Ejecución ────────────────────────────────────────────────────────────

-- Manejador de xpcall: una aserción muestra solo su mensaje; cualquier otro
-- error (un bug) muestra la traza completa.
local function on_error(e)
  if type(e) == 'string' and e:find(ASSERT, 1, true) then
    return (e:gsub(ASSERT, '', 1))
  end
  return debug.traceback(tostring(e), 2)
end

local function list_test_files()
  local files = {}
  for name, kind in vim.fs.dir(UNIT_DIR) do
    if kind == 'file'
      and name:match('^test_.*%.lua$')
      and (not FILTER or name:find(FILTER, 1, true))
    then
      table.insert(files, name)
    end
  end
  table.sort(files) -- el sistema de ficheros no garantiza orden
  return files
end

local function sorted_test_names(suite)
  local names = {}
  for name, fn in pairs(suite) do
    if type(name) == 'string' and name:match('^test_') and type(fn) == 'function' then
      table.insert(names, name)
    end
  end
  table.sort(names) -- pairs no garantiza orden
  return names
end

local total, failed = 0, 0

local function fail(label, detail)
  failed = failed + 1
  out('FALLO ' .. label)
  out(indent(detail))
end

local files = list_test_files()
if #files == 0 then
  out('No hay ficheros de test' .. (FILTER and (' que contengan "' .. FILTER .. '"') or ''))
  io.stdout:flush()
  os.exit(1) -- probablemente una errata en el filtro: mejor rojo que verde
end

for _, file in ipairs(files) do
  -- Los ficheros de test se cargan en el entorno normal: pueden usar vim.
  -- Con loadstring y '@' + ruta relativa, los mensajes dicen
  -- "tests/unit/test_x.lua:4" en vez de una ruta absoluta truncada.
  local chunk, lerr
  local f = io.open(UNIT_DIR .. '/' .. file, 'r')
  if f then
    chunk, lerr = loadstring(f:read('*a'), '@tests/unit/' .. file)
    f:close()
  else
    lerr = 'no se puede leer tests/unit/' .. file
  end
  local ok, suite
  if chunk then
    ok, suite = xpcall(chunk, on_error)
  else
    ok, suite = false, lerr
  end

  if not ok or type(suite) ~= 'table' then
    total = total + 1
    fail(file .. ' (no se pudo cargar)', ok and 'el fichero no devuelve una tabla' or suite)
  else
    local names = sorted_test_names(suite)
    if #names == 0 then
      out('AVISO ' .. file .. ': no contiene funciones test_*')
    end
    for _, name in ipairs(names) do
      total = total + 1
      local label = file .. ' › ' .. name
      local test_ok, err = xpcall(suite[name], on_error, new_t())
      if test_ok then
        out('ok    ' .. label)
      else
        fail(label, err)
      end
    end
  end
end

out(('\n%d tests, %d %s'):format(total, failed, failed == 1 and 'fallo' or 'fallos'))
io.stdout:flush() -- os.exit no vacía el buffer: sin esto se pierde el resumen
os.exit(failed > 0 and 1 or 0)
