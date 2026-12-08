-- tests/unit/test_runner.lua — tests of the runner itself (meta-tests)
--
-- If any of these fails, do not trust the other results: the problem is in
-- tests/run.lua, not in the plugin.
return {
  -- t.eq --------------------------------------------------------------------

  test_eq_accepts_equal_tables = function(t)
    t.eq({ 1, { a = 2 } }, { 1, { a = 2 } })
  end,

  test_eq_detects_extra_keys = function(t)
    t.err(function() t.eq({ 1, 2 }, { 1, 2, 3 }) end, 'expected')
  end,

  test_eq_detects_different_types = function(t)
    t.err(function() t.eq(1, '1') end)
  end,

  -- t.ok and t.err -----------------------------------------------------------

  test_ok_fails_with_false = function(t)
    t.err(function() t.ok(false, 'own message') end, 'own message')
  end,

  test_err_fails_without_an_error = function(t)
    t.err(function() t.err(function() end) end, 'expected an error')
  end,

  -- Isolated loader ----------------------------------------------------------

  test_load_pure_rejects_vim_even_if_not_run = function(t)
    t.err(function() t.load_pure_file('tests/fixtures/impure.lua') end, 'cannot use vim')
  end,

  test_load_pure_rejects_other_globals = function(t)
    t.err(function() t.load_pure_file('tests/fixtures/global.lua') end, 'global not allowed.*os')
  end,

  test_load_pure_ignores_vim_in_comments = function(t)
    t.eq(t.load_pure_file('tests/fixtures/comment.lua'), { ok = true })
  end,

  test_load_pure_does_not_cache = function(t)
    local a = t.load_pure_file('tests/fixtures/comment.lua')
    local b = t.load_pure_file('tests/fixtures/comment.lua')
    t.ok(a ~= b, 'two loads must return different tables')
  end,

  test_load_pure_reports_a_missing_module = function(t)
    t.err(function() t.load_pure('pandoc_dispatch.no_existe') end, 'does not exist')
  end,
}
