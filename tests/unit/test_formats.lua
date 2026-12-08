-- tests/unit/test_formats.lua — specification of formats.lua (pure).
-- Rules W1–W3 are in the header of lua/pandoc_dispatch/formats.lua.

local suite = {}

local function load(t)
  return t.load_pure('pandoc_dispatch.formats')
end

local function target(id, writer)
  return { id = id, key = id:sub(1, 1), label = id, writer = writer, ext = id, binary = false,
    implicit_standalone = false }
end

-- W1 ---------------------------------------------------------------------------
suite.test_01_real_output = function(t)
  local set = load(t).parse(t.fixture('stdout/list_output_formats.txt'))
  for _, f in ipairs({ 'html', 'pdf', 'docx', 'gfm', 'latex', 'typst', 'revealjs' }) do
    t.eq(set[f], true, f)
  end
  local n = 0
  for _ in pairs(set) do
    n = n + 1
  end
  t.eq(n, #vim.split(vim.trim(t.fixture('stdout/list_output_formats.txt')), '\n'), 'one per line')
end

suite.test_02_crlf_spaces_and_empty_lines = function(t)
  t.eq(load(t).parse('html\r\n\n  pdf  \r\n\ndocx'), { html = true, pdf = true, docx = true })
end

suite.test_03_nothing = function(t)
  local f = load(t)
  t.eq({ f.parse(nil), f.parse(''), f.parse('\n\n') }, { {}, {}, {} })
end

-- W2 ---------------------------------------------------------------------------
suite.test_04_unknown_in_order = function(t)
  local targets = { target('a', 'zz'), target('b', 'html'), target('c', 'yy'), target('d', 'pdf') }
  local got = load(t).unknown(targets, { html = true, pdf = true })
  t.eq(#got, 2)
  t.ok(got[1] == targets[1] and got[2] == targets[3], 'the same objects, in catalog order')
end

suite.test_05_extensions = function(t)
  local targets = {
    target('a', 'markdown+smart'), target('b', 'gfm-raw_html+tex_math_dollars'), target('c', 'rst+smart'),
  }
  local got = load(t).unknown(targets, { markdown = true, gfm = true })
  t.eq(#got, 1)
  t.eq(got[1] and got[1].id, 'c')
end

suite.test_06_none = function(t)
  t.eq(load(t).unknown({ target('h', 'html') }, { html = true }), {})
  t.eq(load(t).unknown({}, {}), {})
end

suite.test_07_does_not_modify = function(t)
  local targets = { target('a', 'zz'), target('b', 'html') }
  local set = { html = true }
  local before = { vim.deepcopy(targets), vim.deepcopy(set) }
  load(t).unknown(targets, set)
  t.eq({ targets, set }, before)
end

-- W3 ---------------------------------------------------------------------------
suite.test_08_binary_target = function(t)
  local f = load(t)
  t.eq(f.target_for('docx'), {
    id = 'x:docx', key = 'x', label = 'docx', writer = 'docx', ext = 'docx',
    binary = true, implicit_standalone = true,
  })
  local exts = {}
  for _, name in ipairs({ 'odt', 'pptx', 'pdf', 'epub', 'epub2', 'epub3', 'chunkedhtml' }) do
    local tg = f.target_for(name)
    exts[#exts + 1] = { name, tg.ext, tg.binary, tg.implicit_standalone }
  end
  t.eq(exts, {
    { 'odt', 'odt', true, true }, { 'pptx', 'pptx', true, true }, { 'pdf', 'pdf', true, true },
    { 'epub', 'epub', true, true }, { 'epub2', 'epub', true, true }, { 'epub3', 'epub', true, true },
    { 'chunkedhtml', 'zip', true, true },
  })
end

suite.test_09_text_target = function(t)
  local f = load(t)
  t.eq(f.target_for('revealjs'), {
    id = 'x:revealjs', key = 'x', label = 'revealjs', writer = 'revealjs', ext = 'revealjs.html',
    binary = false, implicit_standalone = false, standalone = true,
  })
  local got = {}
  for _, name in ipairs({ 'html5', 'beamer', 'commonmark_x', 'markdown_strict', 'asciidoctor', 'typst',
    'org', 'rst', 'docbook5', 'jats_archiving', 'texinfo', 'zimwiki' }) do
    got[#got + 1] = f.target_for(name).ext
  end
  t.eq(got, { 'html5.html', 'beamer.tex', 'commonmark_x.md', 'markdown_strict.md', 'asciidoctor.adoc',
    'typst.typ', 'org.org', 'rst.rst', 'docbook5.xml', 'jats_archiving.xml', 'texinfo.texi', 'zimwiki.txt' })
end

-- No text format of the real list may overwrite the input.
suite.test_10_text_always_prefixed = function(t)
  local f = load(t)
  for name in pairs(f.parse(t.fixture('stdout/list_output_formats.txt'))) do
    local tg = f.target_for(name)
    if not tg.binary then
      t.eq(tg.ext:sub(1, #name + 1), name .. '.', name)
    end
  end
end

-- W3: slide formats always complete; the rest, without the field.
suite.test_11_slides_standalone = function(t)
  local f = load(t)
  local got = {}
  for _, name in ipairs({ 'revealjs', 'slidy', 's5', 'dzslides', 'slideous', 'beamer', 'html', 'latex', 'docx' }) do
    got[#got + 1] = { name, f.target_for(name).standalone }
  end
  t.eq(got, {
    { 'revealjs', true }, { 'slidy', true }, { 's5', true }, { 'dzslides', true }, { 'slideous', true },
    { 'beamer', true }, { 'html', nil }, { 'latex', nil }, { 'docx', nil },
  })
end

return suite
