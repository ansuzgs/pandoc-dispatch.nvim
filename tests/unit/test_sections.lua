-- tests/unit/test_sections.lua — specification of sections.lua (v0.4, M6–M7 v0.5)
--
-- sections is PURE: it finds the headings of a Markdown document and the
-- section around a line. The integration suite checks the ids against the
-- real pandoc (A8).
--
-- Rules M1–M7 are in the header of lua/pandoc_dispatch/sections.lua.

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

-- M6 ---------------------------------------------------------------------------

-- Notes and link references, defined far from where they are used.
local NOTES = {
  '---',                                              -- 1
  'title: Notas',                                     -- 2
  '---',                                              -- 3
  '',                                                 -- 4
  '# Uno',                                            -- 5
  '',                                                 -- 6
  'Texto[^a] con [enlace][Ref], `[^falsa]` y[^b].',   -- 7
  '',                                                 -- 8
  '[^antes]: Definida en Uno, usada en Dos.',         -- 9
  '',                                                 -- 10
  '# Dos',                                            -- 11
  '',                                                 -- 12
  'Usa[^antes], un [atajo] y [vacío][].',             -- 13
  '',                                                 -- 14
  '```',                                              -- 15
  '[^codigo] y [ref] en código',                      -- 16
  '[^b]: no es una definición',                       -- 17
  '```',                                              -- 18
  '',                                                 -- 19
  '# Notas',                                          -- 20
  '',                                                 -- 21
  '[^a]: Nota a, con los [datos].',                   -- 22
  'sigue perezosa.',                                  -- 23
  '[^b]: Nota b.',                                    -- 24
  '',                                                 -- 25
  '    Segundo párrafo de b.',                        -- 26
  '',                                                 -- 27
  'Fuera de las notas.',                              -- 28
  '',                                                 -- 29
  '[ref]: https://r.org',                             -- 30
  '    "Título de ref"',                              -- 31
  '[atajo]: https://a.org',                           -- 32
  '[Vacío]: https://v.org',                           -- 33
  '[datos]: https://d.org',                           -- 34
  '[sin-usar]: https://n.org',                        -- 35
  '[^codigo]: solo se usa dentro del código',         -- 36
  '[^falsa]: solo aparece en código en línea',        -- 37
}

suite.test_19_needed_definitions = function(t)
  -- a (lazy line 23) uses datos; b has an indented paragraph and ends
  -- before 28; [Ref] is ref, with its title on line 31; `[^falsa]` is
  -- code.
  t.eq(load(t).needed(NOTES, 7, 7), { { 22, 23 }, { 24, 26 }, { 30, 31 }, { 34, 34 } })
end

suite.test_20_defined_before_and_shortcuts = function(t)
  -- antes comes before the range; [atajo] and [vacío][] are references;
  -- what is inside the fenced code block is neither a use nor a definition.
  t.eq(load(t).needed(NOTES, 11, 19), { { 9, 9 }, { 32, 32 }, { 33, 33 } })
end

suite.test_21_definitions_in_the_range = function(t)
  local s = load(t)
  -- The section Notas has every definition it uses.
  t.eq(s.needed(NOTES, 20, 37), {})
  -- Uno defines antes, which it does not use: the label is not a use.
  t.eq(s.needed(NOTES, 5, 10), { { 22, 23 }, { 24, 26 }, { 30, 31 }, { 34, 34 } })
  -- Nothing used, nothing needed.
  t.eq(s.needed(NOTES, 20, 21), {})
end

suite.test_22_partly_in_the_range = function(t)
  -- b (24–26) is cut by the range: not added. a is in it; ref, atajo,
  -- vacío (line 13) and datos are not.
  t.eq(load(t).needed(NOTES, 7, 25), { { 30, 31 }, { 32, 32 }, { 33, 33 }, { 34, 34 } })
  -- A range that starts inside a note it uses: not added either, nor what
  -- the note uses on its lines before the range.
  local doc = { '[^n]: Nota con un [r]', 'que sigue aquí.', '', 'Texto[^n].', '', '[r]: https://r.org' }
  t.eq(load(t).needed(doc, 2, 4), {})
end

