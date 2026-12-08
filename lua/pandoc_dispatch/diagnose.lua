-- diagnose.lua — traduce el resultado de pandoc a algo que entienda una persona.
-- Módulo PURO: sin vim, io, os ni require.
--
-- Contrato de parse(res, log) → pd.Diagnosis
-- res tiene la forma de vim.SystemCompleted: { code, signal, stderr }.
-- (cada regla tiene al menos un caso en tests/unit/test_diagnose.lua):
--
--   D1  ok = (code == 0 y signal == 0). OJO: al cancelar con kill(15),
--       vim.system da code = 0 y signal = 15, así que eso NO es éxito.
--   D2  stderr puede ser nil o ''; se trata igual. Las líneas se parten por
--       '\n', se les quitan los espacios finales y se ignoran las vacías.
--   D3  Éxito sin stderr: summary = 'ok', items = {}.
--   D4  Éxito con stderr: cada aviso es un item { type = 'W' }.
--       Una línea que NO empieza por espacio abre un aviso nuevo; una que
--       empieza por espacio continúa el anterior (se une con un espacio y
--       sin los espacios iniciales). Al principio se quita '[WARNING] '.
--       summary = '1 aviso' o 'N avisos'.
--   D5  Señal: code 124 → 'tiempo agotado' (timeout de vim.system); otro
--       code → 'cancelado', con items = {} (lo pidió el usuario).
--   D6  Código distinto de 0, sin señal; summary según el código:
--         43 → 'error de LaTeX'
--         47 → 'motor de PDF no encontrado'
--          6 → 'opción no válida'
--          N → 'pandoc salió con código N'
--   D7  Items de un error (D5 timeout y D6):
--       - el primero es { type = 'E' } con la línea más útil del stderr:
--         con 43, la primera que empieza por '! ' (sin el '! ');
--         en otro caso, la primera línea. Sin líneas → el summary.
--       - después, el resto de líneas del stderr como { type = '' }, en
--         orden, sin espacios iniciales y sin repetir la que ya se usó en
--         el primer item.
--   D8  cancelled = true solo en el caso 'cancelado' de D5; false en todos
--       los demás (incluido el timeout). Quien llama no debe deducirlo del
--       summary, que es texto para el usuario.
--   D9  log: las entradas del log JSON de pandoc ya decodificadas (o nil).
--       Las de verbosity 'WARNING' se emparejan EN ORDEN con los avisos de
--       D4; si la entrada tiene source y line, el aviso gana source, lnum
--       (= line) y col (= column, si la hay). Si el número de entradas
--       WARNING no es el número de avisos, no se empareja nada: mejor sin
--       posición que con una equivocada. Las demás (INFO…) se ignoran.
--   D10 El item E de un error con el texto 'at "<fichero>" (line N, column M)'
--       gana source = <fichero>, lnum = N, col = M (errores de YAML y de
--       sintaxis: pandoc no escribe log cuando falla así).
--   Sin posición, los items no llevan source, lnum ni col.
--   D11 Solo con 43 (LaTeX): antes de elegir la línea principal se quita el
--       ruido de TeX: 'Error producing PDF.', 'Type X to quit…', 'or enter
--       new name…', 'Enter file name:', '! Emergency stop.', '<read *>',
--       'Type  H <return>…', '...' y 'See the … documentation for
--       explanation.'. Las líneas 'l.NN …' se quedan.
--   D12 Solo con 43: el prefijo de las continuaciones de un paquete,
--       '(babel)   ', se quita.
--   D13 Solo con 43: después del E van items { type = 'I' } con acciones:
--       - "File `X' not found" → "falta X: sudo dnf install 'tex(X)'
--         (TeX Live: tlmgr search --global --file X)"; summary 'falta X'.
--       - "babel Error: Unknown option 'L'" → "falta el idioma L de babel:
--         sudo dnf install 'tex(L.ldf)'"; summary 'falta el idioma L'.
--       - "Undefined control sequence" → "comando LaTeX desconocido: mira la
--         línea N del .tex" (N de la primera 'l.N …'; sin ella, sin "la
--         línea N"); summary 'comando LaTeX desconocido'.
--       - Siempre, la última: 'exporta a LaTeX (tecla l) con los mismos
--         conmutadores para ver el .tex'.
--       Orden de los items: E, acciones I, contexto ''.
--   D14 Con cualquier código: 'HasCallStack backtrace:' y todo lo que le
--       sigue es ruido de Haskell y se descarta. "X: withBinaryFile: does
--       not exist" con X acabado en .yaml/.yml → summary 'defaults file no
--       encontrado: X'.
--
-- parse no modifica sus argumentos.

