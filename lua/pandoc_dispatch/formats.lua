-- formats.lua — the output formats of the installed pandoc.
-- PURE module: no vim, io, os or require. Running
-- 'pandoc --list-output-formats' (and caching the result) is init.lua's job.
--
-- parse(stdout)          → table<string, true>   set of formats
-- unknown(targets, set)  → pd.Target[]           targets whose writer is not in set
-- target_for(format)     → pd.Target             target for the menu's 'x'
--
-- Contract (every rule has at least one case in tests/unit/test_formats.lua):
--
--   W1  parse: one format per line; no surrounding spaces, no \r and no
--       empty lines. nil or empty stdout → {}.
--   W2  unknown: the targets whose writer, without extensions
--       ('markdown+smart', 'gfm-raw_html+x' → 'markdown', 'gfm'), is not in
--       set. In catalog order; the same target objects, not copies.
--   W3  target_for(f): { id = 'x:' .. f, key = 'x', label = f, writer = f,
--       ext, binary, implicit_standalone }.
--       Binary (binary = true, implicit_standalone = true): docx, odt,
--       pptx, pdf with ext equal to the format; epub, epub2, epub3 →
--       'epub'; chunkedhtml (a zip) → 'zip'.
--       Everything else is text (binary = false, implicit_standalone =
--       false) with ext = f .. '.' .. typical extension, so the input is
--       never overwritten (like 'gfm.md'): html, html4, html5, revealjs,
--       slidy, s5, dzslides, slideous → html; latex, beamer, context → tex;
--       markdown*, gfm, commonmark* → md; asciidoc* → adoc; typst → typ;
--       org, rst, man, ms, json, ipynb, icml, opml, fb2 → their own name;
--       docbook*, jats*, tei → xml; texinfo → texi; anything else → txt.
--       Slide formats (revealjs, slidy, s5, dzslides, slideous, beamer)
--       also get standalone = true (R13): without -s they come out as a
--       fragment, without the code that makes them work. The rest do not
--       have the field.
--
-- No function modifies its arguments.

local M = {}

---@param stdout? string
---@return table<string, true>
function M.parse(stdout)
  local set = {}
  for line in ((stdout or '') .. '\n'):gmatch('(.-)\n') do
    local name = line:match('^%s*(.-)%s*$') -- %s includes the \r of CRLF
    if name ~= '' then
      set[name] = true
    end
  end
  return set
end

---@param targets pd.Target[]
---@param set table<string, true>
---@return pd.Target[]
function M.unknown(targets, set)
  local out = {}
  for _, target in ipairs(targets) do
    -- W2: 'gfm-raw_html+x' → 'gfm'. pandoc only lists the base name.
    if not set[target.writer:match('^[^+-]+')] then
      out[#out + 1] = target
    end
  end
  return out
end

-- W3: binary formats → their file extension.
local BINARY = {
  docx = 'docx', odt = 'odt', pptx = 'pptx', pdf = 'pdf',
  epub = 'epub', epub2 = 'epub', epub3 = 'epub',
  chunkedhtml = 'zip', -- a zip with the pages
}

-- W3: text → typical extension. Patterns, in order: several families are
-- prefixes (markdown_strict, commonmark_x, docbook5, jats_archiving…).
local TEXT_EXT = {
  { '^html', 'html' }, { '^revealjs$', 'html' }, { '^slidy$', 'html' },
  { '^s5$', 'html' }, { '^dzslides$', 'html' }, { '^slideous$', 'html' },
  { '^latex$', 'tex' }, { '^beamer$', 'tex' }, { '^context$', 'tex' },
  { '^markdown', 'md' }, { '^gfm$', 'md' }, { '^commonmark', 'md' },
  { '^asciidoc', 'adoc' }, { '^typst$', 'typ' },
  { '^docbook', 'xml' }, { '^jats', 'xml' }, { '^tei$', 'xml' },
  { '^texinfo$', 'texi' },
}

-- W3: slide formats, which only work as a complete document.
local SLIDES = { revealjs = true, slidy = true, s5 = true, dzslides = true, slideous = true, beamer = true }

-- W3: formats that use their own name as extension.
local OWN_NAME = {
  org = true, rst = true, man = true, ms = true, json = true,
  ipynb = true, icml = true, opml = true, fb2 = true,
}

local function text_ext(format)
  for _, rule in ipairs(TEXT_EXT) do
    if format:find(rule[1]) then
      return rule[2]
    end
  end
  return OWN_NAME[format] and format or 'txt'
end

---@param format string
---@return pd.Target
function M.target_for(format)
  local binary = BINARY[format] ~= nil
  return {
    id = 'x:' .. format,
    key = 'x',
    label = format,
    writer = format,
    -- Text: '<format>.<ext>', like gfm.md: never overwrites the input.
    ext = binary and BINARY[format] or (format .. '.' .. text_ext(format)),
    binary = binary,
    implicit_standalone = binary, -- pandoc already implies -s for binary formats
    standalone = SLIDES[format] or nil, -- nil, not false: as in the catalog
  }
end

return M
