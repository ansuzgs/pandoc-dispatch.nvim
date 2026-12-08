-- tests/unit/test_init.lua — especificación de la cáscara (init.lua)
--
-- Paso 5a: construir la petición (pd.Request) a partir de un buffer.
--
--   I1  targets.lua expone M.readers: filetype de Neovim → reader de pandoc.
--       Como mínimo markdown, org, rst y tex (tex → latex).
--   I2  Valores por defecto (config.defaults, desde 5.2): cmd = 'pandoc',
--       pdf_engine = 'xelatex', timeout = 120000, open = true. Los tests
--       cambian la configuración con vim.g.pandoc_dispatch (set_cfg).
--   I3  M._request_for(buf, target_id) → pd.Request | nil, err
--       - path: ruta absoluta del buffer; filetype: vim.bo[buf].filetype;
--         mode 'file'; toggles {}; pdf_engine de la configuración; readers del catálogo.
--   I4  Buffer sin nombre, o que no es un fichero (buftype ~= '') → nil, err.
--   I5  Si el buffer tiene cambios, se guarda antes (:update). Sin cambios,
--       no se escribe nada.
--   I6  Todo se hace sobre buf, aunque no sea el buffer actual.
--
-- Paso 5b: del buffer al comando, sin lanzarlo.
--
--   I7  M._command_for(buf, target_id) → pd.Command | nil, err
--       = _request_for + argv.build con el catálogo de targets.lua.
--   I8  cmd[1] es cmd de la configuración; el resto del argv no cambia.
--   I9  Los errores de _request_for y de argv.build se devuelven tal cual.
--
-- Paso 5c: lanzar el proceso desde M.run(target_id).
--
--   I10 M.run exporta el buffer ACTUAL: _command_for + job.run con el cwd
--       del comando y timeout de la configuración. Expone M._running (buf → handle).
--   I11 Mientras dura, M._running[buf] tiene el handle; al terminar (bien,
--       mal o por timeout) se quita.
--   I12 Si ya hay una exportación en ese buffer → vim.notify WARN que
--       menciona "curso", y no lanza otra.
--   I13 Error de _command_for → vim.notify ERROR con el prefijo
--       'pandoc-dispatch: ' y el mensaje; no lanza nada.
--   I14 Ejecutable inexistente → vim.notify ERROR que menciona checkhealth;
--       M._running queda vacío.
--
-- Los tests de 5c usan el pandoc falso: cmd de la configuración apunta a tests/bin/pandoc
-- y sus variables se ponen con vim.env (los procesos hijos heredan el entorno).
--
-- Paso 5d: progreso con nvim_echo({…}, …, { kind = 'progress' }).
--
--   I15 Al lanzar: status 'running', texto '<target>: exportando…',
--       id 'pandoc_dispatch.<buf>', title 'pandoc', source 'pandoc_dispatch'.
--   I16 Al terminar, el MISMO id pasa a 'success' (diagnose ok) o 'failed',
--       con texto '<target>: <summary de diagnose>'. Cancelado → 'failed'.
--   I17 Si la exportación no arranca, no hay ningún mensaje de progreso.
--   I18 El aviso provisional "terminado" de 5c desaparece.
--
-- Los tests de 5d escuchan el autocomando Progress (pattern = source).
--
-- Paso 5e: quickfix y abrir el resultado (en finish).
--
--   I19 Con items, la quickfix se titula 'pandoc: <target>'. Los items E y W
--       llevan el documento de entrada como fichero; los de contexto
--       (type '') no llevan fichero.
--   I20 Si la lista actual es nuestra (título 'pandoc: …') se reemplaza; si
--       es de otro (:grep, LSP…) se crea una nueva y la suya queda en la pila.
--       Éxito sin items: nuestra lista se vacía; una ajena no se toca.
--   I21 Error o timeout: se abre la ventana de quickfix SIN quitar el foco.
--       Avisos: no se abre.
--   I22 Cancelado: la quickfix no se toca.
--   I23 Éxito, con output y open de la configuración → vim.ui.open(output). Nunca si
--       hay error o open = false.
--   I24 Si vim.ui.open devuelve error → vim.notify WARN con ese error.
--
-- with_fake pone open de la configuración = false: ningún test lanza xdg-open de verdad.
-- Los de I23/I24 sustituyen vim.ui.open por una función que registra.
--
-- Paso 5f: M.cancel() (:PandocDispatch cancel).
--
--   I25 Cancela (kill 15) la exportación del buffer ACTUAL; las de otros
--       buffers siguen. El resto lo hacen job, diagnose y finish.
--   I26 Sin exportación en ese buffer → vim.notify INFO que dice "no hay".
--   I27 cancel NO libera M._running[buf]: solo lo hace el on_done. Si no,
--       un run inmediato lanzaría otro proceso y el on_done tardío del
--       cancelado borraría el handle del nuevo.
--   I28 Cancelar dos veces seguidas no lanza error.
--
-- Paso 4.5: el menú llama a M.run con modo y conmutadores.
--
--   I29 _request_for(buf, target_id, opts) y _command_for(…, opts): opts =
--       { mode = 'file'|'buffer', toggles }. Sin opts, 'file' y {}. Los
--       conmutadores se COPIAN al request.
--   I30 M.run(target_id, opts), opts = { mode, toggles }. Los conmutadores
--       llegan al argv de pandoc.
--   I31 Abrir el resultado: mode 'open' → siempre; 'file' → nunca; sin
--       mode → lo que diga open de la configuración (el valor por defecto).
--   I32 Modo desconocido → ERROR "modo desconocido" y ningún proceso.
--   I33 M.open() abre el menú (ui.open) y sus acciones van a M.run
--       (run) o M.repeat_last (repeat). Desde 7.4 '?' es una pantalla del
--       menú: ni acción ni aviso. :PandocDispatch sin argumentos abre el menú.
--
-- Paso 4.6: modo buffer (el stdout de pandoc a un buffer).
--
--   B1  mode 'buffer' → argv en modo buffer (sin --output). Nunca vim.ui.open.
--   B2  Si sale bien (diagnose ok), el stdout va al buffer
--       'pandoc://<target>/<nombre del documento>'.
--   B3  buftype=nofile, swapfile=false, bufhidden=hide; filetype el de la
--       extensión del destino (vim.filetype.match): html, markdown para gfm…
--   B4  Líneas = stdout partido por '\n', sin la vacía final. Modificable,
--       y queda como no modificado.
--   B5  Si el buffer no se ve, split vertical a la derecha. Si ya se ve, no
--       se abre otra ventana. El foco se queda en el documento.
--   B6  Exportar otra vez reutiliza el buffer y reemplaza su contenido.
--   B7  Error o cancelación: ni buffer ni ventana (la quickfix, como en file).
--
-- Paso 5.1: estado por buffer y repeat_last.
--
--   S1  Cuando M.run LANZA el proceso guarda M._last[buf] = { target, mode,
--       toggles }. Si no llega a lanzarse (en curso, modo inválido, error de
--       argv, pandoc no encontrado) no se guarda nada.
--   S2  M.open abre el menú con los conmutadores guardados del buffer ({} si no
--       hay).
--   S3  M.run sin opts.toggles usa los conmutadores guardados del buffer.
--   S4  M.repeat_last() = M.run(target, { mode, toggles }) con lo guardado
--       del buffer ACTUAL, sin abrir el menú.
--   S5  Sin nada guardado → vim.notify INFO "no hay ninguna exportación
--       anterior…", y ningún proceso.
--   S6  Lo guardado es una COPIA: modificar después la tabla de conmutadores
--       que se pasó no lo cambia.
--   S7  Cada buffer tiene lo suyo.
--
-- Paso 5.2: la configuración sale de config.get() (vim.g.pandoc_dispatch).
--
--   K1  cmd, pdf_engine, timeout, open y readers de vim.g llegan al comando
--       y al job.
--   K2  Los destinos y conmutadores de vim.g se usan en el menú, en argv y en
--       el modo buffer: un destino nuevo se exporta con su tecla.
--   K3  Configuración inválida → vim.notify ERROR "configuración inválida: …"
--       con la ruta del campo; ni proceso ni menú.
--
-- Paso 6.1: posiciones en la quickfix.
--
--   G1  Cada exportación pasa --log=<temporal>.json (argv R12), un fichero
--       nuevo por exportación.
--   G2  Al terminar, init lee ese log, lo decodifica (vim.json.decode), lo
--       BORRA y se lo da a diagnose.parse(res, log). Sin log, o con un log
--       que no es JSON, log = nil: nunca un error.
--   G3  Un item con source va a <cwd del comando>/<source>, con lnum y col.
--       Sin source, como antes: el documento (E y W) o nada (contexto).
--
-- Paso 6.2: errores de LaTeX.
--
--   X6  Las acciones (type 'I') no llevan fichero: no apuntan a una línea.
--
-- Paso 7.1: defaults files.
--
--   F1  Si el destino lleva defaults, _request_for busca el fichero con
--       defaults.candidates(nombre, carpeta del documento,
--       { XDG_DATA_HOME = $XDG_DATA_HOME, HOME = $HOME }); el primero que se
--       puede leer manda. req.provides = { citeproc = true } si
--       defaults.provides_citeproc(texto); si no (o no hay fichero, o el
--       destino no lleva defaults), req.provides = {}.
--   F2  Que el fichero no exista no es un error del plugin: se lanza pandoc
--       igual, y su error (D14) dice qué falta.
--   F3  El menú pinta en gris (Inapt) el conmutador que trae el perfil del
--       destino elegido, buscado desde la carpeta del buffer actual.
--
-- Paso 7.2: los formatos del pandoc instalado.
--
--   W3  M.output_formats(cmd) → set | nil, err. Lanza
--       '<cmd> --list-output-formats' (síncrono, 5 s como mucho) la primera
--       vez por cada cmd y guarda el conjunto (formats.parse) en
--       M._formats[cmd] (la MISMA tabla siempre, para los tests). Si falla
--       (no ejecutable, código ≠ 0, tiempo agotado) → nil y un mensaje que
--       dice qué pasó, y no se guarda: la siguiente llamada lo reintenta.
--
-- Paso 7.3: la 'x' del menú, otro formato.
--
--   O5  M.run(target_id, opts) acepta opts.target (un pd.Target, el de
--       formats.target_for): vale para ESA exportación, como si estuviera en
--       el catálogo, sin cambiar la configuración. last[buf] lo guarda
--       (last[buf].target_def), así que repeat_last repite el mismo formato.
--   O6  La acción 'other' del menú: output_formats(cfg.cmd); si falla, ERROR
--       con el motivo y nada más. Si no, vim.ui.select(formatos ordenados,
--       { prompt = 'Formato de salida' }, …). Cancelar (nil) no hace nada;
--       elegir f → M.run('x:' .. f, { target = formats.target_for(f),
--       toggles = los de la acción }) (sin mode: manda el open de la config).

