-- argv.lua — construye la línea de comandos de pandoc. Módulo PURO.
--
-- Sin vim, io, os ni require: lo carga el runner en un entorno aislado.
-- Los catálogos (destinos y conmutadores) llegan como argumentos.
--
-- Contrato de build(req, targets, toggles) → pd.Command | nil, err
-- (cada regla tiene al menos un caso en tests/unit/test_argv.lua):
--
--   R1  req.path debe ser absoluta; si no, error.
--   R2  cwd = directorio de path; la entrada se pasa por nombre relativo.
--   R3  target_id desconocido → error que incluye el id.
--   R4  --from=<readers[filetype]>; filetype desconocido → sin --from.
--   R5  siempre --to=<writer>.
--   R6  conmutadores en el ORDEN DEL CATÁLOGO; un flag entra si está activo
--       y aplica al writer. Id del estado que no existe → error.
--   R7  --standalone una sola vez, antes que el resto de flags, si está activo
--       o lo pide un conmutador activo (needs_standalone), salvo que el destino
--       sea implicit_standalone.
--   R8  --pdf-engine=<pdf_engine> solo si el writer es pdf.
--   R9  modo file: --output=<base>.<ext> y output = ruta absoluta; si la
--       salida coincide con la entrada → error. Modo buffer: sin --output,
--       output = nil; destino binary → error.
--   R10 el argv acaba en '--', <entrada>.
--   R11 mode distinto de 'file' o 'buffer' → error; path sin nombre de
--       fichero (acaba en '/') → error; writer pdf sin pdf_engine → error.
--   R12 req.log (ruta) → --log=<ruta> justo antes de '--'. Sin log, nada.
--   R13 Destino con standalone = true → --standalone siempre (en el sitio y
--       una sola vez, como en R7): un .tex sin preámbulo no compila.
--   R14 Destino con defaults = 'X' → --defaults=X justo después de 'pandoc':
--       lo que venga detrás (los conmutadores) amplía o sustituye al perfil.
--   R15 req.provides (ids de conmutadores que el perfil ya trae, p. ej.
--       { citeproc = true }): esos conmutadores no emiten su flag aunque
--       estén activos. Sin provides, nada cambia.
--
-- Orden canónico:
--   pandoc [--defaults=…] --from=… --to=… [--standalone] [flags] [--pdf-engine=…] [--output=…] [--log=…] -- entrada
--
-- build no modifica ninguno de sus argumentos.

local M = {}

local function split_path(path)
  local dir, name = path:match('^(.*)/([^/]*)$')
  if dir == '' then
    dir = '/'
  end
  return dir, name
end

local function strip_ext(name)
  return name:match('^(.+)%.[^.]*$') or name
end

local function join(dir, name)
  if dir == '/' then
    return '/' .. name
  end
  return dir .. '/' .. name
end

local function find_by_id(list, id)
  for _, item in ipairs(list) do
    if item.id == id then
      return item
    end
  end
  return nil
end

-- ¿Aplica este conmutador a este writer? Pública: render.lua la recibe
-- inyectada para pintar en gris lo que build no emitiría (R6).
---@param toggle pd.Toggle
---@param writer string
---@return boolean
local function applies(toggle, writer)
  if toggle.applies_to == nil then
    return true
  end
  for _, w in ipairs(toggle.applies_to) do
    if w == writer then
      return true
    end
  end
  return false
end
M.applies = applies

---@param req pd.Request
---@param targets pd.Target[]
---@param toggles pd.Toggle[]
---@return pd.Command|nil
---@return string|nil err
function M.build(req, targets, toggles)
  if req.path:sub(1, 1) ~= '/' then
    return nil, ('la ruta debe ser absoluta: %s'):format(req.path)
  end

  if req.mode ~= 'file' and req.mode ~= 'buffer' then
    return nil, ('modo desconocido: %s'):format(tostring(req.mode))
  end

  local target = find_by_id(targets, req.target_id)
  if not target then
    return nil, ('destino desconocido: %s'):format(req.target_id)
  end

  if req.mode == 'buffer' and target.binary then
    return nil, ('%s es binario: no se puede exportar a un buffer'):format(target.id)
  end

  if target.writer == 'pdf' and type(req.pdf_engine) ~= 'string' then
    return nil, 'falta pdf_engine para exportar a pdf'
  end

  local dir, name = split_path(req.path)
  if name == '' then
    return nil, ('la ruta no tiene nombre de fichero: %s'):format(req.path)
  end
  local out_name = strip_ext(name) .. '.' .. target.ext
  local reader = req.readers[req.filetype]

  if req.mode == 'file' and out_name == name then
    return nil, ('la salida sobrescribiría la entrada: %s'):format(name)
  end

  for id in pairs(req.toggles) do
    if not find_by_id(toggles, id) then
      return nil, ('conmutador desconocido: %s'):format(id)
    end
  end

  -- Un conmutador cuenta si está activo en el estado y aplica al writer.
  -- R15: lo que ya trae el defaults file no se repite.
  local provides = req.provides or {}
  local function is_on(toggle)
    return req.toggles[toggle.id] and not provides[toggle.id] and applies(toggle, target.writer)
  end

  local want_standalone = target.standalone == true -- R13
  for _, toggle in ipairs(toggles) do
    if is_on(toggle) and (toggle.flag == '--standalone' or toggle.needs_standalone) then
      want_standalone = true
    end
  end

  local cmd = { 'pandoc' }
  -- R14: lo primero, para que todo lo que sigue lo amplíe o lo sustituya.
  if target.defaults then
    table.insert(cmd, '--defaults=' .. target.defaults)
  end
  if reader then
    table.insert(cmd, '--from=' .. reader)
  end
  table.insert(cmd, '--to=' .. target.writer)
  if want_standalone and not target.implicit_standalone then
    table.insert(cmd, '--standalone')
  end
  for _, toggle in ipairs(toggles) do
    if toggle.flag ~= '--standalone' and is_on(toggle) then
      table.insert(cmd, toggle.flag)
    end
  end
  if target.writer == 'pdf' then
    table.insert(cmd, '--pdf-engine=' .. req.pdf_engine)
  end

  local output = nil
  if req.mode == 'file' then
    table.insert(cmd, '--output=' .. out_name)
    output = join(dir, out_name)
  end
  -- R12
  if req.log then
    table.insert(cmd, '--log=' .. req.log)
  end
  table.insert(cmd, '--')
  table.insert(cmd, name)

  return { cmd = cmd, cwd = dir, output = output }
end

return M
