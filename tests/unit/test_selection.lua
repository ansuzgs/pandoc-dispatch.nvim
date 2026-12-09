-- tests/unit/test_selection.lua — specification of selection.lua (v0.2)
--
-- selection is PURE: it turns a range of lines of the document into the
-- text pandoc reads from stdin, and maps the lines pandoc reports back to
-- the document.
--
-- Rules Y1–Y4 are in the header of lua/pandoc_dispatch/selection.lua.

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

return suite
