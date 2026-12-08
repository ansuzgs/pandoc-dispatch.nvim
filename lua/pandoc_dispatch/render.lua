-- render.lua — del estado del menú a texto y resaltado. Módulo PURO.
--
-- Sin vim, io, os ni require: lo carga el runner en un entorno aislado.
-- Recibe el catálogo y la regla "¿este conmutador aplica a este writer?"
-- (argv.applies) como argumentos: la regla vive en un solo sitio.
--
-- render(state, catalog, applies) → {
--   lines = string[],
--   highlights = { { row, col_start, col_end, group }, … },
-- }
-- row empieza en 0; col_start/col_end son BYTES, col_end excluido (como
-- nvim_buf_set_extmark). La UI los pasa a la API sin hacer cuentas.
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_render.lua):
--
--   R1  Formato de las líneas:
--         título:      ' ' .. texto
--         conmutador:  '   ' .. key .. '  ' .. ('[x]' o '[ ]') .. ' ' .. label
--         destino:     '   ' .. key .. '  ' .. label
--         modo:        '   ' .. key .. '  ' .. texto del modo
--       Entre la sección de conmutadores y la de abajo, una línea vacía.
--   R2  Títulos de la sección de conmutadores: root → 'Conmutadores  (-)';
--       toggles → 'Conmutadores: pulsa una tecla'; group → 'Conmutadores'.
--   R3  Sección de abajo: en root y toggles, título 'Exportar' y un destino
--       por línea (orden del catálogo) y, la última, 'x  Otro formato…' (7.3,
--       con su Key como un destino más); en group, título = label del destino
--       y los modos f 'a fichero', o 'a fichero y abrir', b 'a buffer'.
--   R4  Resaltado:
--         PandocDispatchTitle  el texto del título (sin el espacio inicial)
--         PandocDispatchKey    la tecla (1 carácter, col 3)
--         PandocDispatchOn     el '[x]' de los activos (cols 6–9)
--         PandocDispatchInapt  la línea ENTERA (0 a #línea) de lo que no
--                              aplica; esa línea no lleva Key ni On.
--   R5  Inapt: en group, cada conmutador con applies(toggle, writer) falso,
--       y la línea 'b' si el destino es binary. En root y toggles no hay
--       writer elegido: nada es Inapt.
--   R6  closed → { lines = {}, highlights = {} }.
--   R7  render no modifica sus argumentos.
--   R9  (7.4) help: en vez de las dos secciones, tres, separadas por una
--       línea vacía:
--         ' Ayuda  (? o <BS> para volver)' y los items
--             - 'cambiar un conmutador', . 'repetir la última exportación',
--             x 'otro formato de pandoc', q 'cerrar'
--         ' Conmutadores' y un item por conmutador: su flag, y
--             ' + --standalone' si needs_standalone.
--         ' Destinos' y un item por destino: writer .. ' → .' .. ext, y
--             ' (binario)' si binary, ' · -d ' .. defaults si lleva defaults.
--       Al final (8.1), una línea vacía y el título ':help pandoc-dispatch'.
--       Resaltado como en R4: Title en los títulos, Key en las teclas; nada
--       de On ni Inapt.
--   R8  applies se llama como applies(toggle, writer, target): el tercer
--       argumento (el destino entero) permite a la cáscara pintar en gris lo
--       que trae el defaults file del destino (argv.applies lo ignora).

local M = {}

local HL = {
  title = 'PandocDispatchTitle',
  key = 'PandocDispatchKey',
  on = 'PandocDispatchOn',
  inapt = 'PandocDispatchInapt',
}

-- R2
local TOGGLES_TITLE = {
  root = 'Conmutadores  (-)',
  toggles = 'Conmutadores: pulsa una tecla',
  group = 'Conmutadores',
}

-- R3: un array, no una tabla { f = … }: el orden de las líneas importa.
local MODES = {
  { key = 'f', text = 'a fichero' },
  { key = 'o', text = 'a fichero y abrir' },
  { key = 'b', text = 'a buffer' },
}

-- Columnas fijas del formato de R1 (bytes, empezando en 0):
--   '   t  [x] Tabla…'
--    0123456789
local KEY_COL = 3
local ON_FROM, ON_TO = 6, 9

---@param state pd.MenuState
---@param catalog { targets: pd.Target[], toggles: pd.Toggle[] }
---@param applies fun(toggle: pd.Toggle, writer: string, target?: pd.Target): boolean
---@return { lines: string[], highlights: { [1]: integer, [2]: integer, [3]: integer, [4]: string }[] }
function M.render(state, catalog, applies)
  local lines, highlights = {}, {}
  if state.screen == 'closed' then -- R6
    return { lines = lines, highlights = highlights }
  end

  -- Añade una línea y devuelve su fila (empieza en 0, como la API).
  local function add(line)
    lines[#lines + 1] = line
    return #lines - 1
  end

  local function hl(row, from, to, group)
    highlights[#highlights + 1] = { row, from, to, group }
  end

  local function title(text)
    local line = ' ' .. text
    hl(add(line), 1, #line, HL.title) -- # cuenta BYTES: justo lo que quiere la API
  end

  -- on: nil = sin casilla (destinos y modos); true/false = conmutador.
  local function item(key, text, on, inapt)
    local box = ''
    if on ~= nil then
      box = (on and '[x]' or '[ ]') .. ' '
    end
    local line = '   ' .. key .. '  ' .. box .. text
    local row = add(line)

    if inapt then -- R4: la línea entera en gris, sin Key ni On
      hl(row, 0, #line, HL.inapt)
      return
    end
    hl(row, KEY_COL, KEY_COL + 1, HL.key)
    if on then
      hl(row, ON_FROM, ON_TO, HL.on)
    end
  end

  -- R9: la ayuda sustituye a las dos secciones. Sale del catálogo, así que
  -- también explica los destinos y conmutadores que haya añadido el usuario.
  if state.screen == 'help' then
    title('Ayuda  (? o <BS> para volver)')
    item('-', 'cambiar un conmutador')
    item('.', 'repetir la última exportación')
    item('x', 'otro formato de pandoc')
    item('q', 'cerrar')
    add('')
    title('Conmutadores')
    for _, toggle in ipairs(catalog.toggles) do
      item(toggle.key, toggle.flag .. (toggle.needs_standalone and ' + --standalone' or ''))
    end
    add('')
    title('Destinos')
    for _, t in ipairs(catalog.targets) do
      item(t.key, t.writer .. ' → .' .. t.ext
        .. (t.binary and ' (binario)' or '')
        .. (t.defaults and (' · -d ' .. t.defaults) or ''))
    end
    add('')
    title(':help pandoc-dispatch') -- el resto está en la vimdoc (8.1)
    return { lines = lines, highlights = highlights }
  end

  -- En group hay destino elegido; en root y toggles, no (R5).
  local target
  if state.screen == 'group' then
    for _, t in ipairs(catalog.targets) do
      if t.id == state.target then -- por id: el estado guarda el id
        target = t
      end
    end
  end

  -- Sección de conmutadores
  title(TOGGLES_TITLE[state.screen])
  for _, toggle in ipairs(catalog.toggles) do
    local on = state.toggles[toggle.id] == true -- false y nil: desactivado
    local inapt = target ~= nil and not applies(toggle, target.writer, target) -- R8
    item(toggle.key, toggle.label, on, inapt)
  end
  add('')

  -- Sección de abajo (R3)
  if target then
    title(target.label)
    for _, mode in ipairs(MODES) do
      item(mode.key, mode.text, nil, mode.key == 'b' and target.binary) -- R5
    end
  else
    title('Exportar')
    for _, t in ipairs(catalog.targets) do
      item(t.key, t.label)
    end
    item('x', 'Otro formato…') -- R3, 7.3
  end

  return { lines = lines, highlights = highlights }
end

return M
