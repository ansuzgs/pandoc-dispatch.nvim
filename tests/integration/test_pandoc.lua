-- tests/integration/test_pandoc.lua — what the plugin assumes about the
-- REAL pandoc. Run with: make integration [PANDOC=/path/to/pandoc]
--
-- The unit suite uses a fake pandoc fed with output captured from one
-- version. These tests run the real one and check the plugin's
-- conclusions on its actual output, so that a pandoc release that changes
-- a message or the log shows up here, not in a user's quickfix list.
-- Assertions are about what the plugin makes of the output (diagnose),
-- not about pandoc's exact wording, unless a rule depends on the wording.
--
--   A1  --list-output-formats has html, pdf, docx, gfm and latex, one per
--       line, and init.output_formats reads them (W, H5).
--   A2  Warnings on stderr: one W item per warning, continuation lines
--       joined (D4).
--   A3  The JSON log has as many WARNING entries as there are warnings on
--       stderr, so diagnose pairs them; a positioned one (duplicate link)
--       gets source, line and column (D9).
--   A4  A YAML error exits with 64, and its E item either points at the
--       YAML block (line 1 of the document) or has no position: never a
--       wrong line (D10). Also from stdin, with source '' (D15).
--   A5  From stdin, the log reports source '' and lines counted from the
--       start of what pandoc read (Z3).
--   A6  An unknown option is 'invalid option' (code 6); a missing defaults
--       file is 'defaults file not found: <name>' (D6, D14).
--   A8  sections.headings finds the headings pandoc finds, in order, with
--       the same levels and ids (M2, M4).
--   A9  On a long document (tests/fixtures/docs/tesis.md: notes of several
--       paragraphs, lazy lines, link references with the title below,
--       labels in another case, definitions far from their use, code that
--       looks like a definition), each section sent as the plugin sends it
--       (selection.slice with sections.needed) leaves no note or link
--       reference unresolved, and pandoc warns of no note it was sent and
--       does not use (sections.unused, selection Y7). Its headings and ids
--       are pandoc's too (A8).

local PANDOC = vim.fn.exepath(vim.env.PD_PANDOC or 'pandoc')
local diagnose = require('pandoc_dispatch.diagnose')

local function version()
  if PANDOC == '' then
    return '(no pandoc)'
  end
  local r = vim.system({ PANDOC, '--version' }, { text = true }):wait(10000)
  return vim.split(r.stdout or '', '\n')[1]
end
local VERSION = version()

local function tmpdir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  return dir
end

-- Runs the real pandoc; opts = { cwd, stdin }. Returns vim.SystemCompleted.
local function pandoc(args, opts)
  opts = opts or {}
  local cmd = { PANDOC }
  vim.list_extend(cmd, args)
  return vim.system(cmd, { cwd = opts.cwd, stdin = opts.stdin, text = true }):wait(60000)
end

local function read_log(path)
  local ok, log = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), '\n'))
  return ok and log or nil
end

-- A document with a positioned warning (line 6) and one without position.
local WARN_DOC = { '# T', '', '[x][dup]', '', '[dup]: a', '[dup]: b', '', 'Math $\\begin{x}$ here.' }

local suite = {}

suite.test_00_pandoc_runs = function(t)
  t.ok(PANDOC ~= '', 'pandoc not found: set PANDOC=/path/to/pandoc')
  t.ok(VERSION:match('^pandoc %d'), 'unexpected --version: ' .. tostring(VERSION))
end

-- A1 ---------------------------------------------------------------------------
suite.test_01_output_formats = function(t)
  local set, err = require('pandoc_dispatch').output_formats(PANDOC)
  t.ok(set, tostring(err))
  for _, w in ipairs({ 'html', 'pdf', 'docx', 'gfm', 'latex' }) do
    t.ok(set and set[w], VERSION .. ': no writer ' .. w)
  end
end

