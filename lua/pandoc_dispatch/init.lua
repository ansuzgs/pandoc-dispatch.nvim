local M = {}

local config = require('pandoc_dispatch.config')
local defaults = require('pandoc_dispatch.defaults')

-- Arriba del todo: lo usan funciones de todo el fichero (M.open también).
local function notify(msg, level)
  vim.notify('pandoc-dispatch: ' .. msg, level)
end

-- 5.2: la configuración del usuario (vim.g.pandoc_dispatch), resuelta. Se
-- pide una vez por acción y se pasa hacia abajo: una exportación en curso no
-- cambia aunque el usuario toque vim.g mientras tanto.
---@return pd.Config|nil
---@return string|nil err
local function get_config()
  local cfg, err = config.get()
  if not cfg then
    return nil, 'configuración inválida: ' .. err
  end
  return cfg
end

-- 5.1: lo último que se exportó en cada buffer: buf → { target, mode, toggles }.
-- Arriba del todo: M.open, M.run y M.repeat_last la usan. Sin limpieza al
-- cerrar buffers: Neovim no reutiliza sus números.
local last = {}
M._last = last -- la MISMA tabla, para los tests

-- 7.2 (W3): cmd → formatos de salida de ese pandoc. Una vez por sesión y por
-- cmd; los fallos no se guardan. La MISMA tabla en M._formats, para los tests.
local formats_cache = {}
M._formats = formats_cache

--- Los formatos de salida que tiene cmd ('<cmd> --list-output-formats').
---@param cmd string
---@return table<string, true>|nil set
---@return string|nil err
function M.output_formats(cmd)
  if formats_cache[cmd] then
    return formats_cache[cmd]
  end
  if vim.fn.executable(cmd) ~= 1 then
    return nil, cmd .. ' no es ejecutable'
  end
  -- Síncrono: lo piden :checkhealth y el menú (7.3), que necesitan la
  -- respuesta para seguir. Pandoc tarda milisegundos; 5 s es un tope.
  local res = vim.system({ cmd, '--list-output-formats' }, { text = true }):wait(5000)
  if res.code ~= 0 then
    local why = res.code == 124 and 'no respondió en 5 s' or ('salió con código %d'):format(res.code)
    return nil, ('%s --list-output-formats %s'):format(cmd, why)
  end
  formats_cache[cmd] = require('pandoc_dispatch.formats').parse(res.stdout)
  return formats_cache[cmd]
end

-- 7.1 (F1): lo que el defaults file del destino ya trae, buscado desde dir.
-- {} si el destino no lleva defaults o el fichero no está (F2: ya lo dirá
-- pandoc). El primer candidato que se puede leer manda, como en pandoc.
---@param target? pd.Target
---@param dir string
---@return table<string, boolean>
local function provides_for(target, dir)
  if not (target and target.defaults) then
    return {}
  end
  local env = { XDG_DATA_HOME = vim.env.XDG_DATA_HOME, HOME = vim.env.HOME }
  for _, path in ipairs(defaults.candidates(target.defaults, dir, env)) do
    if vim.fn.filereadable(path) == 1 then
      local text = table.concat(vim.fn.readfile(path), '\n')
      return defaults.provides_citeproc(text) and { citeproc = true } or {}
    end
  end
  return {}
end

---@param cfg pd.Config
---@param id string
---@return pd.Target|nil
local function find_target(cfg, id)
  for _, target in ipairs(cfg.targets) do
    if target.id == id then
      return target
    end
  end
end

