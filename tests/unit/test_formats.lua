-- tests/unit/test_formats.lua — especificación de formats.lua (puro).
-- Las reglas W1–W2 están en la cabecera de lua/pandoc_dispatch/formats.lua.

local suite = {}

local function load(t)
  return t.load_pure('pandoc_dispatch.formats')
end

local function target(id, writer)
  return { id = id, key = id:sub(1, 1), label = id, writer = writer, ext = id, binary = false,
    implicit_standalone = false }
end

-- W1 ---------------------------------------------------------------------------
suite.test_01_salida_real = function(t)
  local set = load(t).parse(t.fixture('stdout/list_output_formats.txt'))
  for _, f in ipairs({ 'html', 'pdf', 'docx', 'gfm', 'latex', 'typst', 'revealjs' }) do
    t.eq(set[f], true, f)
  end
  local n = 0
  for _ in pairs(set) do
    n = n + 1
  end
  t.eq(n, #vim.split(vim.trim(t.fixture('stdout/list_output_formats.txt')), '\n'), 'uno por línea')
end

suite.test_02_crlf_espacios_y_vacias = function(t)
  t.eq(load(t).parse('html\r\n\n  pdf  \r\n\ndocx'), { html = true, pdf = true, docx = true })
end

suite.test_03_nada = function(t)
  local f = load(t)
  t.eq({ f.parse(nil), f.parse(''), f.parse('\n\n') }, { {}, {}, {} })
end

-- W2 ---------------------------------------------------------------------------
suite.test_04_desconocidos_en_orden = function(t)
  local targets = { target('a', 'zz'), target('b', 'html'), target('c', 'yy'), target('d', 'pdf') }
  local got = load(t).unknown(targets, { html = true, pdf = true })
  t.eq(#got, 2)
  t.ok(got[1] == targets[1] and got[2] == targets[3], 'los mismos objetos, en el orden del catálogo')
end

suite.test_05_extensiones = function(t)
  local targets = {
    target('a', 'markdown+smart'), target('b', 'gfm-raw_html+tex_math_dollars'), target('c', 'rst+smart'),
  }
  local got = load(t).unknown(targets, { markdown = true, gfm = true })
  t.eq(#got, 1)
  t.eq(got[1] and got[1].id, 'c')
end

suite.test_06_ninguno = function(t)
  t.eq(load(t).unknown({ target('h', 'html') }, { html = true }), {})
  t.eq(load(t).unknown({}, {}), {})
end

suite.test_07_no_modifica = function(t)
  local targets = { target('a', 'zz'), target('b', 'html') }
  local set = { html = true }
  local before = { vim.deepcopy(targets), vim.deepcopy(set) }
  load(t).unknown(targets, set)
  t.eq({ targets, set }, before)
end

return suite
