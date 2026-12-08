-- tests/unit/test_argv.lua — especificación de argv.build()
--
-- Cada caso es una fila de datos: petición (solo lo que cambia respecto a la
-- base) y resultado esperado, o el patrón que debe contener el error.
-- Las reglas R1–R10 están en la cabecera de lua/pandoc_dispatch/argv.lua.
--
-- Los nombres llevan número con ceros: el runner ordena alfabéticamente y sin
-- ceros test_10 iría antes que test_2.

local READERS = { markdown = 'markdown', org = 'org', rst = 'rst', tex = 'latex' }

-- Petición base: cada caso la copia y sobrescribe lo que necesite.
local BASE = {
  path = '/tmp/doc/ejemplo.md',
  filetype = 'markdown',
  target_id = 'html',
  mode = 'file',
  toggles = {},
  pdf_engine = 'xelatex',
  readers = READERS,
}

local function request(overrides)
  local req = {}
  for k, v in pairs(BASE) do
    req[k] = v
  end
  for k, v in pairs(overrides or {}) do
    req[k] = v
  end
  return req
end

-- Catálogo de prueba para R9: un destino cuya extensión coincide con la de la
-- entrada. El catálogo real no lo permite (test_targets.lua), pero build debe
-- protegerse igualmente: el usuario podrá definir destinos en la fase 5.
local SAME_EXT_TARGETS = {
  {
    id = 'gfm_md', key = 'g', label = 'GFM a .md',
    writer = 'gfm', ext = 'md',
    binary = false, implicit_standalone = false,
  },
}

