-- tests/unit/test_fake_pandoc.lua — especificación de tests/bin/pandoc
--
-- El pandoc falso sustituye al real en los tests de job.lua. Se controla
-- con variables de entorno:
--
--   FAKE_PANDOC_STDERR  fixture (relativo a tests/fixtures/) que copia a stderr
--   FAKE_PANDOC_STDOUT  fixture (relativo a tests/fixtures/) que copia a stdout
--   FAKE_PANDOC_LOG     fixture que copia a la ruta de --log=X (relativa a su cwd)
--   FAKE_PANDOC_CODE    código de salida (por defecto 0)
--   FAKE_PANDOC_SLEEP   segundos que duerme antes de salir (con exec)
--   FAKE_PANDOC_ARGV    fichero donde escribe el cwd y un argumento por línea
--   FAKE_PANDOC_FORMATS fixture para --list-output-formats (por defecto
--                       stdout/list_output_formats.txt, la salida real)
--   FAKE_PANDOC_COUNT   fichero al que añade una línea por cada
--                       --list-output-formats (para probar la caché)
--
-- Si sale con 0 y recibe --output=X, crea X (relativo a su cwd).
-- Con --version como primer argumento imprime 'pandoc 0.0-falso' y sale con 0
-- (lo usa :checkhealth).
-- Con --list-output-formats: cuenta, imprime el fixture de formatos y sale
-- con 0; con FAKE_PANDOC_CODE distinto de 0, sale con él sin stdout.
--
-- Estos tests NO son puros: lanzan procesos con vim.system.

local function fake(t)
  return t.root .. '/tests/bin/pandoc'
end

-- Lanza el pandoc falso y espera como mucho 5 s (un test colgado no debe
-- colgar la suite). Devuelve el vim.SystemCompleted.
local function run(t, args, env, cwd)
  local cmd = { fake(t) }
  vim.list_extend(cmd, args or {})
  return vim.system(cmd, { text = true, env = env, cwd = cwd }):wait(5000)
end

-- Directorio temporal propio; vim.fn.tempname() vive bajo el tmp de Neovim.
local function tmpdir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  return dir
end

