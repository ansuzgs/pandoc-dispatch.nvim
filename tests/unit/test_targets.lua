-- tests/unit/test_target.lua
--
-- Tests sobre los DATOS del catálogo (lua/pandoc_dispatch/targets.lua).
-- No prueban lógica: comprueban invariantes que, si se rompen, darían fallos
-- silenciosos más adelante (un conmutador que nunca aparece, una tecla que
-- choca con las del menú, una exportación que machaca la entrada…).

local MOD = 'pandoc_dispatch.targets'

-- Teclas que el menú usa para sí mismo (fase 4): ningún elemento puede usarlas.
local RESERVED_KEYS = { q = true, ['?'] = true, ['.'] = true, ['-'] = true, x = true } -- x: 7.3

-- Extensiones de ficheros de ENTRADA habituales: si un destino escribe con una
-- de ellas, exportar un fichero de ese tipo lo sobrescribiría (lo comprobamos
-- con pandoc 3.7: ejemplo.md → --output=ejemplo.md borra el frontmatter).
local INPUT_EXTS = { md = true, markdown = true, org = true, rst = true, tex = true }

local TOGGLE_FIELDS = { id = 'string', key = 'string', label = 'string', flag = 'string' }
local TARGET_FIELDS = {
  id = 'string', key = 'string', label = 'string', writer = 'string', ext = 'string',
  binary = 'boolean', implicit_standalone = 'boolean',
}

-- Comprueba que list[i][field] no se repite. `what` es para el mensaje.
local function assert_unique(t, list, field, what)
  local seen = {}
  for i, item in ipairs(list) do
    local value = item[field]
    t.ok(not seen[value], ('%s: %s repetido "%s" (elementos %s y %d)'):format(
      what, field, tostring(value), tostring(seen[value]), i))
    seen[value] = i
  end
end

-- Comprueba que cada campo obligatorio existe y tiene el tipo esperado.
-- type() == 'boolean' importa: binary = 'no' es verdadero en Lua.
local function assert_fields(t, list, fields, what)
  for i, item in ipairs(list) do
    for field, expected in pairs(fields) do
      t.eq(type(item[field]), expected, ('%s[%d] (%s): campo %s'):format(
        what, i, tostring(item.id), field))
    end
  end
end