local pd = require('pandoc_dispatch')

-- Cambia una clave de vim.g.pandoc_dispatch. vim.g devuelve COPIAS:
-- vim.g.pandoc_dispatch.open = false no haría nada; hay que reasignar la
-- tabla entera.
local function set_cfg(key, value)
  local g = vim.g.pandoc_dispatch or {}
  g[key] = value
  vim.g.pandoc_dispatch = g
end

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

-- El argv sin --log=…: desde 6.1 cada exportación lleva un log temporal
-- distinto, que no forma parte de lo que se compara.
local function without_log(argv)
  if not argv then
    return nil
  end
  return vim.tbl_filter(function(a)
    return not a:find('^%-%-log=')
  end, argv)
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
  local defaults = require('pandoc_dispatch.config').defaults
  t.eq(
    { defaults.cmd, defaults.pdf_engine, defaults.timeout, defaults.open },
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
    provides = {}, -- 7.1 (F1): html no lleva defaults
  })
  t.ok(req.path:sub(1, 1) == '/', 'la ruta debe ser absoluta')
  cleanup(buf, dir)
end

suite.test_5a_04_pdf_engine_sale_de_config = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = vim.g.pandoc_dispatch
  set_cfg('pdf_engine', 'lualatex')

  local req = pd._request_for(buf, 'pdf')
  vim.g.pandoc_dispatch = before -- restaurar ANTES de comprobar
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
  local before = vim.g.pandoc_dispatch
  set_cfg('cmd', '/ruta/al/falso')

  local c = pd._command_for(buf, 'html')
  vim.g.pandoc_dispatch = before -- restaurar ANTES de comprobar
  cleanup(buf, dir)

  t.ok(c, 'se esperaba un comando')
  t.eq(c.cmd[1], '/ruta/al/falso')
  t.eq(vim.list_slice(c.cmd, 2),
    { '--from=markdown', '--to=html', '--output=notas.html', '--', 'notas.md' },
    'el resto del argv no debe cambiar')
end

