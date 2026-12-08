-- formats.lua — los formatos de salida que tiene el pandoc instalado.
-- Módulo PURO: sin vim, io, os ni require. Quien lanza
-- 'pandoc --list-output-formats' (y guarda el resultado) es init.lua.
--
-- parse(stdout)          → table<string, true>   conjunto de formatos
-- unknown(targets, set)  → pd.Target[]           destinos sin writer en set
-- target_for(format)     → pd.Target             destino para la 'x' del menú
--
-- Contrato (cada regla tiene al menos un caso en tests/unit/test_formats.lua):
--
--   W1  parse: un formato por línea; sin espacios alrededor, sin \r y sin
--       líneas vacías. stdout nil o vacío → {}.
--   W2  unknown: los destinos cuyo writer, sin extensiones ('markdown+smart',
--       'gfm-raw_html+x' → 'markdown', 'gfm'), no está en set. En el orden
--       del catálogo; los mismos objetos de targets, no copias.
--   W3  target_for(f): { id = 'x:' .. f, key = 'x', label = f, writer = f,
--       ext, binary, implicit_standalone }.
--       Binarios (binary = true, implicit_standalone = true): docx, odt,
--       pptx, pdf con ext igual al formato; epub, epub2, epub3 → 'epub';
--       chunkedhtml (un zip) → 'zip'.
--       El resto es texto (binary = false, implicit_standalone = false) con
--       ext = f .. '.' .. extensión típica, para no pisar nunca la entrada
--       (como 'gfm.md'): html, html4, html5, revealjs, slidy, s5, dzslides,
--       slideous → html; latex, beamer, context → tex; markdown*, gfm,
--       commonmark* → md; asciidoc* → adoc; typst → typ; org, rst, man, ms,
--       json, ipynb, icml, opml, fb2 → el propio nombre; docbook*, jats*,
--       tei → xml; texinfo → texi; cualquier otro → txt.
--       Las presentaciones (revealjs, slidy, s5, dzslides, slideous, beamer)
--       llevan además standalone = true (R13): sin -s salen como fragmento,
--       sin el código que las hace funcionar. El resto no lleva el campo.
--
-- Ninguna función modifica sus argumentos.

local M = {}

---@param stdout? string
---@return table<string, true>
function M.parse(stdout)
  local set = {}
  for line in ((stdout or '') .. '\n'):gmatch('(.-)\n') do
    local name = line:match('^%s*(.-)%s*$') -- %s incluye el \r de CRLF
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
    -- W2: 'gfm-raw_html+x' → 'gfm'. pandoc solo lista el nombre base.
    if not set[target.writer:match('^[^+-]+')] then
      out[#out + 1] = target
    end
  end
  return out
end

-- W3: binarios → su extensión de fichero.
local BINARY = {
  docx = 'docx', odt = 'odt', pptx = 'pptx', pdf = 'pdf',
  epub = 'epub', epub2 = 'epub', epub3 = 'epub',
  chunkedhtml = 'zip', -- un zip con las páginas
}

-- W3: texto → extensión típica. Patrones, en orden: varias familias son
-- prefijos (markdown_strict, commonmark_x, docbook5, jats_archiving…).
local TEXT_EXT = {
  { '^html', 'html' }, { '^revealjs$', 'html' }, { '^slidy$', 'html' },
  { '^s5$', 'html' }, { '^dzslides$', 'html' }, { '^slideous$', 'html' },
  { '^latex$', 'tex' }, { '^beamer$', 'tex' }, { '^context$', 'tex' },
  { '^markdown', 'md' }, { '^gfm$', 'md' }, { '^commonmark', 'md' },
  { '^asciidoc', 'adoc' }, { '^typst$', 'typ' },
  { '^docbook', 'xml' }, { '^jats', 'xml' }, { '^tei$', 'xml' },
  { '^texinfo$', 'texi' },
}

-- W3: presentaciones, que solo funcionan como documento completo.
local SLIDES = { revealjs = true, slidy = true, s5 = true, dzslides = true, slideous = true, beamer = true }

-- W3: los que usan su propio nombre como extensión.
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
    -- Texto: '<formato>.<ext>', como gfm.md: nunca pisa la entrada.
    ext = binary and BINARY[format] or (format .. '.' .. text_ext(format)),
    binary = binary,
    implicit_standalone = binary, -- pandoc ya hace -s en los binarios
    standalone = SLIDES[format] or nil, -- nil y no false: como en el catálogo
  }
end

return M