-- 5a: petición (pd.Request) a partir de un buffer.
-- 4.5: opts = { mode = 'file'|'buffer', toggles } (por defecto file y {}).
---@param buf integer
---@param target_id string
-- 5.2: opts.config, la configuración ya resuelta (si no, config.get()).
-- 6.1: opts.log, la ruta del log JSON que pandoc debe escribir.
---@param opts? { mode?: string, toggles?: table<string, boolean>, config?: pd.Config, log?: string }
---@return pd.Request|nil
---@return string|nil err
function M._request_for(buf, target_id, opts)
  opts = opts or {}
  local cfg, cfg_err = opts.config, nil
  if not cfg then
    cfg, cfg_err = get_config()
    if not cfg then
      return nil, cfg_err
    end
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' then
    return nil, 'el buffer no tiene fichero: guárdalo antes de exportar'
  end
  if vim.bo[buf].buftype ~= '' then
    return nil, ('el buffer no es un fichero normal (buftype=%s)'):format(vim.bo[buf].buftype)
  end

  -- pandoc lee del disco: guardar los cambios, en el contexto de buf.
  vim.api.nvim_buf_call(buf, function()
    vim.cmd('silent update')
  end)

  return {
    path = vim.fn.fnamemodify(name, ':p'),
    filetype = vim.bo[buf].filetype,
    target_id = target_id,
    mode = opts.mode or 'file',
    -- Copia: el request no debe cambiar si quien llama reutiliza su tabla.
    toggles = vim.deepcopy(opts.toggles or {}),
    pdf_engine = cfg.pdf_engine,
    readers = cfg.readers,
    log = opts.log,
    provides = provides_for(find_target(cfg, target_id), vim.fn.fnamemodify(name, ':p:h')),
  }
end

-- 5b: del buffer al comando listo para lanzar (sin lanzarlo).
---@param buf integer
---@param target_id string
---@param opts? { mode?: string, toggles?: table<string, boolean>, config?: pd.Config, log?: string }
---@return pd.Command|nil
---@return string|nil err
function M._command_for(buf, target_id, opts)
  opts = opts or {}
  local cfg, cfg_err = opts.config, nil
  if not cfg then
    cfg, cfg_err = get_config()
    if not cfg then
      return nil, cfg_err
    end
  end

  local req, err = M._request_for(buf, target_id,
    { mode = opts.mode, toggles = opts.toggles, config = cfg, log = opts.log })
  if not req then
    return nil, err
  end

  local built, build_err = require('pandoc_dispatch.argv').build(req, cfg.targets, cfg.toggles)
  if not built then
    return nil, build_err
  end

  -- Copia: no modificar lo que devolvió build (hoy son tablas nuevas, pero
  -- no es asunto de init.lua saberlo).
  local cmd = vim.deepcopy(built.cmd)
  cmd[1] = cfg.cmd

  return { cmd = cmd, cwd = built.cwd, output = built.output }
end

-- O6: la 'x' del menú. El menú ya está cerrado y el buffer actual es el
-- documento: M.run lo encontrará igual que con un destino del catálogo.
---@param cfg pd.Config
---@param toggles table<string, boolean>
local function pick_other_format(cfg, toggles)
  local set, err = M.output_formats(cfg.cmd)
  if not set then
    notify(err, vim.log.levels.ERROR)
    return
  end
  local names = vim.tbl_keys(set)
  table.sort(names)
  vim.ui.select(names, { prompt = 'Formato de salida' }, function(format)
    if not format then
      return -- cancelado
    end
    M.run('x:' .. format, {
      target = require('pandoc_dispatch.formats').target_for(format),
      toggles = toggles,
    })
  end)
end

local function not_implemented(what)
  vim.notify('pandoc-dispatch: ' .. what .. ' sin implementar', vim.log.levels.WARN)
end

-- API publica

-- 4.5: abre el menú y reparte sus acciones. ui cierra el menú ANTES de
-- llamar a on_action: M.run encuentra el documento como buffer actual.
function M.open()
  local cfg, cfg_err = get_config()
  if not cfg then
    notify(cfg_err, vim.log.levels.ERROR)
    return
  end
  local argv_applies = require('pandoc_dispatch.argv').applies
  -- F3: la carpeta, AHORA. Mientras el menú está abierto el buffer actual
  -- es el flotante, que no tiene fichero.
  local dir = vim.fn.expand('%:p:h')
  require('pandoc_dispatch.ui').open({
    catalog = { targets = cfg.targets, toggles = cfg.toggles },
    -- F3: lo que trae el perfil del destino sale en gris, como lo que no aplica.
    applies = function(toggle, writer, target)
      return argv_applies(toggle, writer) and not provides_for(target, dir)[toggle.id]
    end,
    -- S2: el menú abre con los conmutadores de la última exportación.
    -- ui (fsm.initial) hace su propia copia: lo guardado no cambia.
    toggles = (last[vim.api.nvim_get_current_buf()] or {}).toggles or {},
    on_action = function(action)
      if action.kind == 'run' then
        M.run(action.target, { mode = action.mode, toggles = action.toggles })
      elseif action.kind == 'other' then
        pick_other_format(cfg, action.toggles or {})
      elseif action.kind == 'repeat' then
        M.repeat_last() -- por M: se puede sustituir (tests, y setup en fase 5)
      elseif action.kind == 'help' then
        not_implemented('ayuda') -- fase 7
      end
    end,
  })
