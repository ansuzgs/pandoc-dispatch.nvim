-- tests/unit/test_runner.lua — tests del propio runner (meta-tests)
--
-- Si alguno falla, no te fíes del resto de resultados: el problema está en
-- tests/run.lua, no en el plugin.
return {
  -- t.eq --------------------------------------------------------------------

  test_eq_acepta_tablas_iguales = function(t)
    t.eq({ 1, { a = 2 } }, { 1, { a = 2 } })
  end,

  test_eq_detecta_claves_de_mas = function(t)
    t.err(function() t.eq({ 1, 2 }, { 1, 2, 3 }) end, 'esperado')
  end,

  test_eq_detecta_tipos_distintos = function(t)
    t.err(function() t.eq(1, '1') end)
  end,

  -- t.ok y t.err ------------------------------------------------------------

  test_ok_falla_con_falso = function(t)
    t.err(function() t.ok(false, 'mensaje propio') end, 'mensaje propio')
  end,

  test_err_falla_si_no_hay_error = function(t)
    t.err(function() t.err(function() end) end, 'se esperaba un error')
  end,

  -- Cargador aislado --------------------------------------------------------

  test_load_pure_rechaza_vim_aunque_no_se_ejecute = function(t)
    t.err(function() t.load_pure_file('tests/fixtures/impuro.lua') end, 'no puede usar vim')
  end,

  test_load_pure_rechaza_otras_globales = function(t)
    t.err(function() t.load_pure_file('tests/fixtures/global.lua') end, 'global no permitida.*os')
  end,

  test_load_pure_ignora_vim_en_comentarios = function(t)
    t.eq(t.load_pure_file('tests/fixtures/comentario.lua'), { ok = true })
  end,

  test_load_pure_no_cachea = function(t)
    local a = t.load_pure_file('tests/fixtures/comentario.lua')
    local b = t.load_pure_file('tests/fixtures/comentario.lua')
    t.ok(a ~= b, 'dos cargas deben devolver tablas distintas')
  end,

  test_load_pure_informa_de_modulo_inexistente = function(t)
    t.err(function() t.load_pure('pandoc_dispatch.no_existe') end, 'no existe')
  end,
}
