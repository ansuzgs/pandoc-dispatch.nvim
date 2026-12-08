-- tests/unit/test_init.lua — especificación de la cáscara (init.lua)
--
-- Paso 5a: construir la petición (pd.Request) a partir de un buffer.
--
--   I1  targets.lua expone M.readers: filetype de Neovim → reader de pandoc.
--       Como mínimo markdown, org, rst y tex (tex → latex).
--   I2  init.lua expone M._config con los valores por defecto:
--       cmd = 'pandoc', pdf_engine = 'xelatex', timeout = 120000, open = true.
--       (Es provisional: setup() llega en la fase 5. El _ indica "solo para
--       tests y para uso interno".)
--   I3  M._request_for(buf, target_id) → pd.Request | nil, err
--       - path: ruta absoluta del buffer; filetype: vim.bo[buf].filetype;
--         mode 'file'; toggles {}; pdf_engine de _config; readers del catálogo.
--   I4  Buffer sin nombre, o que no es un fichero (buftype ~= '') → nil, err.
--   I5  Si el buffer tiene cambios, se guarda antes (:update). Sin cambios,
--       no se escribe nada.
--   I6  Todo se hace sobre buf, aunque no sea el buffer actual.
--
-- Paso 5b: del buffer al comando, sin lanzarlo.
--
--   I7  M._command_for(buf, target_id) → pd.Command | nil, err
--       = _request_for + argv.build con el catálogo de targets.lua.
--   I8  cmd[1] es _config.cmd; el resto del argv no cambia.
--   I9  Los errores de _request_for y de argv.build se devuelven tal cual.
--
-- Paso 5c: lanzar el proceso desde M.run(target_id).
--
--   I10 M.run exporta el buffer ACTUAL: _command_for + job.run con el cwd
--       del comando y _config.timeout. Expone M._running (buf → handle).
--   I11 Mientras dura, M._running[buf] tiene el handle; al terminar (bien,
--       mal o por timeout) se quita.
--   I12 Si ya hay una exportación en ese buffer → vim.notify WARN que
--       menciona "curso", y no lanza otra.
--   I13 Error de _command_for → vim.notify ERROR con el prefijo
--       'pandoc-dispatch: ' y el mensaje; no lanza nada.
--   I14 Ejecutable inexistente → vim.notify ERROR que menciona checkhealth;
--       M._running queda vacío.
--
-- Los tests de 5c usan el pandoc falso: _config.cmd apunta a tests/bin/pandoc
-- y sus variables se ponen con vim.env (los procesos hijos heredan el entorno).

local pd = require('pandoc_dispatch')

-- Buffer asociado a un fichero real en un directorio temporal.
-- Devuelve buf, path y dir; se limpia con cleanup(buf, dir).
-- mtime (opcional): fecha de modificación que se fija ANTES de cargar.
local function file_buffer(name, lines, filetype, mtime)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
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
suite.test_5a_01_catalogo_tiene_readers = function(t)
  local catalog = t.load_pure('pandoc_dispatch.targets')
  t.ok(type(catalog.readers) == 'table', 'targets.lua debe exponer M.readers')
  for ft, reader in pairs({ markdown = 'markdown', org = 'org', rst = 'rst', tex = 'latex' }) do
    t.eq(catalog.readers[ft], reader, 'reader de ' .. ft)
  end
end

-- I2 ---------------------------------------------------------------------------
suite.test_5a_02_config_por_defecto = function(t)
  t.ok(type(pd._config) == 'table', 'init.lua debe exponer M._config')
  t.eq(
    { pd._config.cmd, pd._config.pdf_engine, pd._config.timeout, pd._config.open },
    { 'pandoc', 'xelatex', 120000, true }
  )
end

-- I3 ---------------------------------------------------------------------------
suite.test_5a_03_peticion_completa = function(t)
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
  })
  t.ok(req.path:sub(1, 1) == '/', 'la ruta debe ser absoluta')
  cleanup(buf, dir)
end

suite.test_5a_04_pdf_engine_sale_de_config = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = pd._config.pdf_engine
  pd._config.pdf_engine = 'lualatex'

  local req = pd._request_for(buf, 'pdf')
  pd._config.pdf_engine = before -- restaurar ANTES de comprobar
  cleanup(buf, dir)

  t.eq(req and req.pdf_engine, 'lualatex')
end

suite.test_5a_05_filetype_vacio_se_pasa_tal_cual = function(t)
  -- argv.build ya sabe qué hacer: sin --from (R4).
  local buf, _, dir = file_buffer('notas.txt', { 'hola' }, '')
  local req = pd._request_for(buf, 'html')
  cleanup(buf, dir)
  t.eq(req and req.filetype, '')
end

-- I4 ---------------------------------------------------------------------------
suite.test_5a_06_buffer_sin_nombre_es_error = function(t)
  local buf = vim.api.nvim_create_buf(true, false)
  local req, err = pd._request_for(buf, 'html')
  cleanup(buf)

  t.eq(req, nil, 'se esperaba un error, no una petición')
  t.ok(type(err) == 'string' and err:find('fichero'),
    'el error debería mencionar que no hay fichero; fue: ' .. tostring(err))
