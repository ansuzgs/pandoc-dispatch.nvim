-- config.lua — la configuración del usuario (vim.g.pandoc_dispatch) mezclada
-- con los valores por defecto y validada. Sin setup(): basta con la variable.
--
--   vim.g.pandoc_dispatch = {
--     cmd = 'pandoc', pdf_engine = 'xelatex', timeout = 120000, open = true,
--     readers = { quarto = 'markdown', org = false },   -- añadir / quitar
--     targets = {
--       html = { key = 'w' },                          -- cambiar campos
--       epub = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub',
--                binary = true, implicit_standalone = true },  -- nuevo
--       docx = false,                                  -- quitar
--     },
--     toggles = { citeproc = { key = 'b' } },          -- mismas reglas
--   }
--
-- M.defaults            valores por defecto (cmd, pdf_engine, timeout, open,
--                       y readers/targets/toggles de targets.lua).
-- M.resolve(user) → pd.Config | nil, err
-- M.get()         → M.resolve(vim.g.pandoc_dispatch)
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_config.lua):
--
--   C1  resolve(nil) = una COPIA de defaults: modificar el resultado no
--       cambia defaults. resolve no modifica la tabla del usuario.
--   C2  cmd, pdf_engine (string), timeout (number), open (boolean): el
--       valor del usuario reemplaza al de defaults.
--   C3  readers: mezcla clave a clave; un valor false quita la entrada.
--   C4  targets y toggles se configuran como mapas id → tabla | false:
--       - id existente: solo cambian los campos dados; conserva su posición;
--       - id nuevo: se añade AL FINAL; varios nuevos, ordenados por id;
--       - false: se quita.
--       El resultado es un array (el orden del menú) y cada entrada lleva su
--       campo id = la clave del mapa.
--   C5  Validación: cada campo de un destino o conmutador del resultado
--       tiene que tener su tipo (key: un solo carácter; label, writer, ext,
--       flag: string; binary, implicit_standalone, needs_standalone:
--       boolean; applies_to: lista de strings; los dos últimos, opcionales).
--       Un destino nuevo incompleto es un error.
--   C6  Un error devuelve nil, err; err nombra la ruta del campo:
--       'targets.epub.writer', 'readers.quarto', 'timeout'… Si
--       vim.g.pandoc_dispatch no es una tabla, la ruta es 'pandoc_dispatch'.
--   C7  Claves desconocidas (erratas): se ignoran aquí; las avisa
--       :checkhealth (5.3).

local M = {}

local catalog = require('pandoc_dispatch.targets')

-- Copias: targets.lua es de solo lectura para todo el plugin.
M.defaults = {
  cmd = 'pandoc',
  pdf_engine = 'xelatex',
  timeout = 120000, -- ms
  open = true, -- abrir el resultado si M.run no recibe modo
  readers = vim.deepcopy(catalog.readers),
  targets = vim.deepcopy(catalog.targets),
  toggles = vim.deepcopy(catalog.toggles),
}

-- Validadores para vim.validate: un tipo de Lua o una función.
local function is_key(v)
  return type(v) == 'string' and vim.fn.strchars(v) == 1 -- caracteres, no bytes: 'ñ' vale
end

local function is_string_list(v)
  if type(v) ~= 'table' or not vim.islist(v) then
    return false
  end
  for _, item in ipairs(v) do
    if type(item) ~= 'string' then
      return false
    end
  end
  return true
end

-- campo → { validador, opcional, descripción para el mensaje }
local SCALARS = {
  cmd = { 'string' },
  pdf_engine = { 'string' },
  timeout = { 'number' },
  open = { 'boolean' },
}

local TARGET = {
  key = { is_key, false, 'un solo carácter' },
  label = { 'string' },
  writer = { 'string' },
  ext = { 'string' },
  binary = { 'boolean' },
  implicit_standalone = { 'boolean' },
}

local TOGGLE = {
  key = { is_key, false, 'un solo carácter' },
  label = { 'string' },
  flag = { 'string' },
  needs_standalone = { 'boolean', true },
  applies_to = { is_string_list, true, 'una lista de writers' },
}

