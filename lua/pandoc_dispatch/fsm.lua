-- fsm.lua — state machine of the menu. PURE module.
--
-- No vim, io, os or require: the test runner loads it in an isolated environment.
-- The catalog (targets and toggles, with their keys) comes in as an argument.
--
-- State (pd.MenuState):
--   { screen = 'root' | 'toggles' | 'group' | 'help' | 'closed',
--     target = target id (only in 'group'),
--     toggles = { [id] = true|false } }
--
-- Action (pd.MenuAction), always with kind:
--   { kind = 'none' }
--   { kind = 'close' }
--   { kind = 'run', target = id, mode = 'file'|'open'|'buffer', toggles = {…} }
--   { kind = 'repeat' }
--   { kind = 'other', toggles = {…} }                 -- 7.3: another format
--   { kind = 'warn', msg = '…' }
--
-- Contract (every rule has at least one case in tests/unit/test_fsm.lua):
--
--   F1  initial(toggles) → { screen = 'root', toggles = copy of toggles or {} }.
--   F2  step(state, key, catalog) → new_state, action. Modifies NEITHER state
--       nor catalog: always returns a new table.
--   F3  root, '-' → toggles. toggles, key of a toggle → root, with
--       toggles[id] = not toggles[id] (true / false, never nil on change).
--   F4  root, key of a target → group, with target = id.
--   F5  group, 'f' / 'o' / 'b' → closed, with action run (mode file / open /
--       buffer) and a COPY of toggles.
--   F6  group of a binary target, 'b' → stays in group; warn that mentions
--       "binario".
--   F7  'q' or '<Esc>' on any screen → closed, close.
--   F8  '<BS>' in toggles or group → root, none. In root → root, none.
--   F9  root, '.' → closed, repeat. root, '?' → help, none (7.4).
--   F10 Key without a transition → same screen, warn that includes the key.
--   F11 The keys of targets and toggles come from the catalog, not from here.
--   F12 Toggles are kept while navigating (entering and leaving group…).
--   F13 In 'closed' any key → closed, none.
--   F14 keys(catalog) → sorted list, without repeats, of ALL the keys the
--       FSM understands (special ones, modes and the catalog's). The UI
--       makes one keymap for each.
--   F15 (7.3) root, 'x' → closed, { kind = 'other', toggles = COPY }: whoever
--       opened the menu asks for the format. 'x' is a special key.
--   F16 (7.4) help, '?' or '<BS>' → root, none. 'q'/'<Esc>' close (F7). Any
--       other key → warn (F10). Toggles are kept (F12).

local M = {}

-- Keys of the FSM itself (the catalog's are added in keys()).
local CLOSE = { q = true, ['<Esc>'] = true }
local MODES = { f = 'file', o = 'open', b = 'buffer' } -- F5: key → mode
local SPECIAL = { 'q', '<Esc>', '<BS>', '-', '.', '?', 'x' }

-- A new table every time: a shared constant could be modified from
-- outside and would change for every call.
local function none()
  return { kind = 'none' }
end

-- One-level copy: toggles are { id = boolean }, nothing more is needed.
local function copy(t)
  local c = {}
  for k, v in pairs(t or {}) do
    c[k] = v
  end
  return c
end

-- F2: every new state is created here, with ITS OWN toggles.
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
  return new_state('root', toggles) -- F1: a copy; the caller keeps theirs
end

-- One function per screen: each one only knows its keys.

local function step_root(state, key, catalog)
  if key == '-' then
    return new_state('toggles', state.toggles), none()
  elseif key == '.' then
    return new_state('closed', state.toggles), { kind = 'repeat' } -- F9
  elseif key == '?' then
    return new_state('help', state.toggles), none() -- F9: help is a screen (7.4)
  elseif key == 'x' then
    -- F15: the format is asked by whoever opened the menu, with the menu closed.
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

  -- CAREFUL: here the lookup is by id (the state keeps the id), not by key.
  local target = find_by(catalog.targets, 'id', state.target)
  if mode == 'buffer' and target and target.binary then -- F6
    return new_state('group', state.toggles, state.target),
      { kind = 'warn', msg = ('%s es binario: no se puede mandar a un buffer'):format(state.target) }
  end

  -- F5: the action carries its own copy; the UI may keep it or change it.
  return new_state('closed', state.toggles),
    { kind = 'run', target = state.target, mode = mode, toggles = copy(state.toggles) }
end

-- F16: help is read-only. q, <Esc> and <BS> are already handled by M.step.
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
  -- First, what is the same on every screen.
  if state.screen == 'closed' then -- F13
    return new_state('closed', state.toggles), none()
  end
  if CLOSE[key] then -- F7
    return new_state('closed', state.toggles), { kind = 'close' }
  end
  if key == '<BS>' then -- F8 (in root too: back to root)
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

  table.sort(out) -- F14; besides, pairs(MODES) has no order
  return out
end

return M