end

suite.test_5a_07_buffer_que_no_es_fichero_es_error = function(t)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, '/tmp/no-es-un-fichero.md')
  vim.bo[buf].buftype = 'nofile'
  local req, err = pd._request_for(buf, 'html')
  cleanup(buf)

  t.eq(req, nil, 'un buffer nofile no se puede exportar')
  t.ok(type(err) == 'string', 'debe devolver un mensaje de error')
end

-- I5 ---------------------------------------------------------------------------
suite.test_5a_08_buffer_modificado_se_guarda = function(t)
  local buf, path, dir = file_buffer('notas.md', { 'viejo' }, 'markdown')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'nuevo' })
  t.ok(vim.bo[buf].modified, 'precondición: el buffer debe estar modificado')

  pd._request_for(buf, 'html')
  local on_disk = vim.fn.readfile(path)
  local modified = vim.bo[buf].modified
  cleanup(buf, dir)

  t.eq(on_disk, { 'nuevo' }, 'pandoc leería la versión vieja del disco')
  t.eq(modified, false)
end

suite.test_5a_09_buffer_sin_cambios_no_se_escribe = function(t)
  -- El fichero nace con un mtime antiguo conocido: si _request_for escribiera
  -- sin cambios (:write en vez de :update), cambiaría.
  -- - No vale borrar el fichero: :update también escribe si no existe.
  -- - El mtime se fija ANTES de cargar: si cambia después, Neovim cree que
  --   alguien tocó el fichero por fuera y :write se niega a escribir.
  local buf, path, dir = file_buffer('notas.md', { 'hola' }, 'markdown', 1000000000)

  pd._request_for(buf, 'html')
  local mtime = vim.uv.fs_stat(path).mtime.sec
  cleanup(buf, dir)

  t.eq(mtime, 1000000000, 'escribió el fichero aunque el buffer no tenía cambios')
end

-- I6 ---------------------------------------------------------------------------
suite.test_5a_10_trabaja_sobre_buf_aunque_no_sea_el_actual = function(t)
  local buf, path, dir = file_buffer('otro.md', { 'viejo' }, 'markdown')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'nuevo' })
  local current = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(current) -- el actual es OTRO buffer, sin nombre

  local req, err = pd._request_for(buf, 'html')
  local on_disk = vim.fn.readfile(path)
  cleanup(buf, dir)
  cleanup(current)

  t.eq(err, nil, 'usó el buffer actual (sin nombre) en vez de buf')
  t.eq(req and req.path, path)
  t.eq(on_disk, { 'nuevo' }, 'guardó el buffer actual en vez de buf')
end

-- 5b ---------------------------------------------------------------------------

-- I7 ---------------------------------------------------------------------------
suite.test_5b_01_comando_completo = function(t)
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
suite.test_5b_02_cmd1_sale_de_config = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = pd._config.cmd
  pd._config.cmd = '/ruta/al/falso'

  local c = pd._command_for(buf, 'html')
  pd._config.cmd = before -- restaurar ANTES de comprobar
  cleanup(buf, dir)

  t.ok(c, 'se esperaba un comando')
  t.eq(c.cmd[1], '/ruta/al/falso')
  t.eq(vim.list_slice(c.cmd, 2),
    { '--from=markdown', '--to=html', '--output=notas.html', '--', 'notas.md' },
    'el resto del argv no debe cambiar')
end

-- I7 (cadena completa: _config → request → build) ------------------------------
suite.test_5b_03_pdf_engine_llega_al_argv = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = pd._config.pdf_engine
  pd._config.pdf_engine = 'lualatex'

  local c = pd._command_for(buf, 'pdf')
  pd._config.pdf_engine = before
  cleanup(buf, dir)

  t.ok(c, 'se esperaba un comando')
  t.ok(vim.tbl_contains(c.cmd, '--pdf-engine=lualatex'),
    'falta --pdf-engine=lualatex en: ' .. table.concat(c.cmd, ' '))
end

suite.test_5b_04_readers_del_catalogo_llegan_al_argv = function(t)
  local buf, _, dir = file_buffer('notas.org', { '* Hola' }, 'org')
  local c = pd._command_for(buf, 'html')
  cleanup(buf, dir)

  t.eq(c and c.cmd[2], '--from=org')
end

-- I9 ---------------------------------------------------------------------------
suite.test_5b_05_error_de_request_tal_cual = function(t)
  local buf = vim.api.nvim_create_buf(true, false)
  local c, err = pd._command_for(buf, 'html')
  local _, req_err = pd._request_for(buf, 'html')
  cleanup(buf)

  t.eq(c, nil, 'se esperaba un error, no un comando')
  t.eq(err, req_err, 'debe ser el mismo mensaje que da _request_for')
end

suite.test_5b_06_error_de_build_tal_cual = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local c, err = pd._command_for(buf, 'epub')
  cleanup(buf, dir)

  t.eq(c, nil, 'se esperaba un error, no un comando')
  t.ok(type(err) == 'string' and err:find('epub'),
    'el error de argv.build debería mencionar epub; fue: ' .. tostring(err))