-- I7 (cadena completa: configuración → request → build) ------------------------------
suite.test_5b_03_pdf_engine_llega_al_argv = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local before = vim.g.pandoc_dispatch
  set_cfg('pdf_engine', 'lualatex')

  local c = pd._command_for(buf, 'pdf')
  vim.g.pandoc_dispatch = before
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
-- puestas, open = false (nada de xdg-open en los tests) y vim.notify
-- capturado en notes. Lo restaura TODO aunque body falle, para no
-- contaminar los tests que vienen detrás.
local function with_fake(t, env, body)
  local saved = { g = vim.g.pandoc_dispatch, notify = vim.notify }
  local notes = {}
  set_cfg('cmd', t.root .. '/tests/bin/pandoc')
  set_cfg('open', false)
  for k, v in pairs(env or {}) do
    vim.env[k] = v
  end
  ---@diagnostic disable-next-line: duplicate-set-field (sustituirlo es el objetivo)
  vim.notify = function(msg, level)
    notes[#notes + 1] = { msg = msg, level = level }
  end

  local ok, e = pcall(body, notes)

  -- No dejar procesos vivos, y esperar a que SU on_done los quite de
  -- _running: si no, su callback llegaría durante el test siguiente (y desde
  -- 5d, con un evento Progress que ese test recogería). Va ANTES de
  -- restaurar: ese on_done tardío debe ver todavía open = false.
  for _, handle in pairs(pd._running or {}) do
    handle:kill(9)
  end
  vim.wait(WAIT_MS, function() return next(pd._running or {}) == nil end, 10)

  vim.notify = saved.notify
  vim.g.pandoc_dispatch = saved.g
  for k in pairs(env or {}) do
    vim.env[k] = nil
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

  local got = assert(without_log(vim.fn.readfile(dump))) -- el --log lo comprueba 6.1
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
    set_cfg('cmd', '/no/existe/pandoc') -- with_fake lo restaura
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
    set_cfg('timeout', 200) -- with_fake lo restaura
    local t0 = vim.uv.hrtime()
    pd.run('html')
    t.ok(wait_free(buf), 'no terminó: ¿se pasa timeout de la configuración a job.run?')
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

-- 5d ---------------------------------------------------------------------------

-- Como with_fake, pero además recoge los eventos Progress de pandoc_dispatch
-- en events ({ id, status, title, text }). El autocomando se borra siempre.
local function with_progress(t, env, body)
  local events = {}
  local group = vim.api.nvim_create_augroup('test_pandoc_dispatch_progress', { clear = true })
  vim.api.nvim_create_autocmd('Progress', {
    group = group,
    pattern = 'pandoc_dispatch',
    callback = function(ev)
      events[#events + 1] = {
        id = ev.data.id,
        status = ev.data.status,
        title = ev.data.title,
        text = table.concat(ev.data.text or {}),
      }
    end,
  })

  local ok, e = pcall(with_fake, t, env, function(notes)
    body(events, notes)
  end)
  vim.api.nvim_del_augroup_by_id(group)
  if not ok then
    error(e, 0)
  end
end

-- Exporta buf a html con env y devuelve los eventos de progreso y las notas.
local function export_and_wait(t, buf, env)
  local events, notes
  with_progress(t, env, function(ev, n)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.ok(wait_free(buf), 'la exportación no terminó')
    events, notes = ev, n
  end)
  return events, notes
end

-- Comprueba un final: dos eventos, mismo id, status y texto esperados.
local function check_final(t, events, buf, status, text)
  t.eq(#events, 2, 'se esperaban 2 eventos (running y final): ' .. show(events))
  t.eq(events[2], { id = 'pandoc_dispatch.' .. buf, status = status, title = 'pandoc', text = text })
end

-- I15 ---------------------------------------------------------------------------
suite.test_5d_01_running_al_lanzar = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_progress(t, { FAKE_PANDOC_SLEEP = '0.3' }, function(events)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.eq(events[1], {
      id = 'pandoc_dispatch.' .. buf, status = 'running', title = 'pandoc', text = 'html: exportando…',
    })
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  cleanup(buf, dir)
end

-- I16 ---------------------------------------------------------------------------
suite.test_5d_02_exito_mismo_id = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events = export_and_wait(t, buf, {})
  cleanup(buf, dir)
  check_final(t, events, buf, 'success', 'html: ok')
end

suite.test_5d_03_exito_con_avisos = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events = export_and_wait(t, buf, { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt' })
  cleanup(buf, dir)
  check_final(t, events, buf, 'success', 'html: 1 aviso')
end

suite.test_5d_04_error_de_latex = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events = export_and_wait(t, buf, {
    FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt',
  })
  cleanup(buf, dir)
  check_final(t, events, buf, 'failed', 'html: falta footnote.sty')
end

suite.test_5d_05_timeout = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_progress(t, { FAKE_PANDOC_SLEEP = '5' }, function(ev)
    set_cfg('timeout', 200) -- with_fake lo restaura
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.ok(wait_free(buf), 'no terminó por timeout')
    events = ev
  end)
  cleanup(buf, dir)
  check_final(t, events, buf, 'failed', 'html: tiempo agotado')
end

suite.test_5d_06_cancelado_es_failed = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local events
  with_progress(t, { FAKE_PANDOC_SLEEP = '5' }, function(ev)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    assert(pd._running[buf]):kill(15)
    t.ok(wait_free(buf), 'no terminó al cancelar')
    events = ev
  end)
  cleanup(buf, dir)
  check_final(t, events, buf, 'failed', 'html: cancelado')
end

-- I17 ---------------------------------------------------------------------------
suite.test_5d_07_sin_progreso_si_no_arranca = function(t)
  local unnamed = vim.api.nvim_create_buf(true, false)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_progress(t, {}, function(events)
    vim.api.nvim_set_current_buf(unnamed)
    pd.run('html') -- buffer sin fichero

    set_cfg('cmd', '/no/existe/pandoc') -- with_fake lo restaura
    vim.api.nvim_set_current_buf(buf)
    pd.run('html') -- ejecutable inexistente

    vim.wait(100)
    t.eq(events, {}, 'no debe haber progreso si la exportación no arranca')
  end)
  cleanup(unnamed)
  cleanup(buf, dir)
end

-- I15 (un id por buffer) --------------------------------------------------------
suite.test_5d_08_dos_buffers_dos_ids = function(t)
  local b1, _, d1 = file_buffer('uno.md', { '# Uno' }, 'markdown')
  local b2, _, d2 = file_buffer('dos.md', { '# Dos' }, 'markdown')

  with_progress(t, { FAKE_PANDOC_SLEEP = '0.3' }, function(events)
    vim.api.nvim_set_current_buf(b1)
    pd.run('html')
    vim.api.nvim_set_current_buf(b2)
    pd.run('html')

    t.eq(#events, 2, 'se esperaban dos running: ' .. show(events))
    t.ok(events[1].id ~= events[2].id, 'dos buffers no pueden compartir id: ' .. show(events))
    t.ok(wait_free(b1) and wait_free(b2), 'las exportaciones no terminaron')
  end)
  cleanup(b1, d1)
  cleanup(b2, d2)
end

-- I18 ---------------------------------------------------------------------------
suite.test_5d_09_sin_aviso_provisional = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes = export_and_wait(t, buf, {})
  cleanup(buf, dir)
  t.eq(notes, {}, 'el progreso sustituye a los avisos: ' .. show(notes))
end

-- 5e ---------------------------------------------------------------------------

local LATEX_43 = { FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' }
local AVISO = { FAKE_PANDOC_STDERR = 'stderr/html_aviso_0.txt' }

-- Quickfix vacía (sin listas en la pila) y ventana cerrada.
local function reset_qf()
  vim.cmd('cclose')
  vim.fn.setqflist({}, 'f')
end

-- Una lista ajena, como la que dejaría :grep.
local function foreign_list()
  vim.fn.setqflist({}, ' ', { title = 'grep', items = { { filename = '/tmp/x.c', lnum = 1, text = 'hit' } } })
end

local function qf_title()
  return vim.fn.getqflist({ title = 0 }).title
end

local function qf_stack_size()
  return vim.fn.getqflist({ nr = '$' }).nr
end

local function qf_window_open()
  return vim.fn.getqflist({ winid = 0 }).winid ~= 0
end

-- Exporta buf a html (el pandoc falso con env) dentro de with_fake y espera.
-- Si open_result se pasa, sustituye vim.ui.open por una función que guarda
-- las rutas en opened y devuelve open_result (p. ej. { nil, 'error' }).
local function export5e(t, buf, env, open_result)
  local opened = {}
  local notes
  local real_open = vim.ui.open
  local ok, e = pcall(with_fake, t, env, function(n)
    notes = n
    if open_result then
      set_cfg('open', true) -- with_fake lo restaura
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.open = function(path)
        opened[#opened + 1] = path
        return open_result[1], open_result[2]
      end
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  vim.ui.open = real_open
  if not ok then
    error(e, 0)
  end
  return opened, notes
end

-- I19 ---------------------------------------------------------------------------
suite.test_5e_01_error_rellena_la_quickfix = function(t)
  reset_qf()
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)

  local items = vim.fn.getqflist()
  local title = qf_title()
  reset_qf()
  cleanup(buf, dir)

  t.eq(title, 'pandoc: html')
  t.ok(#items > 1, 'se esperaban varios items (E y contexto): ' .. show(items))
  t.eq({ items[1].type, items[1].text }, { 'E', "LaTeX Error: File `footnote.sty' not found." })
  -- Por número de buffer, no por nombre: nvim_buf_get_name(0) sería el
  -- buffer ACTUAL (el documento) y daría bien aunque no hubiera fichero.
  t.eq(items[1].bufnr, buf, 'el item E debe apuntar al documento (' .. path .. ')')
end

-- I21 ---------------------------------------------------------------------------
suite.test_5e_02_error_abre_la_ventana_sin_quitar_el_foco = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)
  local win = vim.api.nvim_get_current_win()
  export5e(t, buf, LATEX_43)

  local opened = qf_window_open()
  local current = vim.api.nvim_get_current_win()
  reset_qf()
  cleanup(buf, dir)

  t.ok(opened, 'con un error, la ventana de quickfix debe abrirse')
  t.eq(current, win, 'abrir la quickfix no debe mover el cursor (falta :wincmd p)')
end

-- I19 ---------------------------------------------------------------------------
suite.test_5e_03_contexto_sin_fichero = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)

  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  -- Sin esto, con la quickfix vacía el bucle no comprobaría nada.
  t.ok(#items > 1, 'se esperaban items de contexto: ' .. show(items))
  -- Desde 6.2 hay también acciones (type 'I'): las comprueba 62_01.
  for i = 2, #items do
    if items[i].type ~= 'I' then
      t.eq({ items[i].type, items[i].bufnr }, { '', 0 },
        ('el item %d es contexto: sin tipo ni fichero'):format(i))
    end
  end
end

-- I19, I21 ----------------------------------------------------------------------
suite.test_5e_04_avisos_sin_abrir_la_ventana = function(t)
  reset_qf()
  local buf, path, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, AVISO)

  local items = vim.fn.getqflist()
  local opened = qf_window_open()
  reset_qf()
  cleanup(buf, dir)

  t.eq(#items, 1, 'un aviso, un item: ' .. show(items))
  t.eq({ items[1].type, items[1].bufnr }, { 'W', buf }, 'el aviso debe apuntar al documento (' .. path .. ')')
  t.ok(not opened, 'los avisos no deben abrir la ventana')
end

-- I20 ---------------------------------------------------------------------------
suite.test_5e_05_exito_no_toca_una_lista_ajena = function(t)
  reset_qf()
  foreign_list()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, {})

  local got = { qf_title(), qf_stack_size(), #vim.fn.getqflist() }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'grep', 1, 1 }, 'un éxito limpio no debe tocar la lista de :grep')
end

suite.test_5e_06_exito_vacia_nuestra_lista = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43) -- deja nuestra lista con errores
  export5e(t, buf, {})       -- y ahora sale bien

  local got = { qf_title(), qf_stack_size(), #vim.fn.getqflist() }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'pandoc: html', 1, 0 }, 'los errores viejos no deben quedarse en la quickfix')
end

suite.test_5e_07_error_respeta_una_lista_ajena = function(t)
  reset_qf()
  foreign_list()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)

  local got = { qf_title(), qf_stack_size(), vim.fn.getqflist({ nr = 1, title = 0 }).title }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'pandoc: html', 2, 'grep' }, 'la lista de :grep debe quedar debajo en la pila')
end

-- I22 ---------------------------------------------------------------------------
suite.test_5e_08_cancelado_no_toca_la_quickfix = function(t)
  reset_qf()
  foreign_list()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    vim.wait(100)
    assert(pd._running[buf]):kill(15)
    t.ok(wait_free(buf), 'no terminó al cancelar')
  end)

  local got = { qf_title(), qf_stack_size(), qf_window_open() }
  reset_qf()
  cleanup(buf, dir)

  t.eq(got, { 'grep', 1, false }, 'cancelar no debe tocar la quickfix')
end

-- I23 ---------------------------------------------------------------------------
suite.test_5e_09_exito_abre_el_resultado = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = export5e(t, buf, {}, { {}, nil })
  cleanup(buf, dir)

  t.eq(opened, { dir .. '/notas.html' })
end

suite.test_5e_10_no_abre_si_hay_error = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = export5e(t, buf, LATEX_43, { {}, nil })
  reset_qf()
  cleanup(buf, dir)

  t.eq(opened, {}, 'con error no hay nada que abrir')
end

suite.test_5e_11_no_abre_si_open_es_false = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = {}
  local real_open = vim.ui.open
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.open = function(path)
    opened[#opened + 1] = path
    return {}, nil
  end
  local ok, e = pcall(export5e, t, buf, {}) -- with_fake deja open = false
  vim.ui.open = real_open
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end

  t.eq(opened, {}, 'con open = false no se abre nada')
end

-- I24 ---------------------------------------------------------------------------
suite.test_5e_12_error_al_abrir_se_avisa = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes = export5e(t, buf, {}, { nil, 'xdg-open no encontrado' })
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.WARN, 'xdg-open no encontrado'),
    'se esperaba un WARN con el error de vim.ui.open; avisos: ' .. show(notes))
end

-- 5f ---------------------------------------------------------------------------

local SLEEP = { FAKE_PANDOC_SLEEP = '5' }

-- I25 ---------------------------------------------------------------------------
suite.test_5f_01_cancela_la_del_buffer_actual = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local secs
  local events
  with_progress(t, SLEEP, function(ev)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local t0 = vim.uv.hrtime()
    pd.cancel()
    t.ok(wait_free(buf), 'la exportación no terminó tras cancel')
    secs = (vim.uv.hrtime() - t0) / 1e9
    events = ev
  end)
  cleanup(buf, dir)

  t.ok(secs < 1, ('cancelar tardó %.1f s'):format(secs))
  check_final(t, events, buf, 'failed', 'html: cancelado')
end

-- I26 ---------------------------------------------------------------------------
suite.test_5f_02_sin_exportacion_avisa = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local ok, e
  with_fake(t, {}, function(notes)
    vim.api.nvim_set_current_buf(buf)
    ok, e = pcall(pd.cancel)
    t.ok(ok, 'cancel sin exportación no debe lanzar error: ' .. tostring(e))
    t.ok(find_note(notes, vim.log.levels.INFO, 'no hay'),
      'se esperaba un INFO que diga "no hay"; avisos: ' .. show(notes))
  end)
  cleanup(buf, dir)
end

-- I25 ---------------------------------------------------------------------------
suite.test_5f_03_no_toca_otros_buffers = function(t)
  local b1, _, d1 = file_buffer('uno.md', { '# Uno' }, 'markdown')
  local b2, _, d2 = file_buffer('dos.md', { '# Dos' }, 'markdown')

  with_fake(t, SLEEP, function()
    vim.api.nvim_set_current_buf(b1)
    pd.run('html')
    vim.api.nvim_set_current_buf(b2)
    pd.run('html')

    pd.cancel() -- en b2
    t.ok(wait_free(b2), 'la de b2 debía cancelarse')
    vim.wait(200)
    t.ok(pd._running[b1] ~= nil, 'la de b1 no debía cancelarse')
  end) -- with_fake mata la de b1 al salir
  cleanup(b1, d1)
  cleanup(b2, d2)
end

-- I27 ---------------------------------------------------------------------------
suite.test_5f_04_solo_on_done_libera = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_fake(t, SLEEP, function(notes)
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local first = pd._running[buf]
    pd.cancel()

    -- Sin dar vuelta al bucle de eventos: el on_done aún no ha podido llegar.
    t.ok(pd._running[buf] == first, 'cancel no debe liberar _running: lo hace on_done')
    pd.run('html') -- inmediato: debe rechazarse, el proceso viejo aún muere
    t.ok(find_note(notes, vim.log.levels.WARN, 'curso'),
      'un run justo tras cancel debía rechazarse; avisos: ' .. show(notes))

    t.ok(wait_free(buf), 'on_done debía liberar el buffer')
  end)
  cleanup(buf, dir)
end

-- I28 ---------------------------------------------------------------------------
suite.test_5f_05_cancelar_dos_veces = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')

  with_fake(t, SLEEP, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local ok, e = pcall(function()
      pd.cancel()
      pd.cancel()
    end)
    t.ok(ok, 'cancelar dos veces no debe lanzar error: ' .. tostring(e))
    t.ok(wait_free(buf), 'no terminó')
  end)
  cleanup(buf, dir)
end

-- I25 (de punta a punta: subcomando → M.cancel) --------------------------------
suite.test_5f_06_subcomando_cancel = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local secs

  with_fake(t, SLEEP, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html')
    local t0 = vim.uv.hrtime()
    pd.command({ 'cancel' })
    t.ok(wait_free(buf), 'el subcomando cancel no canceló')
    secs = (vim.uv.hrtime() - t0) / 1e9
  end)
  cleanup(buf, dir)

  t.ok(secs < 1, ('cancelar tardó %.1f s'):format(secs))
end

-- 4.5 --------------------------------------------------------------------------

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end

local function float_count()
  local n = 0
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      n = n + 1
    end
  end
  return n
end

-- Exporta buf a html con M.run(target, opts) y el pandoc falso. config_open
-- fija open de la configuración. Devuelve las rutas abiertas, los avisos y el argv que
-- recibió pandoc (nil si no se lanzó).
local function run45(t, buf, target, opts, config_open)
  local dir = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ':h')
  local dump = dir .. '/argv45.txt'
  local opened, notes = {}, nil
  local real_open = vim.ui.open
  local ok, e = pcall(with_fake, t, { FAKE_PANDOC_ARGV = dump }, function(n)
    notes = n
    set_cfg('open', config_open) -- with_fake lo restaura
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.open = function(path)
      opened[#opened + 1] = path
      return {}, nil
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run(target, opts)
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  vim.ui.open = real_open
  if not ok then
    error(e, 0)
  end
  local argv = vim.fn.filereadable(dump) == 1 and vim.fn.readfile(dump) or nil
  return opened, notes, argv
end

local function has(list, value)
  return vim.tbl_contains(list or {}, value)
end

-- I29 ---------------------------------------------------------------------------
suite.test_45_01_request_con_modo_y_conmutadores = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local toggles = { toc = true }
  local req, err = pd._request_for(buf, 'html', { mode = 'buffer', toggles = toggles })
  toggles.toc = false -- modificar el original después
  cleanup(buf, dir)

  t.eq(err, nil, 'error inesperado')
  t.eq({ req.mode, req.toggles }, { 'buffer', { toc = true } },
    'el request debe llevar el modo y una COPIA de los conmutadores')
end

suite.test_45_02_command_for_pasa_los_conmutadores = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local c = pd._command_for(buf, 'html', { mode = 'file', toggles = { toc = true } })
  cleanup(buf, dir)

  t.ok(c and has(c.cmd, '--toc'), 'el comando debe llevar --toc: ' .. vim.inspect(c))
end

-- I30 ---------------------------------------------------------------------------
suite.test_45_03_run_lleva_los_conmutadores_a_pandoc = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, _, argv = run45(t, buf, 'html', { mode = 'file', toggles = { toc = true, number_sections = true } }, false)
  cleanup(buf, dir)

  t.ok(has(argv, '--toc') and has(argv, '--number-sections'),
    'pandoc debe recibir --toc y --number-sections: ' .. vim.inspect(argv))
end

-- I31 ---------------------------------------------------------------------------
suite.test_45_04_open_abre_aunque_config_diga_que_no = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = run45(t, buf, 'html', { mode = 'open' }, false)
  cleanup(buf, dir)
  t.eq(opened, { dir .. '/notas.html' })
end

suite.test_45_05_file_no_abre_aunque_config_diga_que_si = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local opened = run45(t, buf, 'html', { mode = 'file' }, true)
  cleanup(buf, dir)
  t.eq(opened, {})
end

suite.test_45_06_sin_modo_manda_config = function(t)
  local got = {}
  for _, config_open in ipairs({ true, false }) do
    local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
    got[#got + 1] = #run45(t, buf, 'html', nil, config_open)
    cleanup(buf, dir)
  end
  t.eq(got, { 1, 0 }, 'sin modo: abre si open de la configuración, y si no, no')
end

-- I32 ---------------------------------------------------------------------------
suite.test_45_08_modo_desconocido = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes, argv = run45(t, buf, 'html', { mode = 'pdf' }, false)
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.ERROR, 'modo desconocido'),
    'se esperaba un ERROR "modo desconocido": ' .. show(notes))
  t.eq(argv, nil, 'no debe lanzarse pandoc')
end

-- I33 (de punta a punta: teclas → fsm → ui → M.run → pandoc) ---------------------
suite.test_45_09_menu_exporta_el_documento = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'

  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    t.eq(float_count(), 1, 'M.open debe abrir el menú')
    feed('-')
    feed('t')
    feed('h')
    feed('f')
    t.eq(float_count(), 0, 'el menú debe cerrarse')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local argv = vim.fn.filereadable(dump) == 1 and vim.fn.readfile(dump) or nil
  cleanup(buf, dir)

  t.ok(has(argv, '--to=html') and has(argv, '--toc') and has(argv, 'notas.md'),
    'pandoc debía exportar notas.md a html con --toc: ' .. vim.inspect(argv))
end

suite.test_45_10_punto_repite_y_ayuda_es_una_pantalla = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local repeated = 0
  local real = pd.repeat_last
  pd.repeat_last = function() repeated = repeated + 1 end

  local ok, e = pcall(with_fake, t, {}, function(notes)
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('.')
    t.eq(repeated, 1, '"." debe llamar a M.repeat_last')

    pd.open()
    feed('?')
    local first -- primera línea del flotante (menu_lines está más abajo)
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_config(win).relative ~= '' then
        first = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, 1, false)[1]
      end
    end
    t.eq(first, ' Ayuda  (? o <BS> para volver)', 'el menú sigue abierto, con la ayuda')
    t.eq(notes, {}, '"?" ya no avisa de nada')
    feed('q')
  end)
  pd.repeat_last = real
  cleanup(buf, dir)
  if not ok then
    error(e, 0)
  end
end

suite.test_45_11_comando_sin_argumentos_abre_el_menu = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  vim.api.nvim_set_current_buf(buf)
  local ok, e = pcall(pd.command, {})
  local n = float_count()
  if n > 0 then
    feed('q')
  end
  cleanup(buf, dir)

  t.ok(ok, tostring(e))
  t.eq(n, 1, ':PandocDispatch sin argumentos debe abrir el menú')
end

-- 4.6 --------------------------------------------------------------------------

local HTML_OUT = { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }
local HTML_LINES = { '<h1 id="hola">Hola</h1>', '<p>Párrafo con tilde.</p>' }

local function out_name(target, buf)
  return ('pandoc://%s/%s'):format(target, vim.api.nvim_buf_get_name(buf))
end

-- Número del buffer de salida, o nil si no existe.
local function out_buf(target, buf)
  local n = vim.fn.bufnr(out_name(target, buf))
  return n > 0 and n or nil
end

-- Una sola ventana y ningún buffer pandoc:// de tests anteriores.
local function reset_out()
  vim.cmd('silent! only')
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(b):find('^pandoc://') then
      vim.api.nvim_buf_delete(b, { force = true })
    end
  end
end

-- Exporta buf en modo buffer y espera. Devuelve notes y lo que abrió vim.ui.open.
local function export46(t, buf, target, env, config_open)
  local opened, notes = {}, nil
  local real_open = vim.ui.open
  local ok, e = pcall(with_fake, t, env, function(n)
    notes = n
    set_cfg('open', config_open or false)
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.ui.open = function(path)
      opened[#opened + 1] = path
      return {}, nil
    end
    vim.api.nvim_set_current_buf(buf)
    pd.run(target, { mode = 'buffer' })
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  vim.ui.open = real_open
  if not ok then
    error(e, 0)
  end
  return notes, opened
end

-- B1 ---------------------------------------------------------------------------
suite.test_46_01_sin_output = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, _, argv = run45(t, buf, 'html', { mode = 'buffer' }, false)
  reset_out()
  cleanup(buf, dir)

  t.ok(argv, 'pandoc debe lanzarse en modo buffer')
  for _, a in ipairs(argv or {}) do
    t.ok(not a:find('^%-%-output'), 'en modo buffer no hay --output: ' .. vim.inspect(argv))
  end
end

-- B2, B4 -------------------------------------------------------------------------
suite.test_46_02_stdout_al_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', HTML_OUT)
  local name = out_name('html', buf)
  local out = out_buf('html', buf)
  local lines = out and vim.api.nvim_buf_get_lines(out, 0, -1, false)
  local modified = out and vim.bo[out].modified
  reset_out()
  cleanup(buf, dir)

  t.ok(out, 'se esperaba el buffer ' .. name)
  t.eq(lines, HTML_LINES, 'las líneas de stdout, sin la vacía final')
  t.eq(modified, false, 'el buffer de salida no debe quedar como modificado')
end

-- B3 ---------------------------------------------------------------------------
suite.test_46_03_opciones_y_filetype = function(t)
  reset_out()
  local got = {}
  for target, fixture in pairs({ html = 'stdout/html_basico.html', md = 'stdout/gfm_basico.md' }) do
    local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
    export46(t, buf, target, { FAKE_PANDOC_STDOUT = fixture })
    local out = out_buf(target, buf)
    if out then
      local bo = vim.bo[out]
      got[target] = { bo.buftype, bo.swapfile, bo.bufhidden, bo.filetype, bo.modifiable }
    end
    reset_out()
    cleanup(buf, dir)
  end

  t.eq(got, {
    html = { 'nofile', false, 'hide', 'html', true },
    md = { 'nofile', false, 'hide', 'markdown', true },
  })
end

-- B5 ---------------------------------------------------------------------------
suite.test_46_04_split_a_la_derecha_sin_quitar_el_foco = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', HTML_OUT)
  local out = out_buf('html', buf)
  local wins = out and vim.fn.win_findbuf(out) or {}
  local layout = vim.fn.winlayout()
  local current = vim.api.nvim_get_current_buf()
  local right = layout[1] == 'row' and layout[2][2] and layout[2][2][2]
  reset_out()
  cleanup(buf, dir)

  t.eq(#wins, 1, 'el resultado debe verse en una ventana')
  t.eq(current, buf, 'el foco debe quedarse en el documento')
  t.eq(layout[1], 'row', 'split vertical: ' .. vim.inspect(layout))
  t.eq(right, wins[1], 'el resultado va a la DERECHA')
end

-- B5, B6 -------------------------------------------------------------------------
suite.test_46_05_exportar_otra_vez_reutiliza = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', { FAKE_PANDOC_STDOUT = 'stdout/gfm_basico.md' }) -- contenido viejo
  local first = out_buf('html', buf)
  export46(t, buf, 'html', HTML_OUT)
  local second = out_buf('html', buf)
  local lines = second and vim.api.nvim_buf_get_lines(second, 0, -1, false)
  local wins = second and #vim.fn.win_findbuf(second) or 0
  local total = #vim.api.nvim_list_wins()
  reset_out()
  cleanup(buf, dir)

  t.ok(first and first == second, 'debe reutilizarse el mismo buffer')
  t.eq(lines, HTML_LINES, 'el contenido debe reemplazarse, no añadirse')
  t.eq({ wins, total }, { 1, 2 }, 'una sola ventana con el resultado, sin splits de más')
end

-- B7 ---------------------------------------------------------------------------
suite.test_46_06_error_sin_buffer = function(t)
  reset_out()
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export46(t, buf, 'html', {
    FAKE_PANDOC_STDOUT = 'stdout/html_basico.html', -- aunque haya stdout
    FAKE_PANDOC_CODE = '6',
    FAKE_PANDOC_STDERR = 'stderr/opcion_6.txt',
  })
  local out = out_buf('html', buf)
  local title = qf_title()
  reset_qf()
  reset_out()
  cleanup(buf, dir)

  t.eq(out, nil, 'con error no debe crearse el buffer de salida')
  t.eq(title, 'pandoc: html', 'la quickfix funciona igual que en modo file')
end

suite.test_46_07_cancelado_sin_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'buffer' })
    vim.wait(200) -- que el falso llegue a escribir stdout
    pd.cancel()
    t.ok(wait_free(buf), 'no se canceló')
  end)
  local out = out_buf('html', buf)
  reset_out()
  cleanup(buf, dir)

  t.eq(out, nil, 'cancelado: no debe crearse el buffer de salida')
end

-- B1 (argv rechaza binarios) -------------------------------------------------------
suite.test_46_08_binario_es_error = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, notes, argv = run45(t, buf, 'pdf', { mode = 'buffer' }, false)
  reset_out()
  cleanup(buf, dir)

  t.ok(find_note(notes, vim.log.levels.ERROR, 'binario'),
    'se esperaba el ERROR de argv: ' .. show(notes))
  t.eq(argv, nil, 'no debe lanzarse pandoc')
end

-- B1 ---------------------------------------------------------------------------
suite.test_46_09_nunca_abre = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local _, opened = export46(t, buf, 'html', HTML_OUT, true)
  reset_out()
  cleanup(buf, dir)

  t.eq(opened, {}, 'en modo buffer no hay fichero que abrir')
end

-- De punta a punta: menú → m b → buffer con el markdown --------------------------
suite.test_46_10_menu_a_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_STDOUT = 'stdout/gfm_basico.md' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('m')
    feed('b')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local out = out_buf('md', buf)
  local lines = out and vim.api.nvim_buf_get_lines(out, 0, -1, false)
  reset_out()
  cleanup(buf, dir)

  t.eq(lines, { '# Hola', '', 'Párrafo con tilde.' })
end

-- 5.1 --------------------------------------------------------------------------

-- Argv que recibió el pandoc falso (nil si no se lanzó), y lo borra para la
-- siguiente exportación.
local function take_argv(dump)
  if vim.fn.filereadable(dump) == 0 then
    return nil
  end
  local argv = vim.fn.readfile(dump)
  vim.fn.delete(dump)
  return argv
end

-- Menú abierto (el primer flotante) y sus líneas.
local function menu_lines()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
    end
  end
  return nil
end

-- S1 ---------------------------------------------------------------------------
suite.test_51_01_guarda_lo_lanzado = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  run45(t, buf, 'html', { mode = 'file', toggles = { toc = true } }, false)
  local got = pd._last and vim.deepcopy(pd._last[buf])
  cleanup(buf, dir)

  t.ok(type(pd._last) == 'table', 'init.lua debe exponer M._last')
  t.eq(got, { target = 'html', mode = 'file', toggles = { toc = true } })
end

suite.test_51_02_no_guarda_lo_que_no_se_lanza = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local got = {}
  with_fake(t, { FAKE_PANDOC_SLEEP = '5' }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'raro' }) -- modo inválido
    got.raro = pd._last and pd._last[buf]
    pd.run('pdf', { mode = 'buffer' }) -- error de argv (binario)
    got.binario = pd._last and pd._last[buf]
    pd.run('html', { mode = 'file' }) -- este sí
    pd.run('md', { mode = 'buffer' }) -- rechazado: ya hay una en curso
    got.en_curso = pd._last and vim.deepcopy(pd._last[buf])
  end)
  cleanup(buf, dir)

  t.eq(got, { en_curso = { target = 'html', mode = 'file', toggles = {} } },
    'solo debe guardarse la exportación que se lanzó')
