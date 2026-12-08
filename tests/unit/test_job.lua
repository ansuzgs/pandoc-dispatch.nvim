-- tests/unit/test_job.lua — especificación de job.run()
--
-- Lanza el pandoc falso (tests/bin/pandoc) y espera con vim.wait, que deja
-- correr el bucle de eventos: así se ejecutan los callbacks de vim.system y
-- los vim.schedule. Las reglas J1–J6 están en la cabecera de
-- lua/pandoc_dispatch/job.lua.
--
-- job es impuro: se carga con require, no con t.load_pure.

local job = require('pandoc_dispatch.job')

local WAIT_MS = 3000 -- tope para cualquier espera: un fallo no cuelga la suite

local function fake(t)
  return t.root .. '/tests/bin/pandoc'
end

-- Lanza el falso con args y env. Devuelve handle, err y un registro de las
-- llamadas a on_done (cuántas, con qué res y si fue en fast event).
local function start(t, args, env, extra_opts)
  local cmd = { fake(t) }
  vim.list_extend(cmd, args or {})
  local opts = vim.tbl_extend('force', { env = env }, extra_opts or {})

  local rec = { calls = 0 }
  local handle, err = job.run(cmd, opts, function(res)
    rec.calls = rec.calls + 1
    rec.res = res
    rec.fast = vim.in_fast_event()
  end)
  return handle, err, rec
end

local function wait_done(t, rec)
  local ok = vim.wait(WAIT_MS, function() return rec.calls > 0 end, 10)
  t.ok(ok, ('on_done no se llamó en %d ms'):format(WAIT_MS))
end

local function tmpdir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  return dir
end

local suite = {}

-- J2, J4 -----------------------------------------------------------------------
suite.test_01_exito_llama_a_on_done_una_sola_vez = function(t)
  local handle, err, rec = start(t, { '--to=html', '--', 'x.md' })
  t.eq(err, nil, 'error inesperado')
  t.ok(handle, 'run debe devolver el handle')

  wait_done(t, rec)
  vim.wait(100) -- margen por si llegara una segunda llamada
  t.eq(rec.calls, 1, 'on_done debe llamarse exactamente una vez')
  t.eq({ rec.res.code, rec.res.signal }, { 0, 0 })
end

-- J4 ---------------------------------------------------------------------------
suite.test_02_llegan_codigo_y_stderr = function(t)
  local _, _, rec = start(t, {}, {
    FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt',
    FAKE_PANDOC_CODE = '43',
  })
  wait_done(t, rec)
  t.eq(rec.res.code, 43)
  t.eq(rec.res.stderr, t.fixture('stderr/pdf_latex_43.txt'),
    'el stderr debe llegar completo')
end

-- J1 ---------------------------------------------------------------------------
suite.test_03_llegan_cwd_y_argv_con_espacios = function(t)
  local dir = tmpdir()
  local dump = dir .. '/argv.txt'
  local _, _, rec = start(t, { '--to=html', '--', 'mi informe.md' },
    { FAKE_PANDOC_ARGV = dump }, { cwd = dir })
  wait_done(t, rec)

  local got = vim.fn.readfile(dump)
  got[1] = vim.uv.fs_realpath(got[1])
  t.eq(got, { vim.uv.fs_realpath(dir), '--to=html', '--', 'mi informe.md' })
  vim.fn.delete(dir, 'rf')
end

-- J5 ---------------------------------------------------------------------------
suite.test_04_on_done_fuera_del_fast_event = function(t)
  local _, _, rec = start(t, {})
  wait_done(t, rec)
  t.eq(rec.fast, false,
    'on_done corrió en fast event: falta vim.schedule (daría E5560 al tocar la quickfix)')
end

-- J3 ---------------------------------------------------------------------------
suite.test_05_ejecutable_inexistente_devuelve_error = function(t)
  local rec = { calls = 0 }
  local ok, handle, err = pcall(job.run, { 'pandoc-que-no-existe', '--version' }, {},
    function() rec.calls = rec.calls + 1 end)

  t.ok(ok, 'run no debe lanzar error, sino devolver nil, err: ' .. tostring(handle))
  t.eq(handle, nil, 'no debe haber handle')
  t.ok(type(err) == 'string' and err:find('pandoc-que-no-existe', 1, true),
    'el error debería nombrar el ejecutable; fue: ' .. tostring(err))

  vim.wait(200)
  t.eq(rec.calls, 0, 'on_done no debe llamarse si el proceso no arrancó')
end

-- J1, J6 -------------------------------------------------------------------------
suite.test_06_timeout_llega_como_124_y_senal_15 = function(t)
  local t0 = vim.uv.hrtime()
  local _, _, rec = start(t, {}, { FAKE_PANDOC_SLEEP = '5' }, { timeout = 200 })
  wait_done(t, rec)
  local secs = (vim.uv.hrtime() - t0) / 1e9

  t.eq({ rec.res.code, rec.res.signal }, { 124, 15 })
  t.ok(secs < 1, ('el timeout de 200 ms tardó %.1f s'):format(secs))
end

-- J2, J6 -------------------------------------------------------------------------
suite.test_07_cancelar_con_el_handle = function(t)
  local t0 = vim.uv.hrtime()
  local handle, _, rec = start(t, {}, { FAKE_PANDOC_SLEEP = '5' })
  vim.wait(100)
  assert(handle):kill(15)
  wait_done(t, rec)
  local secs = (vim.uv.hrtime() - t0) / 1e9

  t.eq(rec.res.signal, 15)
  t.ok(secs < 1, ('cancelar tardó %.1f s'):format(secs))
end

-- J2 ---------------------------------------------------------------------------
suite.test_08_run_no_bloquea = function(t)
  local t0 = vim.uv.hrtime()
  local handle, _, rec = start(t, {}, { FAKE_PANDOC_SLEEP = '2' })
  local ms = (vim.uv.hrtime() - t0) / 1e6

  t.ok(ms < 100, ('run tardó %d ms en volver: ¿llama a :wait()?'):format(ms))
  t.eq(rec.calls, 0, 'on_done no puede haberse llamado aún')

  assert(handle):kill(15) -- no dejar el proceso vivo al acabar
  wait_done(t, rec)
end

return suite
