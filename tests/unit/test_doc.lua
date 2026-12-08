-- tests/unit/test_doc.lua — la documentación no se queda atrás del código.
--
-- doc/pandoc-dispatch.txt (vimdoc, en inglés):
--
--   V1  :helptags la acepta sin errores (ni tags duplicados).
--   V2  Tags obligatorios: pandoc-dispatch, :PandocDispatch, g:pandoc_dispatch,
--       <Plug>(…) de cada mapping de plugin/, y las secciones
--       pandoc-dispatch-{menu,config,targets,toggles,defaults,quickfix,health,
--       limitations}.
--   V3  Cada clave de config.defaults tiene su tag pandoc-dispatch-<clave>.
--   V4  Cada campo de config.fields() aparece, al principio de una línea
--       sangrada, en la sección de su esquema (desde el tag
--       *pandoc-dispatch-targets* o *pandoc-dispatch-toggles* hasta la
--       siguiente línea de '='): '    writer   …'.
--   V5  Cada subcomando de M.subcommand_names() aparece como
--       ':PandocDispatch <nombre>'.
--   V6  Cada |enlace| existe: en la propia doc o en la ayuda de Neovim
--       ($VIMRUNTIME/doc/tags).
--   V7  Ninguna línea pasa de 78 columnas en pantalla; la última es la
--       modeline 'vim:tw=78:ts=8:ft=help:norl:'.
--
-- README.md (en inglés):
--
--   V8  El bloque de código que sigue a '<!-- menu -->' es, línea a línea, lo
--       que pinta render en la pantalla principal con el catálogo por
--       defecto: la "captura" no se desfasa.
--   V9  Remite a :help pandoc-dispatch.

local suite = {}

local function read(t, rel)
  local f = io.open(t.root .. '/' .. rel, 'r')
  if not f then
    return nil
  end
  local s = f:read('*a')
  f:close()
  return s
end

local function doc(t)
  local s = read(t, 'doc/pandoc-dispatch.txt')
  t.ok(s, 'falta doc/pandoc-dispatch.txt')
  return s or ''
end

-- Los tags que define la doc: *así*.
local function own_tags(text)
  local tags = {}
  for tag in text:gmatch('%*([^%s*|]+)%*') do
    tags[tag] = true
  end
  return tags
end

-- V1 ---------------------------------------------------------------------------
suite.test_01_helptags = function(t)
  local text = doc(t)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  vim.fn.writefile(vim.split(text, '\n'), dir .. '/pandoc-dispatch.txt')
  local ok, err = pcall(function()
    vim.cmd('helptags ' .. vim.fn.fnameescape(dir))
  end)
  local generated = vim.fn.filereadable(dir .. '/tags') == 1 and #vim.fn.readfile(dir .. '/tags') or 0
  vim.fn.delete(dir, 'rf')
  t.ok(ok, tostring(err))
  t.ok(generated > 0, 'helptags no generó ningún tag')
end

-- V2 ---------------------------------------------------------------------------
suite.test_02_tags_obligatorios = function(t)
  local tags = own_tags(doc(t))
  local wanted = { 'pandoc-dispatch', ':PandocDispatch', 'g:pandoc_dispatch' }
  for _, s in ipairs({ 'menu', 'config', 'targets', 'toggles', 'defaults', 'quickfix', 'health', 'limitations' }) do
    wanted[#wanted + 1] = 'pandoc-dispatch-' .. s
  end
  for plug in (read(t, 'plugin/pandoc_dispatch.lua') or ''):gmatch("'(<Plug>%b())'") do
    wanted[#wanted + 1] = plug
  end
  t.ok(#wanted > 11, 'no se encontró ningún <Plug> en plugin/')
  local missing = vim.tbl_filter(function(tag) return not tags[tag] end, wanted)
  t.eq(missing, {}, 'tags que faltan')
end

-- V3 ---------------------------------------------------------------------------
suite.test_03_cada_clave_de_config = function(t)
  local tags = own_tags(doc(t))
  local keys = vim.tbl_keys(require('pandoc_dispatch.config').defaults)
  table.sort(keys)
  local missing = vim.tbl_filter(function(k) return not tags['pandoc-dispatch-' .. k] end, keys)
  t.eq(missing, {}, 'claves de configuración sin tag')
end

-- V4 ---------------------------------------------------------------------------
suite.test_04_cada_campo = function(t)
  local text = doc(t)
  local fields = require('pandoc_dispatch.config').fields()
  for _, schema in ipairs({ 'targets', 'toggles' }) do
    local from = text:find('*pandoc-dispatch-' .. schema .. '*', 1, true)
    t.ok(from, 'falta la sección ' .. schema)
    local section = from and text:sub(from):match('^(.-)\n=====') or ''
    local missing = vim.tbl_filter(function(field)
      return not ('\n' .. section):find('\n%s+' .. vim.pesc(field) .. '%s')
    end, fields[schema])
    t.eq(missing, {}, 'campos de ' .. schema .. ' sin documentar')
  end
end

-- V5 ---------------------------------------------------------------------------
suite.test_05_cada_subcomando = function(t)
  local text = doc(t)
  local missing = vim.tbl_filter(function(name)
    return not text:find(':PandocDispatch ' .. name, 1, true)
  end, require('pandoc_dispatch').subcommand_names())
  t.eq(missing, {}, 'subcomandos sin documentar')
end

-- V6 ---------------------------------------------------------------------------
suite.test_06_enlaces = function(t)
  local text = doc(t)
  local known = own_tags(text)
  for _, line in ipairs(vim.fn.readfile(vim.env.VIMRUNTIME .. '/doc/tags')) do
    known[line:match('^[^\t]+')] = true
  end
  local broken = {}
  for link in text:gmatch('|([^|%s]+)|') do
    if not known[link] then
      broken[#broken + 1] = link
    end
  end
  t.eq(broken, {}, 'enlaces sin destino')
end

-- V7 ---------------------------------------------------------------------------
suite.test_07_ancho_y_modeline = function(t)
  local lines = vim.split(doc(t), '\n', { plain = true })
  while lines[#lines] == '' do
    lines[#lines] = nil
  end
  local wide = {}
  for i, l in ipairs(lines) do
    if vim.fn.strdisplaywidth(l) > 78 then
      wide[#wide + 1] = i
    end
  end
  t.eq(wide, {}, 'líneas de más de 78 columnas')
  t.eq(lines[#lines], ' vim:tw=78:ts=8:ft=help:norl:')
end

-- V8 ---------------------------------------------------------------------------
suite.test_08_readme_menu_real = function(t)
  local readme = read(t, 'README.md') or ''
  local block = readme:match('<!%-%- menu %-%->%s*```[^\n]*\n(.-)\n```')
  t.ok(block, "falta el bloque tras '<!-- menu -->'")
  local render = t.load_pure('pandoc_dispatch.render')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local argv = t.load_pure('pandoc_dispatch.argv')
  local lines = render.render({ screen = 'root', toggles = {} }, catalog, argv.applies).lines
  t.eq(vim.split(block or '', '\n', { plain = true }), lines)
end

-- V9 ---------------------------------------------------------------------------
suite.test_09_readme_remite_a_la_ayuda = function(t)
  t.ok((read(t, 'README.md') or ''):find(':help pandoc-dispatch', 1, true), 'el README no remite a la ayuda')
end

return suite