suite.test_23_only_at_the_start_of_a_block = function(t)
  local doc = {
    'Texto[^x] y [r][^y].',      -- 1
    'Párrafo',                   -- 2
    '[^x]: no es definición',    -- 3  in the middle of a paragraph
    '',                          -- 4
    '[^x]: esta sí',             -- 5
    '',                          -- 6
    '   [r]: https://r.org',     -- 7  3 spaces: still a definition
    '',                          -- 8
    '  [^y]: con dos espacios',  -- 9  also a note
  }
  t.eq(load(t).needed(doc, 1, 1), { { 5, 5 }, { 7, 7 }, { 9, 9 } })
end

suite.test_24_labels = function(t)
  local doc = {
    'A[^Nota] y [mi  REF].',     -- 1
    '',                          -- 2
    '[^nota]: otra nota',        -- 3  notes: as written
    '',                          -- 4
    '[Mi ref]: https://r.org',   -- 5  links: case and spaces ignored
  }
  t.eq(load(t).needed(doc, 1, 1), { { 5, 5 } })
end

suite.test_25_defined_twice = function(t)
  local s = load(t)
  local doc = { '[x]', '', '[x]: https://a.org', '[x]: https://b.org' }
  t.eq(s.needed(doc, 1, 1), { { 3, 3 }, { 4, 4 } })
  -- The label of a definition is not a use: the other one is not needed.
  local defs = { '[^n]: una', '', '[y]: https://a.org', '', 'texto', '', '[^n]: otra', '[y]: https://b.org' }
  t.eq(s.needed(defs, 1, 3), {})
end

suite.test_27_range_outside_the_document = function(t)
  -- slice reports the invalid range; needed must not fail first.
  t.eq(load(t).needed(NOTES, 30, 40), {})
  t.eq(load(t).needed({ 'A[^x]', '', '[^x]: n' }, 0, 1), { { 3, 3 } })
end

suite.test_26_needed_does_not_modify_the_lines = function(t)
  local doc = vim.deepcopy(NOTES)
  load(t).needed(doc, 7, 7)
  t.eq(doc, NOTES)
end

-- M7 ---------------------------------------------------------------------------
suite.test_28_unused_definitions = function(t)
  local s = load(t)
  -- Notas (20–37): a, b and datos are used by nobody in it; ref, atajo,
  -- Vacío, sin-usar, codigo and falsa neither. Everything goes.
  t.eq(s.unused(NOTES, 20, 37), {
    { 22, 23 }, { 24, 26 }, { 30, 31 }, { 32, 32 }, { 33, 33 }, { 34, 34 }, { 35, 35 }, { 36, 36 }, { 37, 37 },
  })
  -- Uno (5–10) does not use antes.
  t.eq(s.unused(NOTES, 5, 10), { { 9, 9 } })
  -- Dos uses antes from outside: nothing of its own to drop.
  t.eq(s.unused(NOTES, 11, 19), {})
end

suite.test_29_kept_definitions_use_others = function(t)
  local s = load(t)
  -- 7–37: line 7 uses a, ref and b, line 13 antes, atajo and Vacío; a
  -- uses datos. sin-usar goes, and codigo and falsa, used only in code.
  t.eq(s.unused(NOTES, 7, 37), { { 35, 35 }, { 36, 36 }, { 37, 37 } })
  -- 13–37: line 13 uses antes (outside, added); atajo and Vacío stay.
  t.eq(s.unused(NOTES, 13, 37), {
    { 22, 23 }, { 24, 26 }, { 30, 31 }, { 34, 34 }, { 35, 35 }, { 36, 36 }, { 37, 37 },
  })
end

suite.test_30_partial_definitions_stay = function(t)
  -- b (24–26) is cut by the range: its lines are text, never dropped.
  t.eq(load(t).unused(NOTES, 20, 25), { { 22, 23 } })
end

suite.test_31_unused_uses_nothing = function(t)
  local doc = {
    '# A',                         -- 1
    '',                            -- 2
    'Texto.',                      -- 3
    '',                            -- 4
    '[^n]: Sin usar, con un [r].', -- 5
    '',                            -- 6
    '# B',                         -- 7
    '',                            -- 8
    '[r]: https://r.org',          -- 9
  }
  local s = load(t)
  t.eq(s.unused(doc, 1, 6), { { 5, 5 } })
  t.eq(s.needed(doc, 1, 6), {}, 'the note goes, and so does what only it uses')
end

return suite
