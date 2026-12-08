-- formats.lua — los formatos de salida que tiene el pandoc instalado.
-- Módulo PURO: sin vim, io, os ni require. Quien lanza
-- 'pandoc --list-output-formats' (y guarda el resultado) es init.lua.
--
-- parse(stdout)          → table<string, true>   conjunto de formatos
-- unknown(targets, set)  → pd.Target[]           destinos sin writer en set
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_formats.lua):
--
--   W1  parse: un formato por línea; sin espacios alrededor, sin \r y sin
--       líneas vacías. stdout nil o vacío → {}.
--   W2  unknown: los destinos cuyo writer, sin extensiones ('markdown+smart',
--       'gfm-raw_html+x' → 'markdown', 'gfm'), no está en set. En el orden
--       del catálogo; los mismos objetos de targets, no copias.
--
-- Ninguna función modifica sus argumentos.

local M = {}

---@param stdout? string
---@return table<string, true>
function M.parse(stdout)
  local set = {}
  for line in ((stdout or '') .. '\n'):gmatch('(.-)\n') do
    local name = line:match('^%s*(.-)%s*$') -- %s incluye el \r de CRLF
    if name ~= '' then
      set[name] = true
    end
  end
  return set
end

---@param targets pd.Target[]
---@param set table<string, true>
---@return pd.Target[]
function M.unknown(targets, set)
  local out = {}
  for _, target in ipairs(targets) do
    -- W2: 'gfm-raw_html+x' → 'gfm'. pandoc solo lista el nombre base.
    if not set[target.writer:match('^[^+-]+')] then
      out[#out + 1] = target
    end
  end
  return out
end

return M