-- A2, A3 -----------------------------------------------------------------------
suite.test_02_warnings_and_log = function(t)
  local dir = tmpdir()
  vim.fn.writefile(WARN_DOC, dir .. '/doc.md')
  local res = pandoc({ '--to=html', '--output=doc.html', '--log=log.json', '--', 'doc.md' }, { cwd = dir })
  local log = read_log(dir .. '/log.json')
  vim.fn.delete(dir, 'rf')

  t.eq(res.code, 0, VERSION .. ': ' .. tostring(res.stderr))
  local d = diagnose.parse(res, log)
  t.eq(#d.items, 2, VERSION .. ': ' .. vim.inspect(d.items))
  local dup, math = d.items[1] or {}, d.items[2] or {}
  t.eq({ dup.type, dup.source, dup.lnum, dup.col }, { 'W', 'doc.md', 6, 1 }, VERSION .. ': the duplicate link')
  t.ok((dup.text or ''):find("Duplicate link reference '[dup]'", 1, true), tostring(dup.text))
  t.eq({ math.type, math.lnum }, { 'W', nil }, VERSION .. ': the math warning has no position')
  t.ok((math.text or ''):find('Could not convert TeX math', 1, true)
    and (math.text or ''):find('\\begin{x}', 1, true), VERSION .. ': continuation joined: ' .. tostring(math.text))
  t.eq(d.summary, '2 warnings')
end

-- A4 ---------------------------------------------------------------------------
local YAML_DOC = { '---', 'title: [a', '---', '', 'x' }

local function check_yaml_item(t, item, source)
  t.eq(item.type, 'E')
  if item.lnum then
    t.eq({ item.source, item.lnum }, { source, 1 }, VERSION .. ': a position must be the YAML block')
  end
end

suite.test_03_yaml_error = function(t)
  local dir = tmpdir()
  vim.fn.writefile(YAML_DOC, dir .. '/yaml.md')
  local res = pandoc({ '--to=html', '--output=yaml.html', '--', 'yaml.md' }, { cwd = dir })
  vim.fn.delete(dir, 'rf')

  t.eq(res.code, 64, VERSION .. ': ' .. tostring(res.stderr))
  local d = diagnose.parse(res)
  t.eq(d.ok, false)
  check_yaml_item(t, d.items[1] or {}, 'yaml.md')
end

suite.test_04_yaml_error_from_stdin = function(t)
  local res = pandoc({ '--from=markdown', '--to=html' }, { stdin = table.concat(YAML_DOC, '\n') .. '\n' })
  t.eq(res.code, 64, VERSION .. ': ' .. tostring(res.stderr))
  check_yaml_item(t, diagnose.parse(res).items[1] or {}, '')
end

-- A5 ---------------------------------------------------------------------------
suite.test_05_stdin_positions = function(t)
  local dir = tmpdir()
  local res = pandoc({ '--from=markdown', '--to=html', '--log=' .. dir .. '/log.json' },
    { stdin = '[x][dup]\n\n[dup]: a\n[dup]: b\n' })
  local log = read_log(dir .. '/log.json')
  vim.fn.delete(dir, 'rf')

  local item = diagnose.parse(res, log).items[1] or {}
  t.eq({ item.source, item.lnum }, { '', 4 }, VERSION .. ': ' .. vim.inspect(log))
end

-- A6 ---------------------------------------------------------------------------
suite.test_06_invalid_option = function(t)
  local res = pandoc({ '--no-such-option' })
  t.eq(res.code, 6, VERSION)
  t.eq(diagnose.parse(res).summary, 'invalid option')
end

suite.test_07_missing_defaults_file = function(t)
  local dir = tmpdir()
  vim.fn.writefile({ 'x' }, dir .. '/doc.md')
  local res = pandoc({ '--defaults=noexiste', '--to=html', '--output=doc.html', '--', 'doc.md' }, { cwd = dir })
  vim.fn.delete(dir, 'rf')

  t.ok(res.code ~= 0, VERSION)
  local summary = diagnose.parse(res).summary
  t.ok(summary:find('^defaults file not found: noexiste'), VERSION .. ': ' .. summary .. ' / ' .. tostring(res.stderr))
end


-- A8 ----------------------------------------------------------------------------
-- Every form the unit tests of sections.lua take a position on.
local HEADINGS_DOC = {
  '---', 'title: Tesis', '---', '', 'Preámbulo.', '',
  '# Introducción a la Física', '', 'texto', '# No: sin línea en blanco', '',
  '## Uso de *pandoc* y `vim`', '', '```sh', '# dentro de código', '```', '',
  'Métodos', '=======', '', 'Detalle', '-------', '', '---', '', '===', '',
  'Texto', '  ===', '', '  Sangrado', '---', '',
  '# 2. Resultados', '', '# ¿Qué es ÉSTO?', '', '# Ver [la guía](http://x.org) ya', '',
  '# snake_case y v1.2', '', '# !!!', '', '# Ñandú ÀÉÎÕÜ', '', '## Cerrado ##', '',
  ' # Un espacio', '', '    # Cuatro espacios', '', '####### Siete', '', '#etiqueta', '',
  '# C# y F#', '', '###### Seis', '', '# Con id {#propio .clase}', '', '# Sin número {-}', '',
  '# Tampoco {.unnumbered}', '', '````md', '```', '', '# dentro', '```', '````', '',
  '~~~', '', '# dentro', '~~~', '', '  ```', '', '# dentro', '  ```', '', 'Otro', '  ---', '',
  '# Notas', '', '## Notas', '', '# Introducción a la Física', '',
  '---', 'author: X', '---', '', '---', '---', '', '---', 'sin: cerrar', '', '# E', '',
  '# Z', '# A', '---', '```', 'c', '```', '# B', 'Texto', '---', '# C', '', '---', 'x: 1', '---', '# D',
  'a', 'b', '---', 'x: 1', '', '# E', '', '```', 'c', '```', '---', 'x: 1', '', '# swallowed', '',
  '---', '# F', '',
  '```', '', '# sin cerrar',
}

suite.test_08_headings_and_ids = function(t)
  local res = pandoc({ '--from=markdown', '--to=html' }, { stdin = table.concat(HEADINGS_DOC, '\n') .. '\n' })
  t.eq(res.code, 0, res.stderr)
  local theirs = {}
  for level, attrs in (res.stdout or ''):gmatch('<h(%d)([^>]*)>') do
    theirs[#theirs + 1] = { level = tonumber(level), id = attrs:match('id="([^"]*)"') }
  end
  local ours = vim.tbl_map(function(h) return { level = h.level, id = h.id } end,
    require('pandoc_dispatch.sections').headings(HEADINGS_DOC))
  t.eq(ours, theirs, VERSION)
end

-- A9 ---------------------------------------------------------------------------
local TESIS = vim.fn.readfile(vim.fs.joinpath(vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))),
  'fixtures/docs/tesis.md'))

