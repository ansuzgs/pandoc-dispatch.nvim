-- render.lua — from menu state to text and highlights. PURE module.
--
-- No vim, io, os or require: the test runner loads it in an isolated environment.
-- It gets the catalog and the rule "does this toggle apply to this writer?"
-- (argv.applies) as arguments: the rule lives in a single place.
--
-- render(state, catalog, applies) → {
--   lines = string[],
--   highlights = { { row, col_start, col_end, group }, … },
-- }
-- row starts at 0; col_start/col_end are BYTES, col_end excluded (as in
-- nvim_buf_set_extmark). The UI passes them to the API without arithmetic.
--
-- Contract (every rule has at least one case in tests/unit/test_render.lua):
--
--   R1  Line format:
--         title:       ' ' .. text
--         toggle:      '   ' .. key .. '  ' .. ('[x]' or '[ ]') .. ' ' .. label
--         target:      '   ' .. key .. '  ' .. label
--         mode:        '   ' .. key .. '  ' .. text of the mode
--       An empty line between the toggles section and the one below.
--   R2  Titles of the toggles section: root → 'Conmutadores  (-)';
--       toggles → 'Conmutadores: pulsa una tecla'; group → 'Conmutadores'.
--   R3  Lower section: in root and toggles, title 'Exportar' and one target
--       per line (catalog order) and, last, 'x  Otro formato…' (7.3, with
--       its Key like any target); in group, title = label of the target
--       and the modes f 'a fichero', o 'a fichero y abrir', b 'a buffer'.
--   R4  Highlights:
--         PandocDispatchTitle  the text of the title (without the leading space)
--         PandocDispatchKey    the key (1 character, col 3)
--         PandocDispatchOn     the '[x]' of active toggles (cols 6–9)
--         PandocDispatchInapt  the WHOLE line (0 to #line) of what does not
--                              apply; that line gets neither Key nor On.
--   R5  Inapt: in group, each toggle with applies(toggle, writer) false,
--       and the 'b' line if the target is binary. In root and toggles no
--       writer is chosen: nothing is Inapt.
--   R6  closed → { lines = {}, highlights = {} }.
--   R7  render modifies none of its arguments.
--   R9  (7.4) help: instead of the two sections, three, separated by an
--       empty line:
--         ' Ayuda  (? o <BS> para volver)' and the items
--             - 'cambiar un conmutador', . 'repetir la última exportación',
--             x 'otro formato de pandoc', q 'cerrar'
--         ' Conmutadores' and one item per toggle: its flag, plus
--             ' + --standalone' if needs_standalone.
--         ' Destinos' and one item per target: writer .. ' → .' .. ext, plus
--             ' (binario)' if binary, ' · -d ' .. defaults if it has defaults.
--       At the end (8.1), an empty line and the title ':help pandoc-dispatch'.
--       Highlights as in R4: Title on titles, Key on keys; no On and no
--       Inapt.
--   R8  applies is called as applies(toggle, writer, target): the third
--       argument (the whole target) lets the shell grey out what the
--       target's defaults file already enables (argv.applies ignores it).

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

-- R3: an array, not a { f = … } table: the order of the lines matters.
local MODES = {
  { key = 'f', text = 'a fichero' },
  { key = 'o', text = 'a fichero y abrir' },
  { key = 'b', text = 'a buffer' },
}

-- Fixed columns of the R1 format (bytes, starting at 0):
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

  -- Adds a line and returns its row (starting at 0, like the API).
  local function add(line)
    lines[#lines + 1] = line
    return #lines - 1
  end

  local function hl(row, from, to, group)
    highlights[#highlights + 1] = { row, from, to, group }
  end

  local function title(text)
    local line = ' ' .. text
    hl(add(line), 1, #line, HL.title) -- # counts BYTES: exactly what the API wants
  end

  -- on: nil = no checkbox (targets and modes); true/false = toggle.
  local function item(key, text, on, inapt)
    local box = ''
    if on ~= nil then
      box = (on and '[x]' or '[ ]') .. ' '
    end
    local line = '   ' .. key .. '  ' .. box .. text
    local row = add(line)

    if inapt then -- R4: the whole line greyed out, without Key or On
      hl(row, 0, #line, HL.inapt)
      return
    end
    hl(row, KEY_COL, KEY_COL + 1, HL.key)
    if on then
      hl(row, ON_FROM, ON_TO, HL.on)
    end
  end

  -- R9: help replaces the two sections. It comes from the catalog, so it
  -- also explains the targets and toggles the user has added.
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
    title(':help pandoc-dispatch') -- the rest is in the vimdoc (8.1)
    return { lines = lines, highlights = highlights }
  end

  -- In group a target is chosen; in root and toggles, not (R5).
  local target
  if state.screen == 'group' then
    for _, t in ipairs(catalog.targets) do
      if t.id == state.target then -- by id: the state keeps the id
        target = t
      end
    end
  end

  -- Toggles section
  title(TOGGLES_TITLE[state.screen])
  for _, toggle in ipairs(catalog.toggles) do
    local on = state.toggles[toggle.id] == true -- false and nil: off
    local inapt = target ~= nil and not applies(toggle, target.writer, target) -- R8
    item(toggle.key, toggle.label, on, inapt)
  end
  add('')

  -- Lower section (R3)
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