end

-- 5c ---------------------------------------------------------------------------

local WAIT_MS = 3000

-- Ejecuta body(notes) con el pandoc falso configurado, las variables de env
-- puestas y vim.notify capturado en notes. Lo restaura TODO aunque body
-- falle, para no contaminar los tests que vienen detrás.
local function with_fake(t, env, body)
  local saved = { cmd = pd._config.cmd, timeout = pd._config.timeout, notify = vim.notify }
  local notes = {}
  pd._config.cmd = t.root .. '/tests/bin/pandoc'
  for k, v in pairs(env or {}) do
    vim.env[k] = v
  end
  ---@diagnostic disable-next-line: duplicate-set-field (sustituirlo es el objetivo)
  vim.notify = function(msg, level)
    notes[#notes + 1] = { msg = msg, level = level }
  end

  local ok, e = pcall(body, notes)

  vim.notify = saved.notify
  pd._config.cmd = saved.cmd
  pd._config.timeout = saved.timeout
  for k in pairs(env or {}) do
    vim.env[k] = nil
  end
  for buf, handle in pairs(pd._running or {}) do -- no dejar procesos vivos
    handle:kill(9)
    pd._running[buf] = nil
  end
  if not ok then
    error(e, 0) -- 0: el mensaje ya trae su posición
  end
end

-- Primera nota con ese nivel cuyo texto contiene pattern (texto literal).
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
suite.test_5c_01_registra_el_handle_y_lo_quita_al_terminar = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_SLEEP = '0.3' }, function()
    pd.run('html')
    t.ok(pd._running and pd._running[buf], 'M._running[buf] debe tener el handle mientras dura')
    t.ok(wait_free(buf), 'M._running[buf] no se quitó al terminar')
  end)
  cleanup(buf, dir)
end

-- I10 ---------------------------------------------------------------------------
suite.test_5c_02_el_proceso_recibe_cwd_y_argv = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)
  local dump = dir .. '/argv.txt'

  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    pd.run('html')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)

  local got = vim.fn.readfile(dump)
  got[1] = vim.uv.fs_realpath(got[1])
  local expected = { vim.uv.fs_realpath(dir), '--from=markdown', '--to=html', '--output=notas.html', '--', 'notas.md' }
  cleanup(buf, dir)
  t.eq(got, expected)
end

-- I12 ---------------------------------------------------------------------------
suite.test_5c_03_segunda_exportacion_rechazada = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function(notes)
    pd.run('html')
    local first = pd._running[buf]
    pd.run('html')

    t.ok(find_note(notes, vim.log.levels.WARN, 'curso'),
      'se esperaba un WARN que mencione "curso"; avisos: ' .. show(notes))
    t.ok(pd._running[buf] == first, 'la segunda llamada no debe sustituir el handle')
  end)
  cleanup(buf, dir)
end

-- I13 ---------------------------------------------------------------------------
suite.test_5c_04_error_de_command_for_se_notifica = function(t)
  local buf = vim.api.nvim_create_buf(true, false) -- sin nombre
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, {}, function(notes)
    pd.run('html')
    local _, expected = pd._command_for(buf, 'html')
    t.ok(find_note(notes, vim.log.levels.ERROR, 'pandoc-dispatch: ' .. expected),
      'se esperaba un ERROR "pandoc-dispatch: ' .. expected .. '"; avisos: ' .. show(notes))
    t.eq(pd._running[buf], nil, 'no debe registrar nada')
  end)
  cleanup(buf)
end

-- I14 ---------------------------------------------------------------------------
suite.test_5c_05_ejecutable_inexistente = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, {}, function(notes)
    pd._config.cmd = '/no/existe/pandoc' -- with_fake lo restaura
    pd.run('html')
    t.ok(find_note(notes, vim.log.levels.ERROR, 'checkhealth'),
      'se esperaba un ERROR que mencione checkhealth; avisos: ' .. show(notes))
    t.eq(next(pd._running), nil, 'M._running debe quedar vacío')
  end)
  cleanup(buf, dir)
end

-- I10 ---------------------------------------------------------------------------
suite.test_5c_06_timeout_de_config_llega_al_job = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    pd._config.timeout = 200 -- with_fake lo restaura
    local t0 = vim.uv.hrtime()
    pd.run('html')
    t.ok(wait_free(buf), 'no terminó: ¿se pasa _config.timeout a job.run?')
    local secs = (vim.uv.hrtime() - t0) / 1e9
    t.ok(secs < 1, ('con timeout de 200 ms tardó %.1f s'):format(secs))
  end)
  cleanup(buf, dir)
end

-- I11 ---------------------------------------------------------------------------
suite.test_5c_07_un_error_de_pandoc_tambien_libera = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)

  with_fake(t, { FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' }, function()
    pd.run('html')
    t.ok(wait_free(buf), 'tras un error, M._running[buf] debe quedar libre')
  end)
  cleanup(buf, dir)
end

return suite