-- The text of the html outside code, lowercased.
local function prose(html)
  return (html:gsub('<pre.-</pre>', ''):gsub('<code>.-</code>', ''):lower())
end

suite.test_09_long_document_headings = function(t)
  local res = pandoc({ '--from=markdown', '--to=html' }, { stdin = table.concat(TESIS, '\n') .. '\n' })
  t.eq(res.code, 0, res.stderr)
  local theirs = {}
  for level, attrs in (res.stdout or ''):gmatch('<h(%d)([^>]*)>') do
    theirs[#theirs + 1] = { level = tonumber(level), id = attrs:match('id="([^"]*)"') }
  end
  local ours = vim.tbl_map(function(h) return { level = h.level, id = h.id } end,
    require('pandoc_dispatch.sections').headings(TESIS))
  t.eq(ours, theirs, VERSION)
end

suite.test_10_every_section_resolves = function(t)
  local sections = require('pandoc_dispatch.sections')
  local selection = require('pandoc_dispatch.selection')
  local labels = {}
  for _, l in ipairs(TESIS) do
    local label = l:match('^%[([^%]^][^%]]*)%]:')
    if label then
      labels[#labels + 1] = label:lower()
    end
  end
  t.ok(#labels >= 5, 'the fixture has link references')

  local dir = tmpdir()
  local unused = {}
  for _, h in ipairs(sections.headings(TESIS)) do
    local sec = assert(sections.find_by_id(TESIS, h.id))
    local sel = assert(selection.slice(TESIS, sec.first, sec.last, sections.needed(TESIS, sec.first, sec.last),
      sections.unused(TESIS, sec.first, sec.last)))
    local log = dir .. '/' .. h.id .. '.json'
    local res = pandoc({ '--from=markdown', '--to=html', '--log=' .. log },
      { stdin = table.concat(sel.lines, '\n') .. '\n' })
    t.eq(res.code, 0, h.id .. ': ' .. res.stderr)
    local text = prose(res.stdout)
    t.ok(not text:find('[^', 1, true), h.id .. ': a note left as text\n' .. text)
    for _, label in ipairs(labels) do
      t.ok(not text:find('[' .. label .. ']', 1, true), h.id .. ': [' .. label .. '] left as text')
    end
    for _, item in ipairs(read_log(log) or {}) do
      if item.type == 'NoteDefinedButNotUsed' then
        unused[#unused + 1] = h.id .. ':' .. item.key .. ':' .. selection.map(sel, item.line)
      end
    end
  end
  vim.fn.delete(dir, 'rf')

  -- antes (in Introducción, used in Métodos) and the notes at the end (in
  -- Referencias, used elsewhere) go blank.
  t.eq(unused, {}, VERSION)
end

return suite
