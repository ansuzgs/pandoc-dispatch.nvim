-- tests/unit/test_selection.lua — specification of selection.lua (v0.2)
--
-- selection is PURE: it turns a range of lines of the document into the
-- text pandoc reads from stdin, and maps the lines pandoc reports back to
-- the document.
--
-- Rules Y1–Y7 are in the header of lua/pandoc_dispatch/selection.lua.

local function load(t)
  return t.load_pure('pandoc_dispatch.selection')
end

local DOC = {
  '---',             -- 1
  'title: Informe',  -- 2
  '---',             -- 3
  '',                -- 4
  '# Uno',           -- 5
  'texto uno',       -- 6
  '',                -- 7
  '# Dos',           -- 8
  'texto dos',       -- 9
}

local suite = {}

-- Y1 ---------------------------------------------------------------------------
suite.test_01_yaml_is_prepended = function(t)
  local sel = load(t).slice(DOC, 8, 9)
  t.eq(sel, {
    lines = { '---', 'title: Informe', '---', '# Dos', 'texto dos' },
    first = 8, last = 9, yaml = 3,
  })
end

suite.test_02_yaml_closed_with_dots = function(t)
  local doc = { '---', 'lang: es', '...', 'a', 'b' }
  local sel = load(t).slice(doc, 5, 5)
  t.eq(sel and sel.lines, { '---', 'lang: es', '...', 'b' })
  t.eq(sel and sel.yaml, 3)
end

suite.test_03_right_after_the_block = function(t)
  local sel = load(t).slice(DOC, 4, 5)
  t.eq(sel and sel.yaml, 3, 'line 4 is already after the block')
end

-- Y2 ---------------------------------------------------------------------------
suite.test_04_range_that_touches_the_block = function(t)
  local sel = load(t).slice(DOC, 2, 6)
  t.eq(sel, { lines = { 'title: Informe', '---', '', '# Uno', 'texto uno' }, first = 2, last = 6, yaml = 0 })
  t.eq(load(t).slice(DOC, 3, 3).yaml, 0, 'the closing line is part of the block')
end

suite.test_05_no_block = function(t)
  local doc = { '# Uno', 'a', '---', 'b' } -- a '---' that is a rule, not YAML
  t.eq(load(t).slice(doc, 2, 4), { lines = { 'a', '---', 'b' }, first = 2, last = 4, yaml = 0 })
end

suite.test_06_unclosed_block = function(t)
  local doc = { '---', 'title: x', '', 'texto' }
  t.eq(load(t).slice(doc, 4, 4).yaml, 0, 'not a YAML block: do not prepend half a document')
end

-- Y3 ---------------------------------------------------------------------------
suite.test_07_map_with_yaml = function(t)
  local s = load(t)
  local sel = s.slice(DOC, 8, 9)
  t.eq({ s.map(sel, 1), s.map(sel, 3), s.map(sel, 4), s.map(sel, 5) }, { 1, 3, 8, 9 })
end

suite.test_08_map_without_yaml = function(t)
  local s = load(t)
  local sel = s.slice(DOC, 3, 9) -- touches the block: nothing prepended
  t.eq({ s.map(sel, 1), s.map(sel, 7) }, { 3, 9 })
end

-- Y4 ---------------------------------------------------------------------------
suite.test_09_invalid_ranges = function(t)
  local s = load(t)
  for _, r in ipairs({ { 0, 2 }, { 3, 10 }, { 5, 4 } }) do
    local sel, err = s.slice(DOC, r[1], r[2])
    t.eq(sel, nil, vim.inspect(r))
    t.ok(type(err) == 'string' and err:find(r[1] .. '-' .. r[2], 1, true), vim.inspect(r) .. ' → ' .. tostring(err))
  end
end

suite.test_10_does_not_modify_the_lines = function(t)
  local doc = vim.deepcopy(DOC)
  load(t).slice(doc, 8, 9)
  t.eq(doc, DOC)
end