local M = {}

local function lines(s)
  local out = {}
  for l in ((s or '') .. '\n'):gmatch('(.-)\n') do
    -- quitar los espacios finales de l
    l = l:gsub('%s+$', '')
    -- si l no queda vacia, añadirla a out
    if l ~= '' then out[#out + 1] = l end
  end
  return out
end

-- D6: resumen de los códigos de salida conocidos de pandoc.
local SUMMARY = {
  [6] = 'opción no válida',
  [43] = 'error de LaTeX',
  [47] = 'motor de PDF no encontrado',
}

-- D4: una línea indentada continúa el aviso anterior; si no, abre uno nuevo.
local function warnings(ls)
  local items = {}
  for _, l in ipairs(ls) do
    local last = items[#items]
    if last and l:match('^%s') then
      last.text = last.text .. ' ' .. (l:gsub('^%s+', ''))
    else
      items[#items + 1] = { type = 'W', text = (l:gsub('^%[WARNING%] ', '')) }
    end
  end
  return items
end

-- D7: índice de la línea más útil del stderr (nil si no hay líneas).
local function main_line(ls, code)
  if code == 43 then
    for i, l in ipairs(ls) do
      if l:sub(1, 2) == '! ' then
        return i
      end
    end
  end
  return ls[1] and 1 or nil
end

-- D11: líneas de TeX que no dicen nada a quien escribe el documento.
-- Se comparan sin los espacios iniciales.
local TEX_NOISE = {
  '^Error producing PDF%.$',
  '^Type X to quit',
  '^or enter new name',
  '^Enter file name:',
  '^! Emergency stop%.$',
  '^<read %*>$',
  '^Type%s+H <return>',
  '^%.%.%.$',
  '^See the .* documentation for explanation%.$',
}

local function is_noise(l)
  for _, pattern in ipairs(TEX_NOISE) do
    if l:find(pattern) then
      return true
    end
  end
  return false
end

-- D11, D12: el stderr de LaTeX sin ruido y sin el prefijo '(babel)   '.
local function clean_tex(ls)
  local out = {}
  for _, l in ipairs(ls) do
    l = l:gsub('^%s+', ''):gsub('^%(%a+%)%s+', '')
    if not is_noise(l) then
      out[#out + 1] = l
    end
  end
  return out
end

local EXPORT_TEX = 'exporta a LaTeX (tecla l) con los mismos conmutadores para ver el .tex'

-- D13: de la línea principal de un error de LaTeX a lo que el usuario puede
-- hacer. Devuelve las acciones (la genérica siempre la última) y un summary
-- más útil que 'error de LaTeX', o nil si el error no es uno conocido.
---@param text string la línea principal, sin '! '
---@param ls string[] las líneas ya limpias (para buscar 'l.N')
---@return string[] actions
---@return string|nil summary
local function tex_actions(text, ls)
  local file = text:match("File `(.-)' not found")
  if file then
    return {
      ("falta %s: sudo dnf install 'tex(%s)' (TeX Live: tlmgr search --global --file %s)")
        :format(file, file, file),
      EXPORT_TEX,
    }, 'falta ' .. file
  end

  local lang = text:match("babel Error: Unknown option '(.-)'")
  if lang then
    return {
      ("falta el idioma %s de babel: sudo dnf install 'tex(%s.ldf)'"):format(lang, lang),
      EXPORT_TEX,
    }, 'falta el idioma ' .. lang
  end

  if text:find('Undefined control sequence', 1, true) then
    local where
    for _, l in ipairs(ls) do
      where = where or l:match('^l%.(%d+)')
    end
    local action = 'comando LaTeX desconocido'
    if where then
      action = ('%s: mira la línea %s del .tex'):format(action, where)
    end
    return { action, EXPORT_TEX }, 'comando LaTeX desconocido'
  end

  return { EXPORT_TEX }, nil
end

-- D7: texto de la línea principal ('! ' fuera) o nil.
local function main_text(ls, main)
  local text = main and ls[main]
  if text and text:sub(1, 2) == '! ' then
    text = text:sub(3)
  end
  return text
end

-- D7: un item E con la línea más útil, las acciones (D13) y el contexto.
local function errors(ls, code, summary)
  local main = main_line(ls, code)
  local text = main_text(ls, main) or summary

  local items = { { type = 'E', text = text } }
  -- D10: 'Error parsing YAML metadata at "doc.md" (line 1, column 1):'
  local source, lnum, col = text:match('at "(.-)" %(line (%d+), column (%d+)%)')
  if source then
    items[1].source, items[1].lnum, items[1].col = source, tonumber(lnum), tonumber(col)
  end
  if code == 43 then
    for _, action in ipairs((tex_actions(text, ls))) do
      items[#items + 1] = { type = 'I', text = action }
    end
  end
  for i, l in ipairs(ls) do
    if i ~= main then
      items[#items + 1] = { type = '', text = (l:gsub('^%s+', '')) }
    end
  end
  return items
end

-- D9: posición de cada aviso, sacada del log JSON. Modifica items, que son
-- tablas recién creadas por warnings(); el log solo se lee.
local function attach_positions(items, log)
  local entries = {}
  for _, entry in ipairs(log or {}) do
    if entry.verbosity == 'WARNING' then
      entries[#entries + 1] = entry
    end
  end
  -- Emparejar por orden solo vale si hay los mismos en los dos sitios.
  if #entries ~= #items then
    return
  end
  for i, item in ipairs(items) do
    local entry = entries[i]
    if entry.source and entry.line then
      item.source, item.lnum, item.col = entry.source, entry.line, entry.column
    end
  end
end

---@param res { code: integer, signal: integer, stderr?: string }
---@param log? table[] entradas del log JSON de pandoc, ya decodificadas
---@return pd.Diagnosis
function M.parse(res, log)
  local ls = lines(res.stderr)
  -- D14: el backtrace de Haskell no le dice nada al usuario. Antes que nada.
  for i, l in ipairs(ls) do
    if l:find('^HasCallStack backtrace:') then
      ls = { unpack(ls, 1, i - 1) }
      break
    end
  end

  -- D1, D3, D4: éxito, con o sin avisos.
  if res.code == 0 and res.signal == 0 then
    local items = warnings(ls)
    attach_positions(items, log)
    local n = #items
    local summary
    if n == 0 then
      summary = 'ok'
    elseif n == 1 then
      summary = '1 aviso'
    else
      summary = n .. ' avisos'
    end
    return { ok = true, summary = summary, items = items, cancelled = false }
  end

  -- D5: señales. Cancelar no es un error: no hay nada que enseñar.
  local summary
  if res.signal ~= 0 then
    if res.code ~= 124 then
      return { ok = false, summary = 'cancelado', items = {}, cancelled = true } -- D8
    end
    summary = 'tiempo agotado'
  else
    -- D6
    summary = SUMMARY[res.code] or ('pandoc salió con código %d'):format(res.code)
    -- D14: 'pandoc: X.yaml: withBinaryFile: does not exist (…)'
    local missing = (ls[1] or ''):match('^pandoc: (.-%.ya?ml): withBinaryFile: does not exist')
    if missing then
      summary = 'defaults file no encontrado: ' .. missing
    end
    if res.code == 43 then
      ls = clean_tex(ls) -- D11, D12: ANTES de elegir la línea principal
      local _, better = tex_actions(main_text(ls, main_line(ls, 43)) or '', ls)
      summary = better or summary -- D13
    end
  end

  return { ok = false, summary = summary, items = errors(ls, res.code, summary), cancelled = false }
end

return M