end

suite.test_51_03_pandoc_no_encontrado_no_guarda = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local got
  with_fake(t, {}, function()
    set_cfg('cmd', '/no/existe/pandoc') -- with_fake lo restaura
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    got = pd._last and pd._last[buf]
  end)
  cleanup(buf, dir)
  t.eq(got, nil)
end

-- S3 ---------------------------------------------------------------------------
suite.test_51_04_sin_toggles_usa_los_guardados = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  run45(t, buf, 'html', { mode = 'file', toggles = { toc = true } }, false)
  local _, _, argv = run45(t, buf, 'html', nil, false)
  cleanup(buf, dir)

  t.ok(vim.tbl_contains(argv or {}, '--toc'),
    'run sin conmutadores debe usar los guardados: ' .. vim.inspect(argv))
end

-- S6 ---------------------------------------------------------------------------
suite.test_51_05_guarda_una_copia = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local toggles = { toc = true }
  run45(t, buf, 'html', { mode = 'file', toggles = toggles }, false)
  toggles.toc = false
  toggles.citeproc = true
  local got = pd._last and vim.deepcopy(pd._last[buf].toggles)
  cleanup(buf, dir)

  t.eq(got, { toc = true })
end

-- S4 ---------------------------------------------------------------------------
suite.test_51_06_repeat_last_relanza_lo_mismo = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local first, second
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file', toggles = { toc = true } })
    t.ok(wait_free(buf), 'la primera exportación no terminó')
    first = take_argv(dump)
    pd.repeat_last()
    t.ok(wait_free(buf), 'la repetición no terminó')
    second = take_argv(dump)
  end)
  cleanup(buf, dir)

  t.ok(first, 'la primera exportación no llegó a pandoc')
  t.eq(without_log(second), without_log(first), 'repeat_last debe lanzar el mismo comando (salvo el log)')
