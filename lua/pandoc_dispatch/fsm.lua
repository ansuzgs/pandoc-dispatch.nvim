-- fsm.lua — máquina de estados del menú. Módulo PURO.
--
-- Sin vim, io, os ni require: lo carga el runner en un entorno aislado.
-- El catálogo (destinos y conmutadores, con sus teclas) llega como argumento.
--
-- Estado (pd.MenuState):
--   { screen = 'root' | 'toggles' | 'group' | 'help' | 'closed',
--     target = id del destino (solo en 'group'),
--     toggles = { [id] = true|false } }
--
-- Acción (pd.MenuAction), siempre con kind:
--   { kind = 'none' }
--   { kind = 'close' }
--   { kind = 'run', target = id, mode = 'file'|'open'|'buffer', toggles = {…} }
--   { kind = 'repeat' }
--   { kind = 'other', toggles = {…} }                 -- 7.3: otro formato
--   { kind = 'warn', msg = '…' }
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_fsm.lua):
--
--   F1  initial(toggles) → { screen = 'root', toggles = copia de toggles o {} }.
--   F2  step(state, key, catalog) → new_state, action. NO modifica state ni
--       catalog: devuelve siempre una tabla nueva.
--   F3  root, '-' → toggles. toggles, tecla de un conmutador → root, con
--       toggles[id] = not toggles[id] (true / false, nunca nil al cambiar).
--   F4  root, tecla de un destino → group, con target = id.
--   F5  group, 'f' / 'o' / 'b' → closed, con action run (modo file / open /
--       buffer) y una COPIA de toggles.
--   F6  group de un destino binary, 'b' → sigue en group; warn que menciona
--       "binario".
--   F7  'q' o '<Esc>' en cualquier pantalla → closed, close.
--   F8  '<BS>' en toggles o group → root, none. En root → root, none.
--   F9  root, '.' → closed, repeat. root, '?' → help, none (7.4).
--   F10 Tecla sin transición → misma pantalla, warn que incluye la tecla.
--   F11 Las teclas de destinos y conmutadores salen del catálogo, no de aquí.
--   F12 Los conmutadores se conservan al navegar (entrar y salir de group…).
--   F13 En 'closed' cualquier tecla → closed, none.
--   F14 keys(catalog) → lista ordenada y sin repetir de TODAS las teclas que
--       la FSM entiende (especiales, modos y las del catálogo). La UI hace un
--       keymap por cada una.
--   F15 (7.3) root, 'x' → closed, { kind = 'other', toggles = COPIA }: quien
--       abrió el menú pregunta el formato. 'x' es una tecla especial.
--   F16 (7.4) help, '?' o '<BS>' → root, none. 'q'/'<Esc>' cierran (F7). Otra
--       tecla → warn (F10). Los conmutadores se conservan (F12).

local M = {}

-- Teclas de la propia FSM (las del catálogo se añaden en keys()).
local CLOSE = { q = true, ['<Esc>'] = true }
local MODES = { f = 'file', o = 'open', b = 'buffer' } -- F5: tecla → modo
local SPECIAL = { 'q', '<Esc>', '<BS>', '-', '.', '?', 'x' }

-- Una tabla nueva cada vez: una constante compartida se podría modificar
-- desde fuera y cambiaría para todas las llamadas.
local function none()
  return { kind = 'none' }
end

-- Copia de un nivel: los conmutadores son { id = boolean }, no hace falta más.
local function copy(t)
  local c = {}
  for k, v in pairs(t or {}) do
    c[k] = v
  end
  return c
end

-- F2: todo estado nuevo se crea aquí, con SUS PROPIOS conmutadores.
local function new_state(screen, toggles, target)
  return { screen = screen, toggles = copy(toggles), target = target }
end

local function find_by(list, field, value)
  for _, item in ipairs(list) do
    if item[field] == value then
      return item
    end
  end
  return nil
end

