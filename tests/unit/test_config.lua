-- tests/unit/test_config.lua — especificación de config.lua
--
-- Las reglas C1–C7 están en la cabecera de lua/pandoc_dispatch/config.lua.
-- config usa vim (validate, deepcopy, vim.g): se carga con require.

local config = require('pandoc_dispatch.config')
local catalog = require('pandoc_dispatch.targets')

local function ids(list)
  local out = {}
  for i, item in ipairs(list or {}) do
    out[i] = item.id
  end
  return out
end

---@return any
local function by_id(list, id)
  for _, item in ipairs(list or {}) do
    if item.id == id then
      return item
    end
  end
  return nil
end

-- resolve sin lanzar errores: el contrato es devolver nil, err.
---@return any cfg
---@return string|nil err
local function resolve(t, user)
  local ok, cfg, err = pcall(config.resolve, user)
  t.ok(ok, 'resolve no debe lanzar errores: ' .. tostring(cfg))
  return cfg, err
end

local EPUB = { key = 'e', label = 'EPUB', writer = 'epub3', ext = 'epub', binary = true, implicit_standalone = true }

local suite = {}

-- C1 ---------------------------------------------------------------------------
suite.test_01_sin_configuracion_son_los_valores_por_defecto = function(t)
  local cfg = resolve(t, nil)
  t.eq(cfg, {
    cmd = 'pandoc',
    pdf_engine = 'xelatex',
    timeout = 120000,
    open = true,
    readers = catalog.readers,
    targets = catalog.targets,
    toggles = catalog.toggles,
  })
  t.eq(config.defaults, cfg, 'defaults debe ser lo mismo')

  cfg.targets[1].key = 'z'
  cfg.readers.markdown = 'otro'
  t.eq({ config.defaults.targets[1].key, config.defaults.readers.markdown }, { 'h', 'markdown' },
    'resolve debe devolver una COPIA de defaults')
end

-- C2 ---------------------------------------------------------------------------
suite.test_02_valores_simples_se_reemplazan = function(t)
  local cfg = resolve(t, { cmd = '/opt/pandoc', pdf_engine = 'lualatex', timeout = 5, open = false })
  t.eq({ cfg.cmd, cfg.pdf_engine, cfg.timeout, cfg.open }, { '/opt/pandoc', 'lualatex', 5, false })
  t.eq(cfg.targets, catalog.targets, 'lo que no se da queda como en defaults')
end

-- C3 ---------------------------------------------------------------------------
suite.test_03_readers_se_mezclan_y_false_quita = function(t)
  local cfg = resolve(t, { readers = { quarto = 'markdown', org = false, tex = 'context' } })
  t.eq(cfg.readers, { markdown = 'markdown', rst = 'rst', tex = 'context', quarto = 'markdown' })
end

-- C4 ---------------------------------------------------------------------------
suite.test_04_cambiar_un_campo_conserva_el_resto_y_la_posicion = function(t)
  local cfg = resolve(t, { targets = { html = { key = 'w' } } })
  local expected = vim.deepcopy(catalog.targets)
  expected[1].key = 'w'
  t.eq(cfg.targets, expected)
end

suite.test_05_nuevos_al_final_ordenados_por_id = function(t)
  -- Varios ids: con dos, pairs podría devolverlos ordenados por casualidad.
  local targets = { epub = EPUB }
  for i, id in ipairs({ 'zz', 'odt', 'beamer', 'rtf', 'asciidoc', 'man', 'texto' }) do
    targets[id] = vim.tbl_extend('force', EPUB, { key = tostring(i), label = id })
  end
  local cfg = resolve(t, { targets = targets })
  t.eq(ids(cfg.targets),
    { 'html', 'pdf', 'docx', 'md', 'asciidoc', 'beamer', 'epub', 'man', 'odt', 'rtf', 'texto', 'zz' })
  t.eq(by_id(cfg.targets, 'epub'), vim.tbl_extend('force', EPUB, { id = 'epub' }),
    'el nuevo lleva su id = la clave del mapa')
end