end

suite.test_51_07_repeat_last_respeta_el_modo = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, HTML_OUT, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'buffer' })
    t.ok(wait_free(buf), 'la primera exportación no terminó')
    reset_out() -- borrar el buffer de salida: la repetición debe crearlo otra vez
    vim.api.nvim_set_current_buf(buf)
    pd.repeat_last()
    t.ok(wait_free(buf), 'la repetición no terminó')
  end)
  local out = out_buf('html', buf)
  reset_out()
  cleanup(buf, dir)

  t.ok(out, 'repetir una exportación a buffer debe volver a llenar el buffer')
end

-- S5 ---------------------------------------------------------------------------
suite.test_51_08_repeat_sin_nada_guardado = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local running
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function(notes)
    vim.api.nvim_set_current_buf(buf)
    pd.repeat_last()
    running = pd._running[buf]
    t.ok(find_note(notes, vim.log.levels.INFO, 'no hay ninguna exportación anterior'),
      'se esperaba un INFO: ' .. show(notes))
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.eq({ running, argv }, { nil, nil }, 'no debe lanzarse nada')
end

-- S7 ---------------------------------------------------------------------------
suite.test_51_09_cada_buffer_lo_suyo = function(t)
  local a, _, dir_a = file_buffer('a.md', { '# A' }, 'markdown')
  local b, _, dir_b = file_buffer('b.md', { '# B' }, 'markdown')
  run45(t, a, 'html', { mode = 'file' }, false)
  local launched
  with_fake(t, {}, function(notes)
    vim.api.nvim_set_current_buf(b)
    pd.repeat_last()
    launched = pd._running[a] ~= nil or pd._running[b] ~= nil
    t.ok(find_note(notes, vim.log.levels.INFO, 'no hay ninguna exportación anterior'),
      'en b no se exportó nada: ' .. show(notes))
  end)
  cleanup(a, dir_a)
  cleanup(b, dir_b)

  t.eq(launched, false, 'repetir en b no debe lanzar lo de a')