-- F10
local function unknown(key)
  return { kind = 'warn', msg = ('la tecla %s no hace nada aquí'):format(key) }
end

---@param toggles? table<string, boolean>
---@return pd.MenuState
function M.initial(toggles)
  return new_state('root', toggles) -- F1: copia; quien llama conserva la suya
end

-- Una función por pantalla: cada una solo conoce sus teclas.

local function step_root(state, key, catalog)
  if key == '-' then
    return new_state('toggles', state.toggles), none()
  elseif key == '.' then
    return new_state('closed', state.toggles), { kind = 'repeat' } -- F9
  elseif key == '?' then
    return new_state('help', state.toggles), none() -- F9: la ayuda es una pantalla (7.4)
  elseif key == 'x' then
    -- F15: el formato lo pregunta quien abrió el menú, con el menú cerrado.
    return new_state('closed', state.toggles), { kind = 'other', toggles = copy(state.toggles) }
  end

  local target = find_by(catalog.targets, 'key', key) -- F4, F11
  if target then
    return new_state('group', state.toggles, target.id), none()
  end
  return new_state('root', state.toggles), unknown(key)
end

local function step_toggles(state, key, catalog)
  local toggle = find_by(catalog.toggles, 'key', key) -- F3, F11
  if not toggle then
    return new_state('toggles', state.toggles), unknown(key)
  end
  local s = new_state('root', state.toggles)
  s.toggles[toggle.id] = not s.toggles[toggle.id] -- nil → true, true → false
  return s, none()
end

local function step_group(state, key, catalog)
  local mode = MODES[key]
  if not mode then
    return new_state('group', state.toggles, state.target), unknown(key)
  end

  -- OJO: aquí se busca por id (el estado guarda el id), no por tecla.
  local target = find_by(catalog.targets, 'id', state.target)
  if mode == 'buffer' and target and target.binary then -- F6
    return new_state('group', state.toggles, state.target),
      { kind = 'warn', msg = ('%s es binario: no se puede mandar a un buffer'):format(state.target) }
  end

  -- F5: la acción lleva su propia copia; la UI puede guardarla o tocarla.
  return new_state('closed', state.toggles),
    { kind = 'run', target = state.target, mode = mode, toggles = copy(state.toggles) }
end

-- F16: en la ayuda solo se lee. q, <Esc> y <BS> ya los trata M.step.
local function step_help(state, key)
  if key == '?' then
    return new_state('root', state.toggles), none()
  end
  return new_state('help', state.toggles), unknown(key)
end

local STEPS = { root = step_root, toggles = step_toggles, group = step_group, help = step_help }

---@param state pd.MenuState
---@param key string
---@param catalog { targets: pd.Target[], toggles: pd.Toggle[] }
---@return pd.MenuState new_state
---@return pd.MenuAction action
function M.step(state, key, catalog)
  -- Primero lo que vale igual en todas las pantallas.
  if state.screen == 'closed' then -- F13
    return new_state('closed', state.toggles), none()
  end
  if CLOSE[key] then -- F7
    return new_state('closed', state.toggles), { kind = 'close' }
  end
  if key == '<BS>' then -- F8 (en root también: vuelve a root)
    return new_state('root', state.toggles), none()
  end

  return STEPS[state.screen](state, key, catalog)
end

---@param catalog { targets: pd.Target[], toggles: pd.Toggle[] }
---@return string[]
function M.keys(catalog)
  local seen, out = {}, {}
  local function add(key)
    if not seen[key] then
      seen[key] = true
      out[#out + 1] = key
    end
  end

  for _, key in ipairs(SPECIAL) do add(key) end
  for key in pairs(MODES) do add(key) end
  for _, item in ipairs(catalog.targets) do add(item.key) end
  for _, item in ipairs(catalog.toggles) do add(item.key) end

  table.sort(out) -- F14; además pairs(MODES) no tiene orden
  return out
end

return M