-- Y5 ---------------------------------------------------------------------------
local NOTES = {
  '---',              -- 1
  'title: Notas',     -- 2
  '---',              -- 3
  '',                 -- 4
  '# Uno',            -- 5
  'Texto[^a] [r].',   -- 6
  '',                 -- 7
  '# Notas',          -- 8
  '',                 -- 9
  '[^a]: Nota a.',    -- 10
  '',                 -- 11
  '    Segundo.',     -- 12
  '',                 -- 13
  '[r]: https://r',   -- 14
}

suite.test_11_definitions_are_appended = function(t)
  local sel = load(t).slice(NOTES, 5, 6, { { 10, 12 }, { 14, 14 } })
  t.eq(sel, {
    lines = {
      '---', 'title: Notas', '---',           -- 1–3
      '# Uno', 'Texto[^a] [r].',              -- 4–5
      '', '[^a]: Nota a.', '', '    Segundo.', -- 6–9
      '', '[r]: https://r',                   -- 10–11
    },
    first = 5, last = 6, yaml = 3,
    extra = { { first = 10, last = 12, at = 7 }, { first = 14, last = 14, at = 11 } },
  })
end

suite.test_12_no_definitions_no_extra = function(t)
  local s = load(t)
  t.eq(s.slice(NOTES, 5, 6, {}), s.slice(NOTES, 5, 6))
  t.eq(s.slice(NOTES, 5, 6).extra, nil)
end

suite.test_13_invalid_extra = function(t)
  local sel, err = load(t).slice(NOTES, 5, 6, { { 10, 12 }, { 14, 15 } })
  t.eq(sel, nil)
  t.ok(type(err) == 'string' and err:find('14-15', 1, true), tostring(err))
end

-- Y6 ---------------------------------------------------------------------------
suite.test_14_map_with_definitions = function(t)
  local s = load(t)
  local sel = s.slice(NOTES, 5, 6, { { 10, 12 }, { 14, 14 } })
  local got = {}
  for n = 1, 12 do
    got[n] = s.map(sel, n)
  end
  t.eq(got, {
    1, 2, 3,        -- YAML
    5, 6,           -- the range
    10, 10, 11, 12, -- blank → the note's first line; the note
    14, 14,         -- blank → the reference; the reference
    15,             -- after the end: counted from the last one
  })
end

suite.test_15_does_not_modify_extra = function(t)
  local extra = { { 10, 12 }, { 14, 14 } }
  load(t).slice(NOTES, 5, 6, extra)
  t.eq(extra, { { 10, 12 }, { 14, 14 } })
end

-- Y7 ---------------------------------------------------------------------------
suite.test_16_blank_definitions = function(t)
  local s = load(t)
  local sel = s.slice(NOTES, 8, 14, nil, { { 10, 12 }, { 14, 14 } })
  -- '# Notas', then lines 9–14: 9 and 13 were blank, the rest is blanked.
  t.eq(sel.lines, { '---', 'title: Notas', '---', '# Notas', '', '', '', '', '', '' })
  t.eq({ s.map(sel, 4), s.map(sel, 10) }, { 8, 14 }, 'same numbering')
  -- With extra too.
  local both = s.slice(NOTES, 5, 14, { { 2, 2 } }, { { 14, 14 } })
  t.eq(both.lines[#both.lines - 2], '', 'line 14 blank')
  t.eq(both.lines[#both.lines], 'title: Notas', 'then the definition added')
end

suite.test_17_invalid_blank = function(t)
  local sel, err = load(t).slice(NOTES, 8, 12, nil, { { 10, 12 }, { 13, 14 } })
  t.eq(sel, nil)
  t.ok(type(err) == 'string' and err:find('13-14', 1, true), tostring(err))
end

suite.test_18_does_not_modify_blank = function(t)
  local doc, blank = vim.deepcopy(NOTES), { { 10, 12 } }
  load(t).slice(doc, 8, 14, nil, blank)
  t.eq({ doc, blank }, { NOTES, { { 10, 12 } } })
end

return suite
