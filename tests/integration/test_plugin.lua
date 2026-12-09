-- tests/integration/test_plugin.lua — the plugin end to end with the REAL
-- pandoc (make integration).
--
--   A7  M.run to html creates the file; a positioned warning reaches the
--       quickfix list and the buffer's diagnostics at its line. With a
--       range (stdin, YAML prepended) the line is the document's.
--   A10 On real documents (tests/fixtures/docs): a section of the long
--       Markdown thesis to html with citeproc, with the notes and link
--       references defined at the end and a citation inside one of them,
--       all resolved, and no warning, also for the last section, which
--       has the definitions of the whole document; the LaTeX article to html; a section
--       of it refused (sections need markdown); a section of the thesis to
--       PDF with xelatex (skipped where there is no xelatex).
--   A11 output_dir = 'build': pandoc still runs next to the document, so
--       the bibliography and the image (relative paths) are found; the
--       html with embed_resources carries the image inside; without it,
--       it points at figura.png, which is not in build/ (the limitation
--       the toggle is for). The PDF goes to build/ too (skipped without
--       xelatex).

local pd = require('pandoc_dispatch')
local PANDOC = vim.fn.exepath(vim.env.PD_PANDOC or 'pandoc')
local NS = vim.api.nvim_create_namespace('pandoc_dispatch')

local DOC = {
  '---',          -- 1
  'title: Test',  -- 2
  '---',          -- 3
  '',             -- 4
  '# Uno',        -- 5
  '',             -- 6
  '[x][dup]',     -- 7
  '',             -- 8
  '[dup]: a',     -- 9
  '[dup]: b',     -- 10 ← pandoc warns here
}

-- Exports a fresh copy of DOC with opts; returns dir, buf, quickfix list,
-- diagnostics (1-based lines) and the progress texts.
local function export(t, opts)
  -- The real path: see file_buffer in tests/unit/test_init.lua.
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  dir = assert(vim.uv.fs_realpath(dir))
  local path = dir .. '/doc.md'
  vim.fn.writefile(DOC, path)
  vim.cmd('edit ' .. vim.fn.fnameescape(path))
  local buf = vim.api.nvim_get_current_buf()

  local saved = vim.g.pandoc_dispatch
  vim.g.pandoc_dispatch = { cmd = PANDOC, open = false }
  vim.fn.setqflist({}, 'f')
  pd.run('html', vim.tbl_extend('force', { mode = 'file' }, opts or {}))
  local done = vim.wait(60000, function() return pd._running[buf] == nil end, 20)
  vim.g.pandoc_dispatch = saved

  t.ok(done, 'the export did not finish')
  local qf = vim.fn.getqflist()
  local dg = vim.tbl_map(function(d) return d.lnum + 1 end, vim.diagnostic.get(buf, { namespace = NS }))
  vim.cmd('cclose')
  return dir, buf, qf, dg
end

local function cleanup(dir, buf)
  vim.diagnostic.reset(NS, buf)
  vim.fn.setqflist({}, 'f')
  vim.api.nvim_buf_delete(buf, { force = true })
  vim.fn.delete(dir, 'rf')
end

local suite = {}

-- A7 ---------------------------------------------------------------------------
suite.test_01_whole_document = function(t)
  local dir, buf, qf, dg = export(t)
  local made = vim.uv.fs_stat(dir .. '/doc.html') ~= nil
  cleanup(dir, buf)

  t.ok(made, 'doc.html')
  t.eq(#qf, 1, vim.inspect(qf))
  t.eq({ qf[1] and qf[1].bufnr == buf, qf[1] and qf[1].lnum }, { true, 10 })
  t.eq(dg, { 10 })
end

suite.test_02_range = function(t)
  local dir, buf, qf, dg = export(t, { range = { 7, 10 } })
  local made = vim.uv.fs_stat(dir .. '/doc.L7-10.html') ~= nil
  cleanup(dir, buf)

  t.ok(made, 'doc.L7-10.html')
  t.eq({ qf[1] and qf[1].bufnr == buf, qf[1] and qf[1].lnum }, { true, 10 }, 'the line of the document')
  t.eq(dg, { 10 })
end

-- A10 --------------------------------------------------------------------------
local DOCS = vim.fs.joinpath(vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))), 'fixtures/docs')

-- Copies tests/fixtures/docs to a temporary directory and opens name there.
-- Returns dir, buf.
local function open_doc(name)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  dir = assert(vim.uv.fs_realpath(dir))
  for file in vim.fs.dir(DOCS) do
    vim.fn.writefile(vim.fn.readfile(DOCS .. '/' .. file, 'b'), dir .. '/' .. file, 'b')
  end
  vim.cmd('edit ' .. vim.fn.fnameescape(dir .. '/' .. name))
  return dir, vim.api.nvim_get_current_buf()
end