end

-- S2 ---------------------------------------------------------------------------
suite.test_51_10_menu_abre_con_los_guardados = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  run45(t, buf, 'html', { mode = 'file', toggles = { toc = true } }, false)
  vim.api.nvim_set_current_buf(buf)
  pd.open()
  local lines = menu_lines()
  if lines then
    feed('q')
  end
  cleanup(buf, dir)

  t.eq(lines and lines[3], '   t  [x] Tabla de contenidos')
end

-- De punta a punta: menú y después :PandocDispatch repeat / el '.' del menú ----
suite.test_51_11_menu_y_luego_repetir = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local by_cmd, by_dot
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('-')
    feed('t')
    feed('h')
    feed('f')
    t.ok(wait_free(buf), 'la exportación del menú no terminó')
    take_argv(dump)

    pd.command({ 'repeat' })
    t.ok(wait_free(buf), 'repeat no terminó')
    by_cmd = take_argv(dump)

    pd.open()
    feed('.')
    t.ok(wait_free(buf), "el '.' no terminó")
    by_dot = take_argv(dump)
  end)
  cleanup(buf, dir)

  -- Lista con nombres y no { repeat_cmd = by_cmd, … }: con valores nil, esa
  -- tabla quedaría vacía y el bucle no comprobaría nada.
  for _, case in ipairs({ { 'repeat', by_cmd }, { 'punto', by_dot } }) do
    local name, argv = case[1], case[2]
    t.ok(vim.tbl_contains(argv or {}, '--toc') and vim.tbl_contains(argv or {}, '--to=html'),
      name .. ': debía repetirse html con --toc: ' .. vim.inspect(argv))
  end
end

-- 5.2 --------------------------------------------------------------------------

-- K1 ---------------------------------------------------------------------------
suite.test_52_01_readers_de_vim_g = function(t)
  local buf, _, dir = file_buffer('notas.qmd', { '# Hola' }, 'quarto')
  local before = vim.g.pandoc_dispatch
  set_cfg('readers', { quarto = 'markdown' })
  local c = pd._command_for(buf, 'html')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.ok(c and vim.tbl_contains(c.cmd, '--from=markdown'),
    'un filetype añadido en vim.g debe dar --from: ' .. vim.inspect(c))
end

-- K2 (de punta a punta: vim.g → menú → argv → pandoc) ----------------------------
suite.test_52_02_destino_nuevo_desde_el_menu = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local lines
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    set_cfg('targets', {
      epub = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub', binary = true, implicit_standalone = true },
    })
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    lines = menu_lines()
    feed('e')
    feed('f')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.ok(lines and vim.tbl_contains(lines, '   e  EPUB'), 'el menú debe mostrar el destino: ' .. vim.inspect(lines))
  t.ok(vim.tbl_contains(argv or {}, '--to=epub3') and vim.tbl_contains(argv or {}, '--output=notas.epub'),
    'pandoc debía exportar a epub3: ' .. vim.inspect(argv))
end

suite.test_52_03_tecla_cambiada = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    set_cfg('targets', { html = { key = 'w' } })
    set_cfg('toggles', { toc = { key = 'i' } })
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('-')
    feed('i')
    feed('w')
    feed('f')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.ok(vim.tbl_contains(argv or {}, '--to=html') and vim.tbl_contains(argv or {}, '--toc'),
    'con las teclas cambiadas debía exportar html con --toc: ' .. vim.inspect(argv))
end