local function read_lines(path)
  local f = assert(io.open(path, 'r'))
  local out = {}
  for l in f:lines() do
    out[#out + 1] = l
  end
  f:close()
  return out
end

local suite = {}

-- Va primero: si falla, el resto de fallos se explican solos.
suite.test_01_existe_y_es_ejecutable = function(t)
  t.ok(vim.fn.executable(fake(t)) == 1,
    'tests/bin/pandoc no existe o no es ejecutable (chmod +x)')
end

suite.test_02_sin_variables_sale_0_y_en_silencio = function(t)
  local r = run(t, { '--to=html', '--', 'x.md' })
  t.eq({ r.code, r.signal, r.stderr }, { 0, 0, '' })
end

suite.test_03_copia_el_fixture_exacto_a_stderr = function(t)
  local r = run(t, {}, {
    FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt',
    FAKE_PANDOC_CODE = '43',
  })
  t.eq(r.code, 43)
  t.eq(r.stderr, t.fixture('stderr/pdf_latex_43.txt'), 'el stderr debe ser el fixture byte a byte')
end

suite.test_04_codigo_sin_fixture = function(t)
  local r = run(t, {}, { FAKE_PANDOC_CODE = '47' })
  t.eq({ r.code, r.stderr }, { 47, '' })
end

suite.test_05_vuelca_cwd_y_argv_con_espacios = function(t)
  local dir = tmpdir()
  local dump = dir .. '/argv.txt'
  run(t, { '--to=html', '--', 'mi informe.md' }, { FAKE_PANDOC_ARGV = dump }, dir)

  local got = read_lines(dump)
  -- Comparamos rutas reales: /tmp podría ser un enlace simbólico.
  got[1] = vim.uv.fs_realpath(got[1])
  t.eq(got, { vim.uv.fs_realpath(dir), '--to=html', '--', 'mi informe.md' })
  vim.fn.delete(dir, 'rf')
end

suite.test_06_crea_la_salida_si_sale_0 = function(t)
  local dir = tmpdir()
  run(t, { '--to=html', '--output=mi salida.html', '--', 'x.md' }, nil, dir)
  t.ok(vim.uv.fs_stat(dir .. '/mi salida.html'), 'no creó --output relativo a su cwd')
  vim.fn.delete(dir, 'rf')
end

suite.test_07_no_crea_la_salida_si_falla = function(t)
  local dir = tmpdir()
  run(t, { '--output=x.pdf', '--', 'x.md' }, { FAKE_PANDOC_CODE = '43' }, dir)
  t.ok(not vim.uv.fs_stat(dir .. '/x.pdf'), 'creó la salida aunque salió con error')
  vim.fn.delete(dir, 'rf')
end

-- Sin exec, kill(15) mata al sh pero el sleep hijo sigue con el stderr
-- abierto, y vim.system espera a que acabe: la cancelación tardaría 5 s.
suite.test_08_kill_lo_termina_al_momento = function(t)
  local t0 = vim.uv.hrtime()
  local obj = vim.system({ fake(t) }, { text = true, env = { FAKE_PANDOC_SLEEP = '5' } })
  vim.wait(100)
  obj:kill(15)
  local r = obj:wait(5000)
  local secs = (vim.uv.hrtime() - t0) / 1e9

  t.eq(r.signal, 15)
  t.ok(secs < 1, ('kill tardó %.1f s: ¿falta el exec delante de sleep?'):format(secs))
end

-- El fixture se escribe ANTES de dormir: así un timeout también trae stderr.
suite.test_09_escribe_stderr_antes_de_dormir = function(t)
  local r = vim.system({ fake(t) }, {
    text = true,
    timeout = 300,
    env = { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDERR = 'stderr/pdf_motor_47.txt' },
  }):wait()
  t.eq({ r.code, r.signal }, { 124, 15 }, 'debería acabar por timeout')
  t.eq(r.stderr, t.fixture('stderr/pdf_motor_47.txt'))
end

-- Modo buffer (4.6): pandoc escribe el documento en stdout. También antes de
-- dormir, para que una exportación cancelada traiga stdout y se pueda
-- comprobar que no se usa.
suite.test_10_copia_el_fixture_exacto_a_stdout = function(t)
  local r = run(t, {}, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' })
  t.eq(r.code, 0)
  t.eq(r.stdout, t.fixture('stdout/html_basico.html'), 'el stdout debe ser el fixture byte a byte')
  t.eq(r.stderr, '', 'stdout no debe mezclarse con stderr')
end

suite.test_11_escribe_stdout_antes_de_dormir = function(t)
  local r = vim.system({ fake(t) }, {
    text = true,
    timeout = 300,
    env = { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' },
  }):wait()
  t.eq({ r.code, r.signal }, { 124, 15 }, 'debería acabar por timeout')
  t.eq(r.stdout, t.fixture('stdout/html_basico.html'))
end

-- :checkhealth (5.3) pide la versión.
suite.test_12_version = function(t)
  local r = run(t, { '--version' }, { FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' })
  t.eq({ r.code, r.stdout, r.stderr }, { 0, 'pandoc 0.0-falso\n', '' },
    '--version gana a cualquier variable: sale 0 y solo imprime la versión')
end

-- 6.1: el log JSON de pandoc. Se copia aunque el código no sea 0.
suite.test_13_copia_el_log = function(t)
  local dir = tmpdir()
  local r = run(t, { '--log=avisos.json', '--', 'doc.md' },
    { FAKE_PANDOC_LOG = 'log/html_avisos_0.json', FAKE_PANDOC_CODE = '43' }, dir)
  t.eq(r.code, 43)
  local f = io.open(dir .. '/avisos.json', 'rb')
  local got = f and f:read('*a')
  if f then f:close() end
  t.eq(got, t.fixture('log/html_avisos_0.json'), 'el log debe ser el fixture byte a byte')
end

-- 7.2: la lista de formatos de salida.
suite.test_14_lista_de_formatos = function(t)
  local dir = tmpdir()
  local count = dir .. '/n.txt'
  local r = run(t, { '--list-output-formats' }, { FAKE_PANDOC_COUNT = count })
  local bad = run(t, { '--list-output-formats' }, { FAKE_PANDOC_COUNT = count, FAKE_PANDOC_CODE = '3' })
  t.eq({ r.code, r.stdout }, { 0, t.fixture('stdout/list_output_formats.txt') })
  t.eq({ bad.code, bad.stdout }, { 3, '' })
  t.eq(#read_lines(count), 2, 'una línea por llamada')
end

return suite
