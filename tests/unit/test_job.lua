-- tests/unit/test_job.lua — specification of job.run()
--
-- Runs the fake pandoc (tests/bin/pandoc) and waits with vim.wait, which lets
-- the event loop run: that is how the vim.system callbacks and the
-- vim.schedule calls get executed. Rules J1–J6 are in the header of
-- lua/pandoc_dispatch/job.lua.
--
-- job is impure: it is loaded with require, not with t.load_pure.

local job = require('pandoc_dispatch.job')

local WAIT_MS = 3000 -- ceiling for any wait: a failure does not hang the suite

local function fake(t)
  return t.root .. '/tests/bin/pandoc'
end

-- Runs the fake with args and env. Returns handle, err and a record of the
-- calls to on_done (how many, with which res and whether in a fast event).
local function start(t, args, env, extra_opts)
  local cmd = { fake(t) }
  vim.list_extend(cmd, args or {})
  local opts = vim.tbl_extend('force', { env = env }, extra_opts or {})

  local rec = { calls = 0 }
  local handle, err = job.run(cmd, opts, function(res)
    rec.calls = rec.calls + 1
    rec.res = res
    rec.fast = vim.in_fast_event()
  end)
  return handle, err, rec
end

local function wait_done(t, rec)
  local ok = vim.wait(WAIT_MS, function() return rec.calls > 0 end, 10)
  t.ok(ok, ('on_done was not called within %d ms'):format(WAIT_MS))
end

local function tmpdir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  return dir
end

local suite = {}

-- J2, J4 -----------------------------------------------------------------------
suite.test_01_success_calls_on_done_once = function(t)
  local handle, err, rec = start(t, { '--to=html', '--', 'x.md' })
  t.eq(err, nil, 'error inesperado')
  t.ok(handle, 'run must return the handle')

  wait_done(t, rec)
  vim.wait(100) -- margin in case a second call arrives
  t.eq(rec.calls, 1, 'on_done must be called exactly once')
  t.eq({ rec.res.code, rec.res.signal }, { 0, 0 })
end

-- J4 ---------------------------------------------------------------------------
suite.test_02_code_and_stderr_arrive = function(t)
  local _, _, rec = start(t, {}, {
    FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt',
    FAKE_PANDOC_CODE = '43',
  })
  wait_done(t, rec)
  t.eq(rec.res.code, 43)
  t.eq(rec.res.stderr, t.fixture('stderr/pdf_latex_43.txt'),
    'stderr must arrive complete')
end

-- J1 ---------------------------------------------------------------------------
suite.test_03_cwd_and_argv_with_spaces_arrive = function(t)
  local dir = tmpdir()
  local dump = dir .. '/argv.txt'
  local _, _, rec = start(t, { '--to=html', '--', 'mi informe.md' },
    { FAKE_PANDOC_ARGV = dump }, { cwd = dir })
  wait_done(t, rec)

  local got = vim.fn.readfile(dump)
  got[1] = vim.uv.fs_realpath(got[1])
  t.eq(got, { vim.uv.fs_realpath(dir), '--to=html', '--', 'mi informe.md' })
  vim.fn.delete(dir, 'rf')
end

-- J5 ---------------------------------------------------------------------------
suite.test_04_on_done_outside_the_fast_event = function(t)
  local _, _, rec = start(t, {})
  wait_done(t, rec)
  t.eq(rec.fast, false,
    'on_done ran in a fast event: vim.schedule is missing (touching the quickfix would give E5560)')
end

-- J3 ---------------------------------------------------------------------------
suite.test_05_missing_executable_returns_error = function(t)
  local rec = { calls = 0 }
  local ok, handle, err = pcall(job.run, { 'pandoc-que-no-existe', '--version' }, {},
    function() rec.calls = rec.calls + 1 end)

  t.ok(ok, 'run must not throw but return nil, err: ' .. tostring(handle))
  t.eq(handle, nil, 'there must be no handle')
  t.ok(type(err) == 'string' and err:find('pandoc-que-no-existe', 1, true),
    'the error should name the executable; it was: ' .. tostring(err))

  vim.wait(200)
  t.eq(rec.calls, 0, 'on_done must not be called if the process did not start')
end

-- J1, J6 -------------------------------------------------------------------------
suite.test_06_timeout_arrives_as_124_and_signal_15 = function(t)
  local t0 = vim.uv.hrtime()
  local _, _, rec = start(t, {}, { FAKE_PANDOC_SLEEP = '5' }, { timeout = 200 })
  wait_done(t, rec)
  local secs = (vim.uv.hrtime() - t0) / 1e9

  t.eq({ rec.res.code, rec.res.signal }, { 124, 15 })
  t.ok(secs < 1, ('the 200 ms timeout took %.1f s'):format(secs))
end

-- J2, J6 -------------------------------------------------------------------------
suite.test_07_cancel_with_the_handle = function(t)
  local t0 = vim.uv.hrtime()
  local handle, _, rec = start(t, {}, { FAKE_PANDOC_SLEEP = '5' })
  vim.wait(100)
  assert(handle):kill(15)
  wait_done(t, rec)
  local secs = (vim.uv.hrtime() - t0) / 1e9

  t.eq(rec.res.signal, 15)
  t.ok(secs < 1, ('cancelling took %.1f s'):format(secs))
end

-- J2 ---------------------------------------------------------------------------
suite.test_08_run_does_not_block = function(t)
  local t0 = vim.uv.hrtime()
  local handle, _, rec = start(t, {}, { FAKE_PANDOC_SLEEP = '2' })
  local ms = (vim.uv.hrtime() - t0) / 1e6

  t.ok(ms < 100, ('run took %d ms to return: does it call :wait()?'):format(ms))
  t.eq(rec.calls, 0, 'on_done cannot have been called yet')

  assert(handle):kill(15) -- do not leave the process alive at the end
  wait_done(t, rec)
end


-- J7 ----------------------------------------------------------------------------
suite.test_09_stdin = function(t)
  local dump = vim.fn.tempname()
  local h, _, rec = start(t, { '--to=html' }, { FAKE_PANDOC_STDIN = dump }, { stdin = '# Hola\nmundo\n' })
  t.ok(h, 'it did not start')
  t.ok(vim.wait(WAIT_MS, function() return rec.calls == 1 end, 10), 'on_done was not called')
  t.eq(vim.fn.readfile(dump), { '# Hola', 'mundo' })
  vim.fn.delete(dump)
end

return suite
