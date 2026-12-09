-- tests/unit/test_sections.lua — specification of sections.lua (v0.4)
--
-- sections is PURE: it finds the headings of a Markdown document and the
-- section around a line. The integration suite checks the ids against the
-- real pandoc (A8).
--
-- Rules M1–M5 are in the header of lua/pandoc_dispatch/sections.lua.

local function load(t)
  return t.load_pure('pandoc_dispatch.sections')
end

local DOC = {
  '---',                       -- 1
  'title: Tesis',              -- 2
  '---',                       -- 3  not a setext heading: YAML
  '',                          -- 4
  'Preámbulo sin encabezado.', -- 5
  '',                          -- 6
  '# Introducción',            -- 7
  '',                          -- 8
  'texto intro',               -- 9
  '',                          -- 10
  '## Motivación',             -- 11
  '',                          -- 12
  'texto motivación',          -- 13
  '',                          -- 14
  '```sh',                     -- 15
  '# no es un encabezado',     -- 16
  '```',                       -- 17
  '',                          -- 18
  'Métodos',                   -- 19
  '=======',                   -- 20
  '',                          -- 21
  'texto métodos',             -- 22
  '',                          -- 23
  'Detalle',                   -- 24
  '-------',                   -- 25
  '',                          -- 26
  'texto detalle',             -- 27
  '',                          -- 28
  '# Introducción',            -- 29
  '',                          -- 30
  'final',                     -- 31
}

-- The titles of headings(lines), for compact comparisons.
local function titles(t, lines)
  return vim.tbl_map(function(h) return h.title end, load(t).headings(lines))
end

local function ids(t, lines)
  return vim.tbl_map(function(h) return h.id end, load(t).headings(lines))
end

-- The heading lines with a blank line before each one.
local function doc_of(...)
  local out = {}
  for _, h in ipairs({ ... }) do
    vim.list_extend(out, { h, '' })
  end
  return out
end

local suite = {}

-- M1 ---------------------------------------------------------------------------
suite.test_01_headings = function(t)
  t.eq(load(t).headings(DOC), {
    { lnum = 7, level = 1, title = 'Introducción', id = 'introducción' },
    { lnum = 11, level = 2, title = 'Motivación', id = 'motivación' },
    { lnum = 19, level = 1, title = 'Métodos', id = 'métodos' },
    { lnum = 24, level = 2, title = 'Detalle', id = 'detalle' },
    { lnum = 29, level = 1, title = 'Introducción', id = 'introducción-1' },
  })
end

suite.test_02_the_innermost_section = function(t)
  t.eq(load(t).find(DOC, 13),
    { first = 11, last = 18, level = 2, title = 'Motivación', id = 'motivación' },
    'up to the line before the next heading of level <= 2')
end

suite.test_03_on_a_heading_its_whole_section = function(t)
  local sec = load(t).find(DOC, 7)
  t.eq(sec and { sec.first, sec.last }, { 7, 18 }, 'the chapter, with its subsection')
end

suite.test_04_code_belongs_to_its_section = function(t)
  local sec = load(t).find(DOC, 16)
  t.eq(sec and sec.id, 'motivación')
end

suite.test_05_setext = function(t)
  local m = load(t)
  local on_underline, inside = m.find(DOC, 20), m.find(DOC, 27)
  t.eq(on_underline and { on_underline.first, on_underline.last, on_underline.level }, { 19, 28, 1 },
    'the underline belongs to its heading; to the next level-1 heading')
  t.eq(inside and { inside.first, inside.last, inside.level, inside.id }, { 24, 28, 2, 'detalle' })
end

suite.test_06_the_last_section_to_the_end = function(t)
  local sec = load(t).find(DOC, 31)
  t.eq(sec and { sec.first, sec.last, sec.id }, { 29, 31, 'introducción-1' })
end

-- M2 ---------------------------------------------------------------------------
suite.test_07_atx_forms = function(t)
  t.eq(titles(t, doc_of(
    '## Cerrado ##',
    ' # Un espacio',         -- pandoc's markdown: no indentation at all
    '    # Cuatro espacios', -- code
    '####### Siete',         -- not a heading
    '#etiqueta',             -- an Obsidian tag, not a heading
    '# C# y F#',             -- the closing run goes, even attached
    '###### Seis'
  )), { 'Cerrado', 'C# y F', 'Seis' })
  local h = load(t).headings({ '## Cerrado ##' })
  t.eq(h[1] and h[1].level, 2)
end

suite.test_08_only_after_a_blank_line = function(t)
  t.eq(titles(t, { '# Primera', 'texto', '# No', '', '# Sí' }), { 'Primera', 'Sí' },
    'line 1 is a heading; one right after a line of text is not')
  t.eq(titles(t, { '---', 'a: 1', '---', '# Tras el YAML' }), { 'Tras el YAML' },
    'right after the YAML block')
end

suite.test_09_setext_needs_text = function(t)
  t.eq(titles(t, { '# Uno', '', '---', '', '===', '', 'Dos', '---' }), { 'Uno', 'Dos' },
    'a --- or === after a blank line is a rule or text, not a heading')
  t.eq(titles(t, { 'Título', '===' }), { 'Título' }, 'at the start of the document')
  t.eq(titles(t, { '# A', '', 'Texto', '  ===', '', 'Otro', '  ---', '', '  Sangrado', '---' }), { 'A', 'Sangrado' },
    'the underline is not indented; the text may be')
