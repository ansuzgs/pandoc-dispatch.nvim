-- tests/unit/test_defaults.lua — specification of defaults.lua (pure).
-- Rules V1–V4 are in the header of lua/pandoc_dispatch/defaults.lua.

local suite = {}

local function load(t)
  return t.load_pure('pandoc_dispatch.defaults')
end

-- V1, V3 -------------------------------------------------------------------------
suite.test_01_three_places_in_order = function(t)
  local d = load(t)
  t.eq(d.candidates('informe', '/doc', { XDG_DATA_HOME = '/x', HOME = '/h' }), {
    '/doc/informe.yaml',
    '/x/pandoc/defaults/informe.yaml',
    '/h/.pandoc/defaults/informe.yaml',
  })
end

suite.test_02_without_xdg_uses_home = function(t)
  local d = load(t)
  t.eq(d.candidates('informe', '/doc', { HOME = '/h' }), {
    '/doc/informe.yaml',
    '/h/.local/share/pandoc/defaults/informe.yaml',
    '/h/.pandoc/defaults/informe.yaml',
  })
end

suite.test_03_with_extension_none_is_added = function(t)
  local d = load(t)
  t.eq(d.candidates('perfiles/tesis.yml', '/doc', { HOME = '/h' }), {
    '/doc/perfiles/tesis.yml',
    '/h/.local/share/pandoc/defaults/perfiles/tesis.yml',
    '/h/.pandoc/defaults/perfiles/tesis.yml',
  })
end

-- V2 ---------------------------------------------------------------------------
suite.test_04_absolute_path = function(t)
  local d = load(t)
  t.eq(d.candidates('/etc/pandoc/informe', '/doc', { HOME = '/h' }), { '/etc/pandoc/informe.yaml' })
end

-- V4 ---------------------------------------------------------------------------
suite.test_05_provides_citeproc = function(t)
  local d = load(t)
  local cases = {
    { 'citeproc: true\n', true },
    { 'toc: true\nciteproc: true\nbibliography: refs.bib\n', true },
    { 'citeproc: false\n', false },
    { 'filters: [citeproc]\n', true },
    { 'filters: [pandoc-crossref, citeproc]\n', true },
    { 'filters:\n  - pandoc-crossref\n  - citeproc\ntoc: true\n', true },
    { 'filters:\n- citeproc\n', true },
    { 'filters:\n  - type: citeproc\n', true },
    { 'filters:\n  - quitar.lua\ntoc: true\n', false },
    { 'filters:\n  - quitar.lua\ntoc: true\ncitas:\n  - citeproc\n', false }, -- another key
    { '# citeproc: true\n', false },
    { 'metadata:\n  citeproc: true\n', false }, -- nested: not the option
    { 'citeproc: true # yes\n', true },
    { '', false },
  }
  for _, case in ipairs(cases) do
    local ok, got = pcall(d.provides_citeproc, case[1])
    t.ok(ok, tostring(got))
    t.eq(got, case[2], ('provides_citeproc(%q)'):format(case[1]))
  end
end

suite.test_06_text_with_crlf = function(t)
  local d = load(t)
  t.eq(d.provides_citeproc('toc: true\r\nciteproc: true\r\n'), true)
end

return suite