return {
  test_ids_de_destinos_unicos = function(t)
    local cat = t.load_pure('pandoc_dispatch.targets')
    local vistos = {}
    for _, target in ipairs(cat.targets) do
      t.ok(not vistos[target.id], 'id repetido: ' .. target.id)
      vistos[target.id] = true
    end
  end,

  -- Unicidad ----------------------------------------------------------------

  test_ids_de_conmutadores_unicos = function(t)
    assert_unique(t, t.load_pure(MOD).toggles, 'id', 'toggles')
  end,

  test_teclas_unicas_en_cada_lista = function(t)
    local cat = t.load_pure(MOD)
    -- Por separado: los conmutadores van tras '-', así que una tecla puede
    -- repetirse entre listas (conmutador 's' y, algún día, destino 's').
    assert_unique(t, cat.toggles, 'key', 'toggles')
    assert_unique(t, cat.targets, 'key', 'targets')
  end,

  -- Formato -----------------------------------------------------------------

  test_teclas_son_una_minuscula_no_reservada = function(t)
    local cat = t.load_pure(MOD)
    for _, list in ipairs({ cat.toggles, cat.targets }) do
      for _, item in ipairs(list) do
        t.ok(item.key:match('^%l$'), ('%s: tecla "%s" no es una minúscula'):format(item.id, item.key))
        t.ok(not RESERVED_KEYS[item.key], ('%s: tecla "%s" reservada por el menú'):format(item.id, item.key))
      end
    end
  end,

  test_flags_tienen_forma_de_opcion_larga = function(t)
    -- Caza '-toc', 'toc' o '--toc ' (con espacio): pandoc los rechazaría o,
    -- peor, los tomaría como nombre de fichero.
    for _, toggle in ipairs(t.load_pure(MOD).toggles) do
      t.ok(toggle.flag:match('^%-%-%l[%l%-]*$'), ('%s: flag mal formado "%s"'):format(toggle.id, toggle.flag))
    end
  end,

  -- Campos y tipos ----------------------------------------------------------

  test_campos_obligatorios_de_conmutadores = function(t)
    assert_fields(t, t.load_pure(MOD).toggles, TOGGLE_FIELDS, 'toggles')
  end,

  test_campos_obligatorios_de_destinos = function(t)
    assert_fields(t, t.load_pure(MOD).targets, TARGET_FIELDS, 'targets')
  end,

  test_campos_opcionales_con_tipo_correcto = function(t)
    for _, toggle in ipairs(t.load_pure(MOD).toggles) do
      if toggle.applies_to ~= nil then
        t.eq(type(toggle.applies_to), 'table', toggle.id .. '.applies_to')
        t.ok(#toggle.applies_to > 0, toggle.id .. '.applies_to vacío: mejor omitirlo (= todos)')
        for _, writer in ipairs(toggle.applies_to) do
          t.eq(type(writer), 'string', toggle.id .. '.applies_to')
        end
      end
      if toggle.needs_standalone ~= nil then
        -- La convención es omitirlo, no escribir false.
        t.eq(toggle.needs_standalone, true, toggle.id .. '.needs_standalone')
      end
    end
    for _, target in ipairs(t.load_pure(MOD).targets) do
      if target.standalone ~= nil then
        t.eq(target.standalone, true, target.id .. '.standalone (omitirlo, no escribir false)')
      end
    end
  end,

  -- Coherencia entre listas -------------------------------------------------

  test_applies_to_usa_writers_existentes = function(t)
    -- Caza erratas como 'htlm' o usar un id de destino ('md') en vez de su
    -- writer ('gfm'): el conmutador simplemente nunca aparecería.
    local cat = t.load_pure(MOD)
    local writers = {}
    for _, target in ipairs(cat.targets) do
      writers[target.writer] = true
    end
    for _, toggle in ipairs(cat.toggles) do
      for _, writer in ipairs(toggle.applies_to or {}) do
        t.ok(writers[writer], ('%s.applies_to: writer desconocido "%s"'):format(toggle.id, writer))
      end
    end
  end,

  test_ninguna_extension_de_salida_es_de_entrada = function(t)
    for _, target in ipairs(t.load_pure(MOD).targets) do
      t.ok(not INPUT_EXTS[target.ext], ('%s: ext "%s" sobrescribiría ficheros de entrada'):format(
        target.id, target.ext))
    end
  end,

  -- Contratos de orden ------------------------------------------------------

  test_orden_de_conmutadores = function(t)
    -- El orden del array es el del menú y el de los flags en el argv.
    -- Cambiarlo cambia los argv esperados de test_argv.lua: que sea a propósito.
    local ids = {}
    for _, toggle in ipairs(t.load_pure(MOD).toggles) do
      table.insert(ids, toggle.id)
    end
    t.eq(ids, { 'standalone', 'toc', 'number_sections', 'citeproc' })
  end,

  test_orden_de_destinos = function(t)
    local ids = {}
    for _, target in ipairs(t.load_pure(MOD).targets) do
      table.insert(ids, target.id)
    end
    t.eq(ids, { 'html', 'pdf', 'docx', 'md', 'latex' })
  end,

  -- 6.2: el destino para depurar errores de LaTeX.
  test_destino_latex = function(t)
    local latex
    for _, target in ipairs(t.load_pure(MOD).targets) do
      if target.id == 'latex' then
        latex = target
      end
    end
    t.eq(latex, {
      id = 'latex', key = 'l', label = 'LaTeX (.tex)', writer = 'latex', ext = 'latex.tex',
      binary = false, implicit_standalone = false, standalone = true,
    })
  end,
}