suite.test_06_false_quita = function(t)
  local cfg = resolve(t, { targets = { docx = false } })
  t.eq(ids(cfg.targets), { 'html', 'pdf', 'md' })
end

suite.test_07_toggles_mismas_reglas = function(t)
  local cfg = resolve(t, {
    toggles = {
      citeproc = { key = 'b' },
      standalone = false,
      lof = { key = 'l', label = 'Lista de figuras', flag = '--list-of-figures', applies_to = { 'pdf' } },
    },
  })
  t.eq(ids(cfg.toggles), { 'toc', 'number_sections', 'citeproc', 'lof' })
  t.eq(by_id(cfg.toggles, 'citeproc').key, 'b')
  t.eq(by_id(cfg.toggles, 'citeproc').flag, '--citeproc', 'el resto de campos se conserva')
end

-- C5, C6 -------------------------------------------------------------------------
suite.test_08_invalidas_nombran_la_ruta = function(t)
  local no_writer = vim.deepcopy(EPUB)
  no_writer.writer = nil
  local cases = {
    { 'x', 'pandoc_dispatch' },
    { { cmd = 1 }, 'cmd' },
    { { pdf_engine = false }, 'pdf_engine' },
    { { timeout = 'mucho' }, 'timeout' },
    { { open = 'sí' }, 'open' },
    { { readers = 'x' }, 'readers' },
    { { readers = { quarto = 1 } }, 'readers.quarto' },
    { { targets = 'x' }, 'targets' },
    { { targets = { html = true } }, 'targets.html' },
    { { targets = { html = { key = 1 } } }, 'targets.html.key' },
    { { targets = { html = { key = 'ab' } } }, 'targets.html.key' },
    { { targets = { html = { binary = 'no' } } }, 'targets.html.binary' },
    { { targets = { epub = no_writer } }, 'targets.epub.writer' }, -- nuevo e incompleto
    { { toggles = { toc = { flag = 2 } } }, 'toggles.toc.flag' },
    { { toggles = { toc = { applies_to = 'html' } } }, 'toggles.toc.applies_to' },
    { { toggles = { toc = { applies_to = { 1 } } } }, 'toggles.toc.applies_to' },
    { { toggles = { x = { key = 'x', label = 'X' } } }, 'toggles.x.flag' },
  }
  for _, case in ipairs(cases) do
    local user, path = case[1], case[2]
    local cfg, err = resolve(t, user)
    t.eq(cfg, nil, 'debía ser inválida: ' .. vim.inspect(user))
    t.ok(type(err) == 'string' and err:find(path, 1, true),
      ('el error de %s debía nombrar "%s"; fue: %s'):format(vim.inspect(user), path, tostring(err)))
  end
end

-- C1 ---------------------------------------------------------------------------
suite.test_09_no_modifica_la_tabla_del_usuario = function(t)
  local user = { targets = { epub = vim.deepcopy(EPUB), html = { key = 'w' } }, readers = { org = false } }
  local before = vim.deepcopy(user)
  resolve(t, user)
  t.eq(user, before)
end

-- M.get --------------------------------------------------------------------------
suite.test_10_get_lee_vim_g = function(t)
  local saved = vim.g.pandoc_dispatch
  vim.g.pandoc_dispatch = { pdf_engine = 'tectonic', targets = { pdf = { key = 'P' } } }
  local ok, cfg = pcall(config.get) ---@type boolean, any
  vim.g.pandoc_dispatch = saved

  t.ok(ok, tostring(cfg))
  t.eq({ cfg.pdf_engine, by_id(cfg.targets, 'pdf').key }, { 'tectonic', 'P' })
end

-- C7 ---------------------------------------------------------------------------
suite.test_11_claves_desconocidas_se_ignoran = function(t)
  local cfg, err = resolve(t, { pdf_engin = 'lualatex', targets = { html = { kye = 'w' } } })
  t.eq(err, nil)
  t.eq({ cfg.pdf_engine, cfg.targets[1].key }, { 'xelatex', 'h' })
end

return suite