end

suite.test_10_fences = function(t)
  t.eq(titles(t, {
    -- A blank line before each '# dentro': without the fence, it would be
    -- a heading.
    '# Uno', '', '````md', '```', '', '# dentro', '```', '````', '', '# Dos', '',
    '~~~', '', '# dentro', '~~~', '', '# Tres', '', '  ```', '', '# dentro', '  ```', '', '# Cuatro', '',
    '```', '', '# sin cerrar',
  }), { 'Uno', 'Dos', 'Tres', 'Cuatro', 'sin cerrar' },
    'a shorter fence does not close; ~~~ and indented fences too; a fence never closed opens no block')
end

suite.test_17_yaml_blocks_later_in_the_document = function(t)
  t.eq(titles(t, {
    '# A', '', 'texto', '', '---', 'author: X', '---', '', -- metadata, not 'author: X'
    '# B', '', '---', '---', '',                           -- an empty block, not a heading
    '# C', '', '---', '', 'Regla', '---', '',              -- '---' then blank: a rule
    '# D', '', '---', 'sin: cerrar', '', '# E',            -- never closed: E is not swallowed
  }), { 'A', 'B', 'C', 'Regla', 'D', 'E' })
end

suite.test_18_the_start_of_a_block = function(t)
  local h = load(t).headings({
    '# Z', '# A', '---',                    -- after a heading; the underline wins
    '```', 'c', '```', '# B',               -- after a code block
    'Texto', '---', '# C', '',              -- after a setext heading
    '---', 'x: 1', '---', '# D',            -- after a YAML block
    'a', 'b', '---', 'x: 1', '', '# E', '', -- b is a paragraph line: no block, E stays
    '```', 'c', '```', '---', 'x: 1', '', '# swallowed', '', '---', '# F',
  })
  t.eq(vim.tbl_map(function(x) return { x.level, x.title } end, h), {
    { 1, 'Z' }, { 2, '# A' }, { 1, 'B' }, { 2, 'Texto' }, { 1, 'C' }, { 1, 'D' }, { 1, 'E' }, { 1, 'F' },
  }, 'after a code block a YAML block starts too, and swallows a heading')
end

-- M3 ---------------------------------------------------------------------------
suite.test_11_no_section = function(t)
  local m = load(t)
  for _, lnum in ipairs({ 5, 2, 0, 32 }) do
    local sec, err = m.find(DOC, lnum)
    t.eq(sec, nil, 'line ' .. lnum)
    t.ok(type(err) == 'string' and err:find(tostring(lnum), 1, true),
      'the error names line ' .. lnum .. ': ' .. tostring(err))
  end
  t.eq(m.find({ 'sin', 'encabezados' }, 1), nil)
  t.eq(m.headings({}), {})
end

-- M4 ---------------------------------------------------------------------------
suite.test_12_ids_like_pandoc = function(t)
  t.eq(ids(t, doc_of(
    '# Introducción a la Física',
    '# Uso de *pandoc* y `vim`',
    '# 2. Resultados',
    '# ¿Qué es ÉSTO?',
    '# Ver [la guía](http://x.org) ya',
    '# snake_case y v1.2',
    '# !!!',
    '# Ñandú ÀÉÎÕÜ'
  )), {
    'introducción-a-la-física', 'uso-de-pandoc-y-vim', 'resultados', 'qué-es-ésto',
    'ver-la-guía-ya', 'snake_case-y-v1.2', 'section', 'ñandú-àéîõü',
  })
end

suite.test_13_explicit_id = function(t)
  local h = load(t).headings(doc_of('# Con id {#propio .clase}', '## Otro {#b}', '# Sin número {-}',
    '# Tampoco {.unnumbered}'))
  t.eq(h[1] and { h[1].title, h[1].id }, { 'Con id', 'propio' }, 'the attributes are not part of the title')
  t.eq(h[2] and h[2].id, 'b')
  t.eq(h[3] and { h[3].title, h[3].id }, { 'Sin número', 'sin-número' }, 'no #id: the auto one')
  t.eq(h[4] and { h[4].title, h[4].id }, { 'Tampoco', 'tampoco' })
end

suite.test_14_repeated_ids = function(t)
  t.eq(ids(t, doc_of('# Notas', '## Notas', '# Otra', '# Notas')), { 'notas', 'notas-1', 'otra', 'notas-2' })
end

-- M5 ---------------------------------------------------------------------------
suite.test_15_find_by_id = function(t)
  local m = load(t)
  local again = m.find_by_id(DOC, 'introducción-1')
  t.eq(again and { again.first, again.last }, { 29, 31 })
  t.eq(m.find_by_id(DOC, 'motivación'), m.find(DOC, 13), 'the same section as find')
  local sec, err = m.find_by_id(DOC, 'nope')
  t.eq(sec, nil)
  t.eq(err, 'section not found: nope')
end

suite.test_16_does_not_modify_the_lines = function(t)
  local copy = vim.deepcopy(DOC)
  local m = load(t)
  m.headings(copy)
  m.find(copy, 13)
  m.find_by_id(copy, 'detalle')
  t.eq(copy, DOC)
end

return suite