suite.test_52_04_destino_nuevo_a_buffer = function(t)
  reset_out()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  with_fake(t, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' }, function()
    set_cfg('targets', {
      web = { key = 'x', label = 'Web', writer = 'html5', ext = 'html', binary = false, implicit_standalone = false },
    })
    vim.api.nvim_set_current_buf(buf)
    pd.run('web', { mode = 'buffer' })
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local out = out_buf('web', buf)
  local ft = out and vim.bo[out].filetype
  reset_out()
  cleanup(buf, dir)

  t.eq(ft, 'html', 'el filetype sale del ext del destino configurado')
end

-- K3 ---------------------------------------------------------------------------
suite.test_52_05_configuracion_invalida = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local got = {}
  with_fake(t, {}, function(notes)
    set_cfg('timeout', 'mucho')
    vim.api.nvim_set_current_buf(buf)

    pd.run('html')
    got.run = find_note(notes, vim.log.levels.ERROR, 'configuración inválida') ~= nil
    got.timeout = find_note(notes, vim.log.levels.ERROR, 'timeout') ~= nil
    got.running = pd._running[buf] ~= nil

    pd.open()
    got.menu = float_count()
    got.open = #notes >= 2 and notes[#notes].level == vim.log.levels.ERROR
    if got.menu > 0 then
      feed('q')
    end
  end)
  cleanup(buf, dir)

  t.eq(got, { run = true, timeout = true, running = false, menu = 0, open = true })
end

-- 6.1 --------------------------------------------------------------------------

local AVISOS_LOG = {
  FAKE_PANDOC_STDERR = 'stderr/html_avisos_0.txt',
  FAKE_PANDOC_LOG = 'log/html_avisos_0.json',
}

-- La ruta del --log= que recibió pandoc (nil si no hubo).
local function log_arg(argv)
  for _, a in ipairs(argv or {}) do
    local path = a:match('^%-%-log=(.+)$')
    if path then
      return path
    end
  end
  return nil
end

-- G1 ---------------------------------------------------------------------------
suite.test_61_01_pasa_un_log_nuevo = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  local _, _, first = run45(t, buf, 'html', { mode = 'file' }, false)
  local _, _, second = run45(t, buf, 'html', { mode = 'file' }, false)
  cleanup(buf, dir)

  local a, b = log_arg(first), log_arg(second)
  t.ok(a and a:match('%.json$'), 'se esperaba --log=<algo>.json: ' .. vim.inspect(first))
  first = first or {}
  t.eq(first[#first - 2], '--log=' .. tostring(a), '--log va justo antes de --')
  t.ok(a ~= b, 'cada exportación debe usar un log nuevo')
end

-- G2, G3 -------------------------------------------------------------------------
suite.test_61_02_aviso_con_linea_en_la_quickfix = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  export5e(t, buf, AVISOS_LOG)
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  t.eq(#items, 2, vim.inspect(items))
  -- El log dice source = 'doc.md', relativo a la carpeta del documento.
  t.eq({ items[1].bufnr == buf, items[1].lnum, items[1].col, items[1].type },
    { true, 10, 1, 'W' }, 'el aviso del enlace duplicado apunta a doc.md:10:1')
  t.eq({ items[2].bufnr == buf, items[2].lnum }, { true, 0 },
    'el de la cita, sin posición: al documento, como antes')
end

suite.test_61_03_borra_el_log = function(t)
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, vim.tbl_extend('force', AVISOS_LOG, { FAKE_PANDOC_ARGV = dump }), function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('html', { mode = 'file' })
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local path = log_arg(take_argv(dump))
  reset_qf()
  cleanup(buf, dir)

  t.ok(path, 'no hubo --log')
  t.eq(vim.uv.fs_stat(path or ''), nil, 'el log temporal debe borrarse al terminar: ' .. tostring(path))
end

suite.test_61_04_log_corrupto_no_rompe = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('doc.md', { '# Hola' }, 'markdown')
  local _, notes = export5e(t, buf, {
    FAKE_PANDOC_STDERR = 'stderr/html_avisos_0.txt',
    FAKE_PANDOC_LOG = 'stderr/opcion_6.txt', -- no es JSON
  })
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  t.eq(find_note(notes, vim.log.levels.ERROR, ''), nil, 'un log ilegible no es un error: ' .. show(notes))
  t.eq({ #items, items[1] and items[1].lnum }, { 2, 0 }, 'los avisos salen, sin posición')
end

suite.test_61_05_error_de_yaml_apunta_a_la_linea = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('yaml.md', { '---', 'title: [mal', '---' }, 'markdown')
  export5e(t, buf, { FAKE_PANDOC_CODE = '64', FAKE_PANDOC_STDERR = 'stderr/yaml_64.txt' })
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  t.eq({ items[1] and items[1].type, items[1] and items[1].bufnr == buf, items[1] and items[1].lnum, items[1] and items[1].col },
    { 'E', true, 1, 1 })
end

-- G3: source manda sobre el documento (p. ej. un aviso en otro fichero de
-- entrada). Aquí el documento es notas.md y el log dice doc.md.
suite.test_61_06_source_distinto_del_documento = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, AVISOS_LOG)
  local items = vim.fn.getqflist()
  local first = items[1] and vim.api.nvim_buf_get_name(items[1].bufnr) or ''
  local second = items[2] and items[2].bufnr
  reset_qf()
  cleanup(buf, dir)

  t.eq(vim.uv.fs_realpath(vim.fs.dirname(first)), vim.uv.fs_realpath(dir), 'en la carpeta del documento')
  t.eq(vim.fs.basename(first), 'doc.md', 'el aviso con source va a ese fichero')
  t.eq(second, buf, 'el aviso sin source, al documento')
end

-- 6.2 --------------------------------------------------------------------------

-- X6 ---------------------------------------------------------------------------
suite.test_62_01_acciones_sin_fichero = function(t)
  reset_qf()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  export5e(t, buf, LATEX_43)
  local items = vim.fn.getqflist()
  reset_qf()
  cleanup(buf, dir)

  local got = {}
  for _, it in ipairs(items) do
    got[#got + 1] = { it.type, it.bufnr == buf, it.bufnr == 0 }
  end
  t.eq(got, {
    { 'E', true, false },
    { 'I', false, true },
    { 'I', false, true },
    { '', false, true },
  })
end

-- De punta a punta: menú → l f → .tex con --standalone ---------------------------
suite.test_62_02_menu_exporta_a_latex = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.open()
    feed('l')
    feed('f')
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local argv = take_argv(dump)
  local exists = vim.uv.fs_stat(dir .. '/notas.latex.tex') ~= nil
  cleanup(buf, dir)

  for _, a in ipairs({ '--to=latex', '--standalone', '--output=notas.latex.tex' }) do
    t.ok(vim.tbl_contains(argv or {}, a), ('falta %s en %s'):format(a, vim.inspect(argv)))
  end
  t.ok(exists, 'el pandoc falso crea la salida: el fichero debe existir')
end

-- 7.1 --------------------------------------------------------------------------

-- Documento + destino html con defaults = 'informe'; yaml (opcional) se
-- escribe como <dir>/informe.yaml. Devuelve buf, dir y la config anterior.
local function doc71(yaml)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  if yaml then
    vim.fn.writefile(vim.split(yaml, '\n'), dir .. '/informe.yaml')
  end
  local before = vim.g.pandoc_dispatch
  set_cfg('targets', { html = { defaults = 'informe' } })
  return buf, dir, before
end

-- XDG_DATA_HOME temporal con <xdg>/pandoc/defaults/informe.yaml.
local function with_xdg(yaml, body)
  local xdg = vim.fn.tempname()
  vim.fn.mkdir(xdg .. '/pandoc/defaults', 'p')
  vim.fn.writefile(vim.split(yaml, '\n'), xdg .. '/pandoc/defaults/informe.yaml')
  local saved = vim.env.XDG_DATA_HOME
  vim.env.XDG_DATA_HOME = xdg
  local ok, e = pcall(body)
  vim.env.XDG_DATA_HOME = saved
  vim.fn.delete(xdg, 'rf')
  if not ok then
    error(e, 0)
  end
end

-- F1 ---------------------------------------------------------------------------
suite.test_71_01_perfil_en_la_carpeta_del_documento = function(t)
  local buf, dir, before = doc71('citeproc: true\nbibliography: refs.bib')
  local req, err = pd._request_for(buf, 'html', { toggles = { citeproc = true } })
  local plain = pd._request_for(buf, 'pdf')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(err, nil)
  t.eq(req and req.provides, { citeproc = true })
  t.eq(plain and plain.provides, {}, 'pdf no lleva defaults')
end

suite.test_71_02_perfil_en_el_directorio_de_datos = function(t)
  local buf, dir, before = doc71(nil)
  local req
  with_xdg('filters:\n  - citeproc', function()
    req = pd._request_for(buf, 'html')
  end)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(req and req.provides, { citeproc = true })
end

suite.test_71_03_la_carpeta_del_documento_manda = function(t)
  local buf, dir, before = doc71('toc: true')
  local req
  with_xdg('citeproc: true', function()
    req = pd._request_for(buf, 'html')
  end)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(req and req.provides, {}, 'el perfil de la carpeta no trae citeproc')
end

-- F2 ---------------------------------------------------------------------------
suite.test_71_04_perfil_inexistente_no_es_error = function(t)
  local buf, dir, before = doc71(nil)
  local req, err
  with_xdg('toc: true', function() -- el de datos se llama igual, pero no trae citeproc
    vim.fn.delete(vim.env.XDG_DATA_HOME .. '/pandoc/defaults/informe.yaml')
    req, err = pd._request_for(buf, 'html', { toggles = { citeproc = true } })
  end)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(err, nil)
  t.eq(req and req.provides, {})
end

-- F1 + R14 + R15, de punta a punta con el pandoc falso ----------------------------
suite.test_71_05_argv_con_perfil = function(t)
  local buf, dir, before = doc71('citeproc: true')
  local _, _, argv = run45(t, buf, 'html', { mode = 'file', toggles = { citeproc = true, toc = true } }, false)
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  -- La primera línea del volcado es la carpeta en la que corrió el falso.
  t.eq(vim.list_slice(without_log(argv) or {}, 2), {
    '--defaults=informe', '--from=markdown', '--to=html', '--standalone', '--toc',
    '--output=notas.html', '--', 'notas.md',
  })
end

-- F3 ---------------------------------------------------------------------------
suite.test_71_06_menu_pinta_en_gris_lo_que_trae_el_perfil = function(t)
  local buf, dir, before = doc71('citeproc: true')
  vim.api.nvim_set_current_buf(buf)
  pd.open()
  feed('h')
  local lines, inapt = menu_lines() or {}, {}
  local ns = vim.api.nvim_get_namespaces()['pandoc_dispatch']
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      local mbuf = vim.api.nvim_win_get_buf(win)
      for _, m in ipairs(vim.api.nvim_buf_get_extmarks(mbuf, ns or -1, 0, -1, { details = true })) do
        if m[4].hl_group == 'PandocDispatchInapt' then
          inapt[#inapt + 1] = lines[m[2] + 1]
        end
      end
    end
  end
  feed('q')
  vim.g.pandoc_dispatch = before
  cleanup(buf, dir)

  t.eq(inapt, { '   c  [ ] Citas (citeproc)' })
end

-- 7.2 ------------------------------------------------------------------------------

local function clear_formats()
  for k in pairs(pd._formats or {}) do
    pd._formats[k] = nil
  end
end

-- Llama a output_formats(cmd) n veces con env del falso; devuelve los
-- resultados de la última y cuántas veces se lanzó el falso.
local function formats_calls(t, cmd, n, env)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  local count = dir .. '/n.txt'
  local set, err
  with_fake(t, vim.tbl_extend('force', { FAKE_PANDOC_COUNT = count }, env or {}), function()
    for _ = 1, n do
      set, err = pd.output_formats(cmd)
    end
  end)
  local launched = vim.fn.filereadable(count) == 1 and #vim.fn.readfile(count) or 0
  vim.fn.delete(dir, 'rf')
  return set, err, launched
end

-- W3 ---------------------------------------------------------------------------
suite.test_72_01_lista_y_cache = function(t)
  clear_formats()
  local fake = t.root .. '/tests/bin/pandoc'
  local set, err, launched = formats_calls(t, fake, 3)
  t.eq(err, nil)
  t.eq({ set and set.html, set and set.latex, set and set.noexiste }, { true, true, nil })
  t.eq(launched, 1, 'tres llamadas, un solo pandoc')
  t.ok(type(pd._formats) == 'table' and pd._formats[fake] ~= nil, 'guardado en M._formats[cmd]')
  clear_formats()
end

suite.test_72_02_cache_por_cmd = function(t)
  clear_formats()
  local fake = t.root .. '/tests/bin/pandoc'
  -- El mismo script con otra ruta: para la caché es otro cmd.
  local other = t.root .. '/tests/bin/../bin/pandoc'
  formats_calls(t, fake, 1)
  local _, _, launched = formats_calls(t, other, 2)
  t.eq(launched, 1, 'otro cmd lanza su propio pandoc, una vez')
  clear_formats()
end

suite.test_72_03_fallo_no_se_guarda = function(t)
  clear_formats()
  local fake = t.root .. '/tests/bin/pandoc'
  local set, err, launched = formats_calls(t, fake, 2, { FAKE_PANDOC_CODE = '3' })
  t.eq(set, nil)
  -- Sin la ruta del cmd: podría contener un 3 y el test pasaría por casualidad.
  local msg = type(err) == 'string' and err:gsub(vim.pesc(fake), '') or ''
  t.ok(msg:find('3', 1, true), 'el error dice el código: ' .. tostring(err))
  t.eq(launched, 2, 'un fallo no se guarda: se reintenta')
  local ok_set = formats_calls(t, fake, 1)
  t.ok(ok_set and ok_set.html, 'cuando pandoc vuelve a funcionar, hay lista')
  clear_formats()
end

suite.test_72_04_no_ejecutable = function(t)
  clear_formats()
  local set, err = pd.output_formats('/no/existe/pandoc')
  t.eq(set, nil)
  t.ok(type(err) == 'string' and err:find('/no/existe/pandoc', 1, true), tostring(err))
  clear_formats()
end

-- 7.3 ---------------------------------------------------------------------------

-- Sustituye vim.ui.select: registra lo que recibe y contesta choice.
local function with_select(choice, body)
  local real = vim.ui.select
  local calls = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.ui.select = function(items, opts, on_choice)
    calls[#calls + 1] = { items = items, prompt = opts and opts.prompt }
    on_choice(choice, choice and vim.fn.index(items, choice) + 1 or nil)
  end
  local ok, e = pcall(body, calls)
  vim.ui.select = real
  if not ok then
    error(e, 0)
  end
  return calls
end

-- Abre el menú en buf y pulsa keys (con el pandoc falso ya puesto).
local function menu_keys(buf, keys)
  vim.api.nvim_set_current_buf(buf)
  pd.open()
  for _, k in ipairs(keys) do
    feed(k)
  end
end

-- O6 ---------------------------------------------------------------------------
suite.test_73_01_select_recibe_los_formatos_ordenados = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local calls
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    calls = with_select(nil, function()
      menu_keys(buf, { 'x' })
    end)
  end)
  -- last se fija al lanzar, síncrono; el volcado del falso podría no llegar
  -- a escribirse si with_fake lo mata antes.
  local launched = vim.fn.filereadable(dump) == 1 or (pd._last[buf] ~= nil)
  cleanup(buf, dir)
  clear_formats()

  local expected = vim.split(vim.trim(t.fixture('stdout/list_output_formats.txt')), '\n')
  table.sort(expected)
  t.eq(#calls, 1, 'una llamada a vim.ui.select')
  t.eq(calls[1] and calls[1].items, expected)
  t.eq(calls[1] and calls[1].prompt, 'Formato de salida')
  t.eq(float_count(), 0, 'el menú se cerró')
  t.ok(not launched, 'cancelar no lanza pandoc')
end

suite.test_73_02_elegir_exporta_con_los_conmutadores = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    with_select('revealjs', function()
      menu_keys(buf, { '-', 't', 'x' })
    end)
    t.ok(wait_free(buf), 'la exportación no terminó')
  end)
  local argv = take_argv(dump)
  local exists = vim.uv.fs_stat(dir .. '/notas.revealjs.html') ~= nil
  cleanup(buf, dir)
  clear_formats()

  t.eq(vim.list_slice(without_log(argv) or {}, 2), {
    -- revealjs es una presentación: --standalone siempre (y una sola vez con toc).
    '--from=markdown', '--to=revealjs', '--standalone', '--toc', '--output=notas.revealjs.html', '--', 'notas.md',
  })
  t.ok(exists, 'el fichero de salida existe')
end

suite.test_73_03_lista_que_falla = function(t)
  clear_formats()
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local notes, calls
  with_fake(t, { FAKE_PANDOC_CODE = '3' }, function(n)
    notes = n
    calls = with_select('html', function()
      menu_keys(buf, { 'x' })
    end)
  end)
  cleanup(buf, dir)
  clear_formats()

  t.eq(#calls, 0, 'sin lista no hay select')
  t.ok(find_note(notes, vim.log.levels.ERROR, 'list-output-formats'), show(notes))
end

-- O5 ---------------------------------------------------------------------------
suite.test_73_04_repeat_repite_el_formato = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local dump = dir .. '/argv.txt'
  local target = require('pandoc_dispatch.formats').target_for('org')
  with_fake(t, { FAKE_PANDOC_ARGV = dump }, function()
    vim.api.nvim_set_current_buf(buf)
    pd.run('x:org', { target = target, toggles = {} })
    t.ok(wait_free(buf), 'la primera no terminó')
    take_argv(dump)
    pd.repeat_last()
    t.ok(wait_free(buf), 'la repetida no terminó')
  end)
  local argv = take_argv(dump)
  cleanup(buf, dir)

  t.eq(vim.list_slice(without_log(argv) or {}, 2), {
    '--from=markdown', '--to=org', '--output=notas.org.org', '--', 'notas.md',
  })
end

suite.test_73_05_no_cambia_la_configuracion = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local ids_before, ids_after
  local function ids()
    return vim.tbl_map(function(tg) return tg.id end, assert(require('pandoc_dispatch.config').get()).targets)
  end
  with_fake(t, {}, function()
    ids_before = ids()
    vim.api.nvim_set_current_buf(buf)
    pd.run('x:rst', { target = require('pandoc_dispatch.formats').target_for('rst') })
    t.ok(wait_free(buf), 'la exportación no terminó')
    ids_after = ids()
  end)
  cleanup(buf, dir)

  t.eq(ids_after, ids_before)
end

suite.test_73_06_sin_target_un_id_x_es_desconocido = function(t)
  local buf, _, dir = file_buffer('notas.md', { '# Hola' }, 'markdown')
  local notes
  with_fake(t, {}, function(n)
    notes = n
    vim.api.nvim_set_current_buf(buf)
    pd.run('x:rst')
  end)
  cleanup(buf, dir)
  t.ok(find_note(notes, vim.log.levels.ERROR, 'x:rst'), show(notes))
end

return suite