-- Runs fn() with the real pandoc, and waits for the export of buf.
-- Returns the quickfix list and the notifications.
local function with_pandoc(t, buf, fn)
  local saved, notify = vim.g.pandoc_dispatch, vim.notify
  local notes = {}
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg, level) notes[#notes + 1] = { msg = msg, level = level } end
  vim.g.pandoc_dispatch = { cmd = PANDOC, open = false }
  vim.fn.setqflist({}, 'f')
  local ok, err = pcall(fn)
  local done = vim.wait(120000, function() return pd._running[buf] == nil end, 50)
  vim.g.pandoc_dispatch, vim.notify = saved, notify
  t.ok(ok, tostring(err))
  t.ok(done, 'the export did not finish')
  local qf = vim.fn.getqflist()
  vim.cmd('cclose')
  return qf, notes
end

local function read(path)
  return vim.uv.fs_stat(path) and table.concat(vim.fn.readfile(path), '\n') or nil
end

suite.test_03_section_of_a_thesis = function(t)
  local dir, buf = open_doc('tesis.md')
  local qf = with_pandoc(t, buf, function()
    pd.run('html', { section = 'resultados', mode = 'file', toggles = { standalone = true, citeproc = true } })
  end)
  local html = read(dir .. '/tesis.resultados.html')
  cleanup(dir, buf)

  t.ok(html, 'tesis.resultados.html')
  html = html or ''
  t.eq(qf, {}, 'no warnings')
  t.ok(not html:find('[^', 1, true), 'a note left as text')
  t.ok(html:find('Los resultados citan', 1, true), 'the note, defined at the end')
  t.ok(html:find('https://example.org/datos', 1, true), 'the reference used by the note')
  t.ok(html:find('MacFarlane', 1, true), 'the citation inside the note, resolved')
  t.ok(not html:find('Ninguna nota aquí', 1, true), 'only the section')

  -- The last section has every definition, and uses none.
  dir, buf = open_doc('tesis.md')
  qf = with_pandoc(t, buf, function()
    pd.run('html', { section = 'referencias', mode = 'file', toggles = { standalone = true, citeproc = true } })
  end)
  local made = vim.uv.fs_stat(dir .. '/tesis.referencias.html') ~= nil
  cleanup(dir, buf)
  t.ok(made, 'tesis.referencias.html')
  t.eq(qf, {}, 'no warning about unused notes')
end

suite.test_04_latex_source = function(t)
  local dir, buf = open_doc('articulo.tex')
  t.eq(vim.bo[buf].filetype, 'tex')
  local qf = with_pandoc(t, buf, function()
    pd.run('html', { mode = 'file', toggles = { standalone = true } })
  end)
  local html = read(dir .. '/articulo.html') or ''
  vim.api.nvim_win_set_cursor(0, { 30, 0 })
  local _, notes = with_pandoc(t, buf, function() pd.section('html') end)
  local made = vim.uv.fs_stat(dir .. '/articulo.modelo.html') ~= nil
  cleanup(dir, buf)

  t.eq(qf, {}, 'no warnings')
  t.ok(html:find('Un artículo de ejemplo', 1, true) and html:find('Modelo', 1, true), 'articulo.html')
  t.ok(html:find('footnote', 1, true), 'the \\footnote')
  local err = vim.tbl_filter(function(n) return n.level == vim.log.levels.ERROR end, notes)
  t.ok(err[1] and err[1].msg:find('sections need markdown (this buffer is read as latex)', 1, true),
    vim.inspect(notes))
  t.ok(not made, 'no export')
end

suite.test_05_section_to_pdf = function(t)
  if vim.fn.executable('xelatex') == 0 then
    t.skip('no xelatex')
  end
  local dir, buf = open_doc('tesis.md')
  local qf = with_pandoc(t, buf, function()
    pd.run('pdf', { section = 'métodos', mode = 'file', toggles = { citeproc = true } })
  end)
  local path = dir .. '/tesis.métodos.pdf'
  local f = io.open(path, 'rb')
  local head = f and f:read(5)
  if f then
    f:close()
  end
  -- The note of the div, defined at the end, is in the PDF's text.
  local text = vim.fn.executable('pdftotext') == 1 and head
    and vim.system({ 'pdftotext', path, '-' }, { text = true }):wait().stdout or nil
  cleanup(dir, buf)

  t.eq(head, '%PDF-', 'tesis.métodos.pdf')
  if text then
    t.ok(text:find('Nota usada dentro del div', 1, true), text)
    t.ok(not text:find('[^div]', 1, true), 'the note left as text')
  end
  -- LaTeX may warn about its own version; pandoc's warnings about the
  -- document would be about notes or links.
  for _, item in ipairs(qf) do
    t.ok(not item.text:find('[Nn]ote') and not item.text:find('[Rr]eference'), item.text)
  end
end

-- A11 --------------------------------------------------------------------------
-- Exports the section resultados of the thesis with output_dir = 'build'.
-- Returns dir, the html (or nil), the quickfix list.
local function export_build(t, target, toggles)
  local dir, buf = open_doc('tesis.md')
  local qf = with_pandoc(t, buf, function()
    local g = vim.g.pandoc_dispatch
    g.output_dir = 'build'
    vim.g.pandoc_dispatch = g
    pd.run(target, { section = 'resultados', mode = 'file', toggles = toggles })
  end)
  local next_to_it = vim.uv.fs_stat(dir .. '/tesis.resultados.' .. target) ~= nil
  local out = dir .. '/build/tesis.resultados.' .. target
  local f = io.open(out, 'rb')
  local data = f and f:read('*a')
  if f then
    f:close()
  end
  cleanup(dir, buf)
  t.ok(not next_to_it, 'nothing next to the document')
  return data, qf
end

suite.test_06_output_dir_html = function(t)
  local html, qf = export_build(t, 'html', { citeproc = true, embed_resources = true })
  t.ok(html, 'build/tesis.resultados.html')
  html = html or ''
  t.eq(qf, {}, 'no warnings')
  t.ok(html:find('MacFarlane', 1, true), 'the bibliography, relative to the document')
  t.ok(html:find('data:image/png;base64,', 1, true), 'the image, inside the html')

  local plain = export_build(t, 'html', { standalone = true })
  t.ok(plain and plain:find('src="figura.png"', 1, true), 'without the toggle: a path build/ does not have')
end

suite.test_07_output_dir_pdf = function(t)
  if vim.fn.executable('xelatex') == 0 then
    t.skip('no xelatex')
  end
  local pdf = export_build(t, 'pdf', { citeproc = true })
  t.eq(pdf and pdf:sub(1, 5), '%PDF-', 'build/tesis.resultados.pdf, with the image')
end

return suite