-- vim.validate lanza un error que ya empieza por el nombre (la ruta):
-- 'targets.html.key: expected un solo carácter, got ab'. Lo convertimos en
-- false, err (C6).
local function check(path, value, spec)
  local ok, err = pcall(vim.validate, path, value, spec[1], spec[2], spec[3])
  return ok, not ok and err or nil
end

local function table_or_nil(path, value)
  return check(path, value, { 'table', true })
end

-- C4: base (array con id) + user (mapa id → tabla | false) → array nuevo.
local function merge_by_id(base, user, path, schema)
  local ok, err = table_or_nil(path, user)
  if not ok then
    return nil, err
  end
  user = user or {}

  local out, known = {}, {}
  for _, item in ipairs(base) do
    known[item.id] = true
    local change = user[item.id]
    if change == nil then
      out[#out + 1] = vim.deepcopy(item)
    elseif change ~= false then
      ok, err = check(path .. '.' .. item.id, change, { 'table', false, 'una tabla o false' })
      if not ok then
        return nil, err
      end
      -- La última tabla gana: los campos del usuario pisan los del defecto.
      out[#out + 1] = vim.tbl_extend('force', vim.deepcopy(item), vim.deepcopy(change), { id = item.id })
    end
  end

  -- Nuevos: al final y ordenados por id (pairs no tiene orden).
  local new = {}
  for id, change in pairs(user) do
    if not known[id] and change ~= false then
      ok, err = check(path .. '.' .. id, change, { 'table', false, 'una tabla o false' })
      if not ok then
        return nil, err
      end
      new[#new + 1] = id
    end
  end
  table.sort(new)
  for _, id in ipairs(new) do
    out[#out + 1] = vim.tbl_extend('force', vim.deepcopy(user[id]), { id = id })
  end

  -- C5: se valida el RESULTADO de la mezcla: { key = 'w' } sobre html es
  -- válido; un destino nuevo sin writer, no.
  for _, item in ipairs(out) do
    local prefix = path .. '.' .. item.id .. '.'
    for field, spec in pairs(schema) do
      ok, err = check(prefix .. field, item[field], spec)
      if not ok then
        return nil, err
      end
    end
  end
  return out
end

---@param user table|nil
---@return pd.Config|nil
---@return string|nil err
function M.resolve(user)
  local ok, err = table_or_nil('pandoc_dispatch', user)
  if not ok then
    return nil, err
  end
  user = user or {}
  local cfg = vim.deepcopy(M.defaults) -- C1: nunca se devuelve defaults

  -- C2
  for key, spec in pairs(SCALARS) do
    if user[key] ~= nil then
      ok, err = check(key, user[key], spec)
      if not ok then
        return nil, err
      end
      cfg[key] = user[key]
    end
  end

  -- C3
  ok, err = table_or_nil('readers', user.readers)
  if not ok then
    return nil, err
  end
  for filetype, reader in pairs(user.readers or {}) do
    if reader == false then
      cfg.readers[filetype] = nil
    else
      ok, err = check('readers.' .. filetype, reader, { 'string', false, 'string o false' })
      if not ok then
        return nil, err
      end
      cfg.readers[filetype] = reader
    end
  end

  -- C4, C5
  cfg.targets, err = merge_by_id(M.defaults.targets, user.targets, 'targets', TARGET)
  if not cfg.targets then
    return nil, err
  end
  cfg.toggles, err = merge_by_id(M.defaults.toggles, user.toggles, 'toggles', TOGGLE)
  if not cfg.toggles then
    return nil, err
  end
  return cfg
end

-- Se llama en cada acción: cambiar vim.g vale ya, sin reiniciar. vim.g
-- devuelve una copia, así que resolve nunca toca la variable del usuario.
---@return pd.Config|nil
---@return string|nil err
function M.get()
  return M.resolve(vim.g.pandoc_dispatch)
end

return M
