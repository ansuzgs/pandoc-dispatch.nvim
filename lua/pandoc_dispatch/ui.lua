-- ui.lua — el menú flotante. Cáscara: une fsm (qué hace cada tecla) y
-- render (qué se ve) con una ventana de verdad. No sabe nada de pandoc:
-- las acciones que no son suyas (run, repeat, help) se las pasa a quien
-- abrió el menú.
--
-- open(opts) → menu
--   opts = {
--     catalog   = { targets, toggles },        -- targets.lua
--     applies   = function(toggle, writer, target), -- para render (R8)
--     toggles   = { [id] = boolean } | nil,    -- conmutadores iniciales
--     on_action = function(action),            -- run / repeat / help
--   }
--   menu = { buf, win, state = function() → pd.MenuState, close = function() }
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_ui.lua):
--
--   U1  Buffer temporal (nvim_create_buf(false, true)), bufhidden = 'wipe',
--       modifiable = false.
--   U2  Ventana flotante: relative = 'editor', centrada, style = 'minimal',
--       border = 'rounded' (explícito: si no, manda 'winborder'), title
--       ' pandoc ' y footer ' q salir · ? ayuda '. Recibe el foco.
--   U3  Alto = número de líneas. Ancho = la línea más ancha EN PANTALLA
--       (vim.fn.strdisplaywidth) + 2.
--   U4  Pinta las líneas de render y un extmark por resaltado, en el
--       namespace 'pandoc_dispatch'. Antes de repintar borra el namespace.
--   U5  Un keymap local (nowait) por cada tecla de fsm.keys(catalog). Cada
--       tecla: fsm.step → guarda el estado → ejecuta la acción.
--   U6  Acciones. Quien decide si el menú se cierra es la FSM (screen):
--         warn            → vim.notify(msg, WARN)
--         screen 'closed' → CIERRA PRIMERO y después on_action(action) si es
--                           run, repeat u other (7.3), para que el buffer actual sea el
--                           documento (close no llama a on_action)
--         si no           → on_action(action) si es help, y repinta
--   U7  WinLeave del menú → se cierra, sin on_action.
--   U8  close() es idempotente. Abrir con un menú abierto cierra el anterior.
--   U9  Define PandocDispatchTitle/Key/On/Inapt con default = true (enlazan a
--       Title, Special, DiagnosticOk y Comment): si el usuario ya los
--       definió, se respetan.

local M = {}

local fsm = require('pandoc_dispatch.fsm')
local render = require('pandoc_dispatch.render')

-- Siempre devuelve el mismo id para el mismo nombre: basta con pedirlo una vez.
local NS = vim.api.nvim_create_namespace('pandoc_dispatch')

-- U9
local LINKS = {
  PandocDispatchTitle = 'Title',
  PandocDispatchKey = 'Special',
  PandocDispatchOn = 'DiagnosticOk',
  PandocDispatchInapt = 'Comment',
}

-- Acciones que no son de la UI: se entregan a quien abrió el menú.
local FORWARD = { run = true, ['repeat'] = true, help = true, other = true } -- other: 7.3

-- El menú abierto, si hay uno (U8).
---@type pd.Menu?
local current

local function define_highlights()
  for name, link in pairs(LINKS) do
    vim.api.nvim_set_hl(0, name, { link = link, default = true })
  end
end

-- U3: tamaño en celdas de pantalla, no en bytes.
local function size(lines)
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  return width + 2, #lines
end

---@param opts pd.MenuOpts
---@return pd.Menu
function M.open(opts)
  define_highlights()
  if current then
    current.close()
  end

  local state = fsm.initial(opts.toggles)
  local first = render.render(state, opts.catalog, opts.applies)

  -- U1
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'

  -- U2
  local width, height = size(first.lines)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = 'editor',
    row = math.floor((vim.o.lines - height) / 2),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = 'minimal',
    border = 'rounded',
    title = ' pandoc ',
    footer = ' q salir · ? ayuda ',
  })

  local group = vim.api.nvim_create_augroup('pandoc_dispatch_menu', { clear = true })
  local closed = false

  local menu ---@type pd.Menu

  -- U8: idempotente. Puede llegar dos veces: la tecla q cierra la ventana y
  -- el cierre dispara WinLeave, que vuelve a llamar aquí.
  local function close()
    if closed then
      return
    end
    closed = true
    vim.api.nvim_del_augroup_by_id(group)
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true) -- bufhidden=wipe borra el buffer
    end
    if current == menu then
      current = nil
    end
  end

  menu = {
    buf = buf,
    win = win,
    state = function()
      return state
    end,
    close = close,
  }

  -- U4
  local function paint(out)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, out.lines)
    vim.bo[buf].modifiable = false

    vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
    for _, h in ipairs(out.highlights) do
      vim.api.nvim_buf_set_extmark(buf, NS, h[1], h[2], {
        end_row = h[1],
        end_col = h[3],
        hl_group = h[4],
      })
    end

    local w, hh = size(out.lines)
    vim.api.nvim_win_set_config(win, { width = w, height = hh })
  end

  -- U5, U6
  local function press(key)
    local action
    state, action = fsm.step(state, key, opts.catalog)

    if action.kind == 'warn' then
      vim.notify('pandoc-dispatch: ' .. action.msg, vim.log.levels.WARN)
    end

    if state.screen == 'closed' then
      close() -- primero cerrar: el foco vuelve al documento
      if FORWARD[action.kind] then
        opts.on_action(action)
      end
      return
    end

    if FORWARD[action.kind] then
      opts.on_action(action)
    end
    paint(render.render(state, opts.catalog, opts.applies))
  end

  for _, key in ipairs(fsm.keys(opts.catalog)) do
    vim.keymap.set('n', key, function()
      press(key)
    end, { buffer = buf, nowait = true })
  end

  -- U7
  vim.api.nvim_create_autocmd('WinLeave', {
    group = group,
    buffer = buf,
    callback = close,
  })

  paint(first)
  current = menu
  return menu
end

return M
