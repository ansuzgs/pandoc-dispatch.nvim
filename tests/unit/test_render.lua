-- tests/unit/test_render.lua — specification of render.render()
--
-- render is pure: it gets the menu state, the catalog and the applies
-- function (argv's, injected). Rules R1–R9 are in the header of
-- lua/pandoc_dispatch/render.lua.

local TITLE, KEY, ON, INAPT =
  'PandocDispatchTitle', 'PandocDispatchKey', 'PandocDispatchOn', 'PandocDispatchInapt'

local function load(t)
  return t.load_pure('pandoc_dispatch.render'),
    t.load_pure('pandoc_dispatch.targets'),
    t.load_pure('pandoc_dispatch.argv').applies
end

local function state(screen, toggles, target)
  return { screen = screen, toggles = toggles or {}, target = target }
end

-- Highlights are compared as a SET: the order in which render produces
-- them is not part of the contract.
local function sorted(hls)
  local copy = {}
  for i, h in ipairs(hls) do
    copy[i] = h
  end
  table.sort(copy, function(a, b)
    if a[1] ~= b[1] then return a[1] < b[1] end
    if a[2] ~= b[2] then return a[2] < b[2] end
    return a[4] < b[4]
  end)
  return copy
end

-- Highlights of row `row`.
local function on_row(hls, row)
  local out = {}
  for _, h in ipairs(hls) do
    if h[1] == row then
      out[#out + 1] = h
    end
  end
  return sorted(out)
end

local ROOT_LINES = {
  ' Conmutadores  (-)',
  '   s  [ ] Documento completo',
  '   t  [ ] Tabla de contenidos',
  '   n  [ ] Numerar secciones',
  '   c  [ ] Citas (citeproc)',
  '',
  ' Exportar',
  '   h  HTML',
  '   p  PDF',
  '   d  Word (docx)',
  '   m  Markdown (GFM)',
  '   l  LaTeX (.tex)',
  '   x  Otro formato…', -- 7.3
}

local suite = {}

-- R1, R2, R3 -------------------------------------------------------------------
suite.test_01_root_lines = function(t)
  local render, catalog, applies = load(t)
  t.eq(render.render(state('root'), catalog, applies).lines, ROOT_LINES)
end

-- R4 ---------------------------------------------------------------------------
suite.test_02_root_full_highlighting = function(t)
  local render, catalog, applies = load(t)
  local out = render.render(state('root', { toc = true }), catalog, applies)

  t.eq(out.lines[3], '   t  [x] Tabla de contenidos')
  t.eq(sorted(out.highlights), sorted({
    { 0, 1, 18, TITLE },
    { 1, 3, 4, KEY },
    { 2, 3, 4, KEY }, { 2, 6, 9, ON },
    { 3, 3, 4, KEY },
    { 4, 3, 4, KEY },
    { 6, 1, 9, TITLE },
    { 7, 3, 4, KEY },
    { 8, 3, 4, KEY },
    { 9, 3, 4, KEY },
    { 10, 3, 4, KEY },
    { 11, 3, 4, KEY },
    { 12, 3, 4, KEY },
  }))
end

suite.test_03_false_is_off = function(t)
  local render, catalog, applies = load(t)
  local out = render.render(state('root', { toc = false }), catalog, applies)
  t.eq(out.lines[3], '   t  [ ] Tabla de contenidos')
  t.eq(on_row(out.highlights, 2), { { 2, 3, 4, KEY } }, 'a false gets no On')
end

-- R2 ---------------------------------------------------------------------------
suite.test_04_toggles_changes_the_title = function(t)
  local render, catalog, applies = load(t)
  local out = render.render(state('toggles'), catalog, applies)
  local expected = vim.deepcopy(ROOT_LINES)
  expected[1] = ' Conmutadores: pulsa una tecla'
  t.eq(out.lines, expected)
  t.eq(on_row(out.highlights, 0), { { 0, 1, #expected[1], TITLE } })
end

-- R3, R5 -------------------------------------------------------------------------
suite.test_05_md_group_toggle_that_does_not_apply = function(t)
  local render, catalog, applies = load(t)
  local out = render.render(state('group', { number_sections = true }, 'md'), catalog, applies)

  t.eq(out.lines, {
    ' Conmutadores',
    '   s  [ ] Documento completo',
    '   t  [ ] Tabla de contenidos',
    '   n  [x] Numerar secciones',
    '   c  [ ] Citas (citeproc)',
    '',
    ' Markdown (GFM)',
    '   f  a fichero',
    '   o  a fichero y abrir',
    '   b  a buffer',
  })
  -- number_sections does not apply to gfm: whole line Inapt, no Key or On.
  t.eq(on_row(out.highlights, 3), { { 3, 0, #out.lines[4], INAPT } })
  -- md is not binary: 'b' normal.
  t.eq(on_row(out.highlights, 9), { { 9, 3, 4, KEY } })
end

suite.test_06_pdf_group_buffer_greyed_out = function(t)
  local render, catalog, applies = load(t)
  local pdf = render.render(state('group', {}, 'pdf'), catalog, applies)
  local html = render.render(state('group', {}, 'html'), catalog, applies)

  t.eq(pdf.lines[10], '   b  a buffer')
  t.eq(on_row(pdf.highlights, 9), { { 9, 0, #pdf.lines[10], INAPT } }, 'pdf is binary')
  t.eq(on_row(html.highlights, 9), { { 9, 3, 4, KEY } }, 'html is not binary')
end

suite.test_07_group_title_is_the_label = function(t)
  local render, catalog, applies = load(t)
  local out = render.render(state('group', {}, 'docx'), catalog, applies)
  t.eq(out.lines[7], ' Word (docx)')
  t.eq(on_row(out.highlights, 6), { { 6, 1, #out.lines[7], TITLE } })
end

-- R5: at root no writer is chosen, nothing is Inapt ------------------------------
suite.test_08_root_never_inapt = function(t)
  local render, catalog = load(t)
  local never = function() return false end -- no toggle applies
  local out = render.render(state('root', { number_sections = true }), catalog, never)
  for _, h in ipairs(out.highlights) do
    t.ok(h[4] ~= INAPT, 'there must be no Inapt at root: ' .. vim.inspect(h))
  end
end

-- R5: applies is the injected one, not its own ------------------------------------
suite.test_09_uses_the_injected_applies = function(t)
  local render, catalog = load(t)
  local never = function() return false end
  local out = render.render(state('group', {}, 'html'), catalog, never)
  for row = 1, 4 do
    t.eq(on_row(out.highlights, row), { { row, 0, #out.lines[row + 1], INAPT } },
      ('with applies always false, the toggle of row %d must be greyed out'):format(row))
  end
end

-- R6 ---------------------------------------------------------------------------
suite.test_10_closed_empty = function(t)
  local render, catalog, applies = load(t)
  t.eq(render.render(state('closed'), catalog, applies), { lines = {}, highlights = {} })
end

-- R4: columns in BYTES ----------------------------------------------------------------
suite.test_11_bytes_with_accents = function(t)
  local render, _, applies = load(t)
  local catalog = {
    toggles = { { id = 'toc', key = 'i', label = 'Índice', flag = '--toc' } },
    targets = { { id = 'epub', key = 'e', label = 'Exportación EPUB', writer = 'epub', ext = 'epub', binary = true, implicit_standalone = true } },
  }
  local out = render.render(state('group', { toc = true }, 'epub'), catalog, applies)

  -- Each range must cut out exactly the expected text.
  local function text(h)
    return out.lines[h[1] + 1]:sub(h[2] + 1, h[3])
  end
  local got = {}
  for _, h in ipairs(sorted(out.highlights)) do
    got[#got + 1] = { h[4], text(h) }
  end
  t.eq(got, {
    { TITLE, 'Conmutadores' },
    { KEY, 'i' },
    { ON, '[x]' },
    { TITLE, 'Exportación EPUB' },
    { KEY, 'f' },
    { KEY, 'o' },
    { INAPT, '   b  a buffer' },
  })
end

-- R4: no range goes past its line, on any screen --------------------------------------
suite.test_12_ranges_inside_their_line = function(t)
  local render, catalog, applies = load(t)
  local states = {
    state('root', { toc = true, citeproc = true }),
    state('toggles', { standalone = true }),
    state('group', { number_sections = true }, 'md'),
    state('group', { toc = true }, 'pdf'),
  }
  for _, s in ipairs(states) do
    local out = render.render(s, catalog, applies)
    for _, h in ipairs(out.highlights) do
      local line = out.lines[h[1] + 1]
      t.ok(line and h[2] >= 0 and h[2] < h[3] and h[3] <= #line,
        ('range outside its line in %s: %s'):format(s.screen, vim.inspect(h)))
    end
  end
end

-- R7 ---------------------------------------------------------------------------
suite.test_13_does_not_modify_its_arguments = function(t)
  local render, catalog, applies = load(t)
  local s = state('group', { toc = true }, 'html')
  local before = vim.deepcopy({ s = s, catalog = catalog })
  render.render(s, catalog, applies)
  t.eq({ s = s, catalog = catalog }, before)
end

-- R8 ---------------------------------------------------------------------------
suite.test_14_applies_gets_the_target = function(t)
  local render, catalog, applies = load(t)
  local calls = {}
  local spy = function(toggle, writer, target)
    calls[#calls + 1] = { toggle.id, writer, target and target.id }
    return applies(toggle, writer)
  end
  render.render(state('group', {}, 'docx'), catalog, spy)
  t.eq(calls[1], { 'standalone', 'docx', 'docx' })
  t.eq(#calls, #catalog.toggles, 'one call per toggle')
end

-- R9 (7.4) ---------------------------------------------------------------------------
local HELP_LINES = {
  ' Ayuda  (? o <BS> para volver)',
  '   -  cambiar un conmutador',
  '   .  repetir la última exportación',
  '   x  otro formato de pandoc',
  '   q  cerrar',
  '',
  ' Conmutadores',
  '   s  --standalone',
  '   t  --toc + --standalone',
  '   n  --number-sections',
  '   c  --citeproc',
  '',
  ' Destinos',
  '   h  html → .html',
  '   p  pdf → .pdf (binario)',
  '   d  docx → .docx (binario)',
  '   m  gfm → .gfm.md',
  '   l  latex → .latex.tex',
  '',
  ' :help pandoc-dispatch', -- 8.1
}

suite.test_15_help_lines = function(t)
  local render, catalog, applies = load(t)
  t.eq(render.render(state('help', { toc = true }), catalog, applies).lines, HELP_LINES)
end

suite.test_16_help_highlighting = function(t)
  local render, catalog, applies = load(t)
  local out = render.render(state('help', { toc = true }), catalog, applies)
  local expected = {}
  for row, line in ipairs(HELP_LINES) do
    if line:sub(1, 3) == '   ' then
      expected[#expected + 1] = { row - 1, 3, 4, KEY }
    elseif line ~= '' then
      expected[#expected + 1] = { row - 1, 1, #line, TITLE }
    end
  end
  t.eq(sorted(out.highlights), sorted(expected), 'Title and Key; no On even with toc on')
end

suite.test_17_help_defaults = function(t)
  local render, catalog, applies = load(t)
  local cat = vim.deepcopy(catalog)
  cat.targets = { vim.tbl_extend('force', cat.targets[1], { defaults = 'informe' }) }
  local lines = render.render(state('help'), cat, applies).lines
  t.eq(lines[#lines - 2], '   h  html → .html · -d informe')
end

return suite