end
-- Exportaciones en curso: buf → handle de job. Una por buffer.
-- M._running es la MISMA tabla, expuesta para los tests (y para cancel).
local running = {}
M._running = running

-- 5d: mensaje de progreso (:help progress-message). Un id por buffer: el
-- final actualiza el mismo mensaje que puso 'running'.
---@param buf integer
---@param target_id string
---@param status 'running'|'success'|'failed'
---@param text string
local function progress(buf, target_id, status, text)
  vim.api.nvim_echo({ { target_id .. ': ' .. text } }, status ~= 'running', {
    kind = 'progress',
    id = 'pandoc_dispatch.' .. buf, -- con prefijo: el espacio de ids es global
    status = status,
    title = 'pandoc',
    source = 'pandoc_dispatch', -- obligatorio con kind='progress'; lo filtra el autocomando Progress
  })
end

local QF_PREFIX = 'pandoc: '

-- 5e: escribe items en la quickfix sin pisar listas ajenas (:grep, LSP…).
-- Nuestra lista (título 'pandoc: …') se reemplaza; si la actual es de otro,
-- se crea una nueva y la suya queda debajo en la pila (:colder).
---@param target_id string
---@param items table[]
local function set_qf(target_id, items)
  local current = vim.fn.getqflist({ title = 0 }).title
  local ours = current:sub(1, #QF_PREFIX) == QF_PREFIX
  if #items == 0 and not ours then
    return -- éxito limpio: nada que decir en una lista que no es nuestra
  end
  vim.fn.setqflist({}, ours and 'r' or ' ', { title = QF_PREFIX .. target_id, items = items })
end

-- 4.6: el stdout de pandoc a un buffer 'pandoc://<target>/<documento>'.
-- Nombre fijo: exportar otra vez encuentra el mismo buffer (B6).
---@param target_id string
---@param input string ruta del documento
---@param stdout string
---@param targets pd.Target[] los de la configuración (destinos del usuario incluidos)
local function show_output(target_id, input, stdout, targets)
  local name = ('pandoc://%s/%s'):format(target_id, input)
  local out = vim.fn.bufnr(name) -- -1 si no existe
  if out == -1 then
    -- listed, scratch: buftype=nofile, bufhidden=hide, noswapfile (B3), y
    -- nunca queda como modificado (B4).
    out = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_buf_set_name(out, name)
    for _, target in ipairs(targets) do
      if target.id == target_id then
        -- 'x.gfm.md' → markdown: la extensión ya dice el filetype.
        vim.bo[out].filetype = vim.filetype.match({ filename = 'x.' .. target.ext }) or ''
      end
    end
  end

  local lines = vim.split(stdout, '\n', { plain = true })
  if lines[#lines] == '' then
    lines[#lines] = nil -- el último '\n' no es una línea más
  end
  vim.api.nvim_buf_set_lines(out, 0, -1, false, lines) -- 0, -1: reemplazar todo

  if #vim.fn.win_findbuf(out) == 0 then
    -- false: no entrar en la ventana; win = -1: dividir toda la pantalla.
    vim.api.nvim_open_win(out, false, { split = 'right', win = -1 })
  end
end

-- 6.1 (G2): lee el log JSON de pandoc y lo borra. nil si no existe o no es
-- JSON: sin log solo se pierden las posiciones, nunca la exportación.
---@param path string
---@return table[]|nil
local function take_log(path)
  local f = io.open(path, 'rb')
  if not f then
    return nil -- p. ej. YAML mal formado u opción inválida: pandoc no lo escribe
  end
  local text = f:read('*a')
  f:close()
  os.remove(path)
  local ok, log = pcall(vim.json.decode, text)
  return ok and type(log) == 'table' and log or nil
end

-- Final de una exportación: progreso, quickfix y abrir el resultado.
---@param buf integer
---@param target_id string
---@param c pd.Command
---@param res vim.SystemCompleted
---@param input string ruta del documento, capturada al lanzar
---@param open boolean abrir el resultado si sale bien (lo decide M.run)
---@param cfg pd.Config la de cuando se lanzó
---@param log_path string el --log= de esta exportación
local function finish(buf, target_id, c, res, input, open, cfg, log_path)
  local d = require('pandoc_dispatch.diagnose').parse(res, take_log(log_path))
  -- Cancelado también es 'failed': 'cancel' es una PETICIÓN de cancelar, no un final.
  progress(buf, target_id, d.ok and 'success' or 'failed', d.summary)

  if d.cancelled then
    return -- lo pidió el usuario: ni quickfix ni abrir nada
  end

  -- E y W apuntan al documento; el contexto, sin fichero, se ve como
  -- continuación ('|| texto') y no se puede saltar a él.
  local items = {}
  for _, item in ipairs(d.items) do
    items[#items + 1] = {
      -- G3: source es relativo a la carpeta donde corrió pandoc.
      filename = item.source and vim.fs.joinpath(c.cwd, item.source)
        or ((item.type == 'E' or item.type == 'W') and input or nil), -- X6: ni contexto ni acciones
      lnum = item.lnum,
      col = item.col,
      type = item.type,
      text = item.text,
    }
  end
  set_qf(target_id, items)

  if d.ok and c.output == nil then -- modo buffer (B2)
    show_output(target_id, input, res.stdout or '', cfg.targets)
  end

  if not d.ok then
    vim.cmd('copen')
    vim.cmd('wincmd p') -- copen mueve el cursor; devolverlo a donde estaba
    return
  end

  if c.output and open then
    -- vim.ui.open no muestra sus errores: los devuelve.
    local _, err = vim.ui.open(c.output)
    if err then
      notify(('no se pudo abrir %s: %s'):format(c.output, err), vim.log.levels.WARN)
    end
  end
end

-- 5c: exporta el buffer actual a target_id en segundo plano.
-- 4.5: opts = { mode = 'file'|'open'|'buffer', toggles } (ver I29–I33).
---@param target_id string
---@param opts? { mode?: string, toggles?: table<string, boolean>, target?: pd.Target }
function M.run(target_id, opts)
  opts = opts or {}
  -- Se fija aquí: cuando pandoc termine, el usuario puede estar en otro buffer.
  local buf = vim.api.nvim_get_current_buf()
  -- También ahora: si cierran el buffer mientras pandoc trabaja, ya no habría nombre.
  local input = vim.api.nvim_buf_get_name(buf)

  local cfg, cfg_err = get_config()
  if not cfg then
    notify(cfg_err, vim.log.levels.ERROR)
    return
  end
  -- O5: un destino sintetizado (la 'x' del menú) vale solo para esta
  -- exportación. Copias: la lista de la configuración no cambia.
  if opts.target then
    cfg = vim.tbl_extend('force', {}, cfg)
    cfg.targets = vim.list_extend(vim.list_slice(cfg.targets), { opts.target })
  end

  if running[buf] then
    notify('ya hay una exportación en curso en este buffer (:PandocDispatch cancel)',
      vim.log.levels.WARN)
    return
  end

  -- 4.5: el modo del menú → modo de argv + ¿abrir al terminar?
  -- 'open' no es un modo de pandoc: es 'file' más un paso en finish.
  local open
  if opts.mode == nil then
    open = cfg.open -- :PandocDispatch run html → el valor por defecto
  elseif opts.mode == 'file' then
    open = false
  elseif opts.mode == 'open' then
    open = true
  elseif opts.mode == 'buffer' then
    open = false -- no hay fichero que abrir: el resultado va a un buffer
  else
    notify(('modo desconocido: %s'):format(tostring(opts.mode)), vim.log.levels.ERROR)
    return
  end

  -- S3: sin conmutadores explícitos, los de la última exportación del buffer.
  local toggles = opts.toggles or (last[buf] or {}).toggles or {}

  local argv_mode = opts.mode == 'buffer' and 'buffer' or 'file'
  -- G1: un log nuevo por exportación (dos a la vez en buffers distintos).
  local log_path = vim.fn.tempname() .. '.json'
  local c, err = M._command_for(buf, target_id,
    { mode = argv_mode, toggles = toggles, config = cfg, log = log_path })
  if not c then
    notify(err, vim.log.levels.ERROR)
    return
  end

  local handle, job_err = require('pandoc_dispatch.job').run(
    c.cmd,
    { cwd = c.cwd, timeout = cfg.timeout },
    function(res)
      running[buf] = nil -- SIEMPRE y lo primero: bien, mal, timeout o cancelado
      finish(buf, target_id, c, res, input, open, cfg, log_path)
    end
  )
  if not handle then
    -- job_err trae el detalle técnico (ENOENT…); el usuario necesita saber qué hacer.
    notify(('pandoc no encontrado: %s (mira :checkhealth pandoc_dispatch)'):format(c.cmd[1]),
      vim.log.levels.ERROR)
    vim.api.nvim_echo({ { job_err or '' } }, true, {}) -- detalle en :messages
    return
  end

  running[buf] = handle
  -- S1: solo aquí, cuando el proceso ya arrancó. opts.mode tal cual (nil
  -- incluido): repetir un 'run html' sigue respetando el open de la configuración.
  -- O5: target_def para que repeat_last pueda volver a sintetizarlo.
  last[buf] = {
    target = target_id, mode = opts.mode, toggles = vim.deepcopy(toggles), target_def = opts.target,
  }
  -- Solo ahora: si no arrancó, un 'running' se quedaría para siempre.
  progress(buf, target_id, 'running', 'exportando…')
end

-- 5.1: repite la última exportación del buffer actual sin abrir el menú.
-- (:PandocDispatch repeat, <Plug>(PandocDispatchRepeat) y el '.' del menú.)
function M.repeat_last()
  local l = last[vim.api.nvim_get_current_buf()]
  if not l then
    notify('no hay ninguna exportación anterior en este buffer (:PandocDispatch)', vim.log.levels.INFO)
    return
  end
  M.run(l.target, { mode = l.mode, toggles = l.toggles, target = l.target_def })
end

-- 5f: cancela la exportación del buffer actual.
-- Solo envía la señal: job entrega signal = 15, diagnose lo marca como
-- cancelled y finish actúa en consecuencia.
function M.cancel()
  local buf = vim.api.nvim_get_current_buf()
  local handle = running[buf]
  if not handle then
    notify('no hay ninguna exportación en curso en este buffer', vim.log.levels.INFO)
    return
  end
  -- 15 (SIGTERM) y no 9: pandoc puede limpiar sus temporales (LaTeX).
  -- NO se toca running[buf]: solo lo libera el on_done. Si se liberase aquí,
  -- un run inmediato lanzaría otro proceso y el on_done tardío de este
  -- borraría el handle del nuevo.
  handle:kill(15)
end

-- Tabla de despacho
local subcommands = {
  menu = function(_) M.open() end,
  ['repeat'] = function(_) M.repeat_last() end, -- 'repeat' es palabra reservada en Lua
  cancel = function(_) M.cancel() end,
  run = function(args) M.run(args[1]) end,
}

function M.subcommand_names()
  local names = vim.tbl_keys(subcommands)
  table.sort(names)
  return names
end

function M.command(fargs)
  local name = fargs[1] or 'menu'
  local handler = subcommands[name]
  if not handler then
    vim.notify(('pandoc-dispatch: subcomando desconocido "%s"'):format(name), vim.log.levels.ERROR)
    return
  end
  handler(vim.list_slice(fargs, 2))
end

return M