local CASES = {
  -- Un caso por destino, sin conmutadores (R2, R4, R5, R8, R9, R10) ---------
  {
    name = '01_html',
    req = {},
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '02_pdf_lleva_motor',
    req = { target_id = 'pdf' },
    cmd = { 'pandoc', '--from=markdown', '--to=pdf', '--pdf-engine=xelatex', '--output=ejemplo.pdf', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.pdf',
  },
  {
    name = '03_docx',
    req = { target_id = 'docx' },
    cmd = { 'pandoc', '--from=markdown', '--to=docx', '--output=ejemplo.docx', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.docx',
  },
  {
    name = '04_md_usa_gfm_y_ext_compuesta',
    req = { target_id = 'md' },
    cmd = { 'pandoc', '--from=markdown', '--to=gfm', '--output=ejemplo.gfm.md', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.gfm.md',
  },

  -- Conmutadores (R6, R7) ----------------------------------------------------
  {
    name = '05_toc_en_html_anade_standalone',
    req = { toggles = { toc = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '06_toc_en_pdf_sin_standalone',
    req = { target_id = 'pdf', toggles = { toc = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=pdf', '--toc', '--pdf-engine=xelatex', '--output=ejemplo.pdf', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.pdf',
  },
  {
    name = '07_standalone_y_toc_sin_duplicar',
    req = { toggles = { standalone = true, toc = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '08_number_sections_no_aplica_a_gfm',
    req = { target_id = 'md', toggles = { number_sections = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=gfm', '--output=ejemplo.gfm.md', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.gfm.md',
  },
  {
    -- El estado se recorre en el orden del catálogo, no en el del estado.
    name = '09_flags_en_orden_del_catalogo',
    req = { toggles = { citeproc = true, number_sections = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--number-sections', '--citeproc', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },

  -- Formato de entrada (R4) --------------------------------------------------
  {
    name = '10_org_usa_reader_org',
    req = { path = '/tmp/doc/ejemplo.org', filetype = 'org' },
    cmd = { 'pandoc', '--from=org', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.org' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    name = '11_filetype_desconocido_sin_from',
    req = { path = '/tmp/doc/notas.txt', filetype = 'text' },
    cmd = { 'pandoc', '--to=html', '--output=notas.html', '--', 'notas.txt' },
    cwd = '/tmp/doc', output = '/tmp/doc/notas.html',
  },

  -- Rutas (R1, R2, R9) -------------------------------------------------------
  {
    -- Cada ruta con espacios es UN elemento del argv: no hay shell.
    name = '12_rutas_con_espacios',
    req = { path = '/tmp/mis docs/mi informe.md' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=mi informe.html', '--', 'mi informe.md' },
    cwd = '/tmp/mis docs', output = '/tmp/mis docs/mi informe.html',
  },
  {
    name = '13_solo_se_quita_la_ultima_extension',
    req = { path = '/tmp/doc/notas.v2.md' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=notas.v2.html', '--', 'notas.v2.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/notas.v2.html',
  },

  -- Errores (R1, R3, R6, R9) -------------------------------------------------
  { name = '14_destino_desconocido', req = { target_id = 'epub' }, err = 'epub' },
  { name = '15_conmutador_desconocido', req = { toggles = { tco = true } }, err = 'tco' },
  { name = '16_ruta_relativa', req = { path = 'doc/x.md' }, err = 'doc/x%.md' },

  -- Modo buffer (R9) ---------------------------------------------------------
  {
    name = '17_html_a_buffer_sin_output',
    req = { mode = 'buffer' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = nil,
  },
  { name = '18_pdf_a_buffer_es_error', req = { target_id = 'pdf', mode = 'buffer' }, err = 'pdf' },

  -- Protección de la entrada (R9) --------------------------------------------
  {
    name = '19_salida_igual_a_entrada_es_error',
    req = { target_id = 'gfm_md' },
    targets = SAME_EXT_TARGETS,
    err = 'sobrescrib',
  },

  -- Estado con valores false (R6) --------------------------------------------
  {
    name = '20_toggle_false_es_como_ausente',
    req = { toggles = { toc = false } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },

  -- Casos extra de R7 que la tabla del diseño no cubría -----------------------
  {
    name = '21_standalone_solo',
    req = { toggles = { standalone = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--standalone', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.html',
  },
  {
    -- pdf ya es standalone: pedirlo explícitamente no añade el flag.
    name = '22_standalone_en_pdf_no_se_emite',
    req = { target_id = 'pdf', toggles = { standalone = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=pdf', '--pdf-engine=xelatex', '--output=ejemplo.pdf', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.pdf',
  },
  {
    name = '23_number_sections_si_aplica_a_docx',
    req = { target_id = 'docx', toggles = { number_sections = true } },
    cmd = { 'pandoc', '--from=markdown', '--to=docx', '--number-sections', '--output=ejemplo.docx', '--', 'ejemplo.md' },
    cwd = '/tmp/doc', output = '/tmp/doc/ejemplo.docx',
  },

  -- Casos límite encontrados en la revisión ---------------------------------
  -- (el 27, pdf_engine = nil, va aparte: un nil no se puede expresar en req)
  { name = '25_modo_desconocido_es_error', req = { mode = 'files' }, err = 'files' },
  { name = '26_ruta_sin_nombre_de_fichero', req = { path = '/tmp/doc/' }, err = '/tmp/doc/' },
  {
    -- En la raíz, output no debe quedar como '//ejemplo.html'.
    name = '28_fichero_en_la_raiz',
    req = { path = '/ejemplo.md' },
    cmd = { 'pandoc', '--from=markdown', '--to=html', '--output=ejemplo.html', '--', 'ejemplo.md' },
    cwd = '/', output = '/ejemplo.html',
  },
}

-- Ejecuta un caso: o bien build devuelve exactamente {cmd, cwd, output} y
-- ningún error, o bien devuelve nil y un error que casa con c.err.
local function run_case(t, c)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local targets = c.targets or catalog.targets

  local got, err = argv.build(request(c.req), targets, catalog.toggles)

  if c.err then
    t.eq(got, nil, 'se esperaba un error, no un comando')
    t.ok(type(err) == 'string' and err:find(c.err),
      ('el error debería contener "%s"; fue: %s'):format(c.err, tostring(err)))
  else
    t.eq(err, nil, 'error inesperado')
    t.eq(got, { cmd = c.cmd, cwd = c.cwd, output = c.output })
  end
end

local suite = {}

for _, c in ipairs(CASES) do
  suite['test_' .. c.name] = function(t)
    run_case(t, c)
  end
end

-- Propiedad transversal: build no toca sus argumentos (ni el estado del
-- usuario ni el catálogo, que require comparte entre todos los módulos).
suite.test_24_build_no_modifica_sus_argumentos = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ target_id = 'pdf', toggles = { toc = true, citeproc = true } })

  local before = vim.deepcopy({ req = req, targets = catalog.targets, toggles = catalog.toggles })
  argv.build(req, catalog.targets, catalog.toggles)

  t.eq({ req = req, targets = catalog.targets, toggles = catalog.toggles }, before)
end

-- request({ pdf_engine = nil }) no quita nada: pairs nunca ve claves nil.
-- Hay que borrar el campo a mano después de copiar la base.
suite.test_27_pdf_sin_motor_es_error = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ target_id = 'pdf' })
  req.pdf_engine = nil

  local ok, got, err = pcall(argv.build, req, catalog.targets, catalog.toggles)

  t.ok(ok, 'build no debe lanzar error, sino devolver nil, err: ' .. tostring(got))
  t.eq(got, nil, 'se esperaba un error, no un comando')
  t.ok(type(err) == 'string' and err:find('pdf_engine'),
    'el error debería contener "pdf_engine"; fue: ' .. tostring(err))
end

-- argv.applies es pública: render.lua la recibe inyectada para pintar en
-- gris lo que no aplica, con la MISMA regla que usa build (R6).
suite.test_29_applies_es_publica = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  t.ok(type(argv.applies) == 'function', 'argv debe exportar M.applies')

  local todos = { id = 'toc', flag = '--toc' }
  local algunos = { id = 'number_sections', flag = '--number-sections', applies_to = { 'html', 'pdf' } }
  t.eq({
    argv.applies(todos, 'gfm'),
    argv.applies(algunos, 'html'),
    argv.applies(algunos, 'gfm'),
  }, { true, true, false })
end

-- R12 ---------------------------------------------------------------------------
suite.test_30_log_justo_antes_del_separador = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local with = argv.build(request({ log = '/tmp/pd/log.json' }), catalog.targets, catalog.toggles)
  local without = argv.build(request(), catalog.targets, catalog.toggles)

  t.ok(with, 'se esperaba un comando')
  local n = #with.cmd
  t.eq({ with.cmd[n - 2], with.cmd[n - 1] }, { '--log=/tmp/pd/log.json', '--' })
  for _, a in ipairs(without.cmd) do
    t.ok(not a:find('^%-%-log'), 'sin req.log no hay --log: ' .. table.concat(without.cmd, ' '))
  end
end

-- R13 ---------------------------------------------------------------------------
suite.test_31_destino_standalone = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local plain = argv.build(request({ target_id = 'latex' }), catalog.targets, catalog.toggles)
  local both = argv.build(request({ target_id = 'latex', toggles = { standalone = true, toc = true } }),
    catalog.targets, catalog.toggles)

  t.eq(plain and plain.cmd, {
    'pandoc', '--from=markdown', '--to=latex', '--standalone', '--output=ejemplo.latex.tex', '--', 'ejemplo.md',
  })
  t.eq(both and both.cmd, {
    'pandoc', '--from=markdown', '--to=latex', '--standalone', '--toc', '--output=ejemplo.latex.tex', '--', 'ejemplo.md',
  }, '--standalone una sola vez aunque el conmutador también lo pida')
end

-- R14 ---------------------------------------------------------------------------
suite.test_32_defaults_lo_primero = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local targets = vim.deepcopy(catalog.targets)
  targets[1].defaults = 'informe' -- html
  local got = argv.build(request({ toggles = { toc = true } }), targets, catalog.toggles)
  local plain = argv.build(request(), catalog.targets, catalog.toggles)

  t.eq(got and got.cmd, {
    'pandoc', '--defaults=informe', '--from=markdown', '--to=html', '--standalone', '--toc',
    '--output=ejemplo.html', '--', 'ejemplo.md',
  })
  for _, a in ipairs(plain.cmd) do
    t.ok(not a:find('^%-%-defaults'), 'sin defaults no hay --defaults')
  end
end

-- R15 ---------------------------------------------------------------------------
suite.test_33_provides_quita_el_flag = function(t)
  local argv = t.load_pure('pandoc_dispatch.argv')
  local catalog = t.load_pure('pandoc_dispatch.targets')
  local req = request({ toggles = { citeproc = true, toc = true }, provides = { citeproc = true } })
  local got = argv.build(req, catalog.targets, catalog.toggles)
  t.eq(got and got.cmd, {
    'pandoc', '--from=markdown', '--to=html', '--standalone', '--toc', '--output=ejemplo.html', '--', 'ejemplo.md',
  }, 'citeproc lo trae el perfil: sin --citeproc')
end

return suite
