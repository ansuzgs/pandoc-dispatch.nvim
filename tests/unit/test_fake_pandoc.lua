-- tests/unit/test_fake_pandoc.lua — specification of tests/bin/pandoc
--
-- The fake pandoc replaces the real one in the tests. It is controlled
-- with environment variables:
--
--   FAKE_PANDOC_STDERR  fixture (relative to tests/fixtures/) copied to stderr
--   FAKE_PANDOC_STDOUT  fixture (relative to tests/fixtures/) copied to stdout
--   FAKE_PANDOC_LOG     fixture copied to the path of --log=X (relative to its cwd)
--   FAKE_PANDOC_CODE    exit code (default 0)
--   FAKE_PANDOC_SLEEP   seconds it sleeps before exiting (with exec)
--   FAKE_PANDOC_ARGV    file where it writes the cwd and one argument per line
--   FAKE_PANDOC_FORMATS fixture for --list-output-formats (default
--                       stdout/list_output_formats.txt, the real output)
--   FAKE_PANDOC_COUNT   file to which it appends a line for each
--                       --list-output-formats (to test the cache)
--   FAKE_PANDOC_STDIN   file where it copies what it reads from stdin
--   FAKE_PANDOC_RUNS    file to which it appends a line for each export
--                       (not for --version or --list-output-formats)
--
-- If it exits with 0 and gets --output=X, it creates X (relative to its cwd).
-- With --version as first argument it prints 'pandoc 3.7-fake' (or
-- 'pandoc $FAKE_PANDOC_VERSION') and exits 0
-- (:checkhealth uses it).
-- With --list-output-formats: counts, prints the formats fixture and exits
-- with 0; with a non-zero FAKE_PANDOC_CODE, exits with it and no stdout.
--
-- These tests are NOT pure: they start processes with vim.system.

local function fake(t)
  return t.root .. '/tests/bin/pandoc'
end

-- Runs the fake pandoc and waits at most 5 s (a hung test must not hang
-- the suite). Returns the vim.SystemCompleted.
local function run(t, args, env, cwd)
  local cmd = { fake(t) }
  vim.list_extend(cmd, args or {})
  return vim.system(cmd, { text = true, env = env, cwd = cwd }):wait(5000)
end

-- An own temporary directory; vim.fn.tempname() lives under Neovim's tmp.
local function tmpdir()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  return dir
end

local function read_lines(path)
  local f = assert(io.open(path, 'r'))
  local out = {}
  for l in f:lines() do
    out[#out + 1] = l
  end
  f:close()
  return out
end

local suite = {}

-- Goes first: if it fails, the other failures explain themselves.
suite.test_01_exists_and_is_executable = function(t)
  t.ok(vim.fn.executable(fake(t)) == 1,
    'tests/bin/pandoc does not exist or is not executable (chmod +x)')
end

suite.test_02_without_variables_exits_0_silently = function(t)
  local r = run(t, { '--to=html', '--', 'x.md' })
  t.eq({ r.code, r.signal, r.stderr }, { 0, 0, '' })
end

suite.test_03_copies_the_exact_fixture_to_stderr = function(t)
  local r = run(t, {}, {
    FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt',
    FAKE_PANDOC_CODE = '43',
  })
  t.eq(r.code, 43)
  t.eq(r.stderr, t.fixture('stderr/pdf_latex_43.txt'), 'stderr must be the fixture byte for byte')
end

suite.test_04_code_without_fixture = function(t)
  local r = run(t, {}, { FAKE_PANDOC_CODE = '47' })
  t.eq({ r.code, r.stderr }, { 47, '' })
end

suite.test_05_dumps_cwd_and_argv_with_spaces = function(t)
  local dir = tmpdir()
  local dump = dir .. '/argv.txt'
  run(t, { '--to=html', '--', 'mi informe.md' }, { FAKE_PANDOC_ARGV = dump }, dir)

  local got = read_lines(dump)
  -- We compare real paths: /tmp could be a symbolic link.
  got[1] = vim.uv.fs_realpath(got[1])
  t.eq(got, { vim.uv.fs_realpath(dir), '--to=html', '--', 'mi informe.md' })
  vim.fn.delete(dir, 'rf')
end

suite.test_06_creates_the_output_if_it_exits_0 = function(t)
  local dir = tmpdir()
  run(t, { '--to=html', '--output=mi salida.html', '--', 'x.md' }, nil, dir)
  t.ok(vim.uv.fs_stat(dir .. '/mi salida.html'), 'it did not create --output relative to its cwd')
  vim.fn.delete(dir, 'rf')
end

suite.test_07_does_not_create_the_output_on_failure = function(t)
  local dir = tmpdir()
  run(t, { '--output=x.pdf', '--', 'x.md' }, { FAKE_PANDOC_CODE = '43' }, dir)
  t.ok(not vim.uv.fs_stat(dir .. '/x.pdf'), 'it created the output although it failed')
  vim.fn.delete(dir, 'rf')
end

-- Without exec, kill(15) kills sh but the child sleep keeps stderr open,
-- and vim.system waits for it to end: cancelling would take 5 s.
suite.test_08_kill_ends_it_at_once = function(t)
  local t0 = vim.uv.hrtime()
  local obj = vim.system({ fake(t) }, { text = true, env = { FAKE_PANDOC_SLEEP = '5' } })
  vim.wait(100)
  obj:kill(15)
  local r = obj:wait(5000)
  local secs = (vim.uv.hrtime() - t0) / 1e9

  t.eq(r.signal, 15)
  t.ok(secs < 1, ('kill took %.1f s: is the exec before sleep missing?'):format(secs))
end

-- The fixture is written BEFORE sleeping: so a timeout also brings stderr.
suite.test_09_writes_stderr_before_sleeping = function(t)
  local r = vim.system({ fake(t) }, {
    text = true,
    timeout = 300,
    env = { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDERR = 'stderr/pdf_motor_47.txt' },
  }):wait()
  t.eq({ r.code, r.signal }, { 124, 15 }, 'it should end by timeout')
  t.eq(r.stderr, t.fixture('stderr/pdf_motor_47.txt'))
end

-- Buffer mode (4.6): pandoc writes the document to stdout. Also before
-- sleeping, so that a cancelled export brings stdout and we can check
-- that it is not used.
suite.test_10_copies_the_exact_fixture_to_stdout = function(t)
  local r = run(t, {}, { FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' })
  t.eq(r.code, 0)
  t.eq(r.stdout, t.fixture('stdout/html_basico.html'), 'stdout must be the fixture byte for byte')
  t.eq(r.stderr, '', 'stdout must not mix with stderr')
end

suite.test_11_writes_stdout_before_sleeping = function(t)
  local r = vim.system({ fake(t) }, {
    text = true,
    timeout = 300,
    env = { FAKE_PANDOC_SLEEP = '5', FAKE_PANDOC_STDOUT = 'stdout/html_basico.html' },
  }):wait()
  t.eq({ r.code, r.signal }, { 124, 15 }, 'it should end by timeout')
  t.eq(r.stdout, t.fixture('stdout/html_basico.html'))
end

-- :checkhealth (5.3) asks for the version.
suite.test_12_version = function(t)
  local r = run(t, { '--version' }, { FAKE_PANDOC_CODE = '43', FAKE_PANDOC_STDERR = 'stderr/pdf_latex_43.txt' })
  t.eq({ r.code, r.stdout, r.stderr }, { 0, 'pandoc 3.7-fake\n', '' },
    '--version wins over any variable: exits 0 and only prints the version')
end

-- 6.1: pandoc's JSON log. Copied even when the code is not 0.
suite.test_13_copies_the_log = function(t)
  local dir = tmpdir()
  local r = run(t, { '--log=warnings.json', '--', 'doc.md' },
    { FAKE_PANDOC_LOG = 'log/html_avisos_0.json', FAKE_PANDOC_CODE = '43' }, dir)
  t.eq(r.code, 43)
  local f = io.open(dir .. '/warnings.json', 'rb')
  local got = f and f:read('*a')
  if f then f:close() end
  t.eq(got, t.fixture('log/html_avisos_0.json'), 'the log must be the fixture byte for byte')
end

-- 7.2: the list of output formats.
suite.test_14_list_of_formats = function(t)
  local dir = tmpdir()
  local count = dir .. '/n.txt'
  local r = run(t, { '--list-output-formats' }, { FAKE_PANDOC_COUNT = count })
  local bad = run(t, { '--list-output-formats' }, { FAKE_PANDOC_COUNT = count, FAKE_PANDOC_CODE = '3' })
  t.eq({ r.code, r.stdout }, { 0, t.fixture('stdout/list_output_formats.txt') })
  t.eq({ bad.code, bad.stdout }, { 3, '' })
  t.eq(#read_lines(count), 2, 'one line per call')
end


suite.test_15_copies_stdin = function(t)
  local dir = tmpdir()
  local r = vim.system({ fake(t), '--to=html' },
    { text = true, env = { FAKE_PANDOC_STDIN = dir .. '/in.txt' }, stdin = 'uno\ndos\n' }):wait(5000)
  t.eq(r.code, 0)
  t.eq(read_lines(dir .. '/in.txt'), { 'uno', 'dos' })
end

suite.test_16_counts_exports_only = function(t)
  local dir = tmpdir()
  local env = { FAKE_PANDOC_RUNS = dir .. '/runs.txt' }
  run(t, { '--version' }, env)
  run(t, { '--list-output-formats' }, env)
  t.eq(vim.fn.filereadable(dir .. '/runs.txt'), 0, 'neither --version nor the list count')
  run(t, { '--to=html' }, env)
  run(t, { '--to=pdf' }, vim.tbl_extend('force', env, { FAKE_PANDOC_CODE = '43' }))
  t.eq(#read_lines(dir .. '/runs.txt'), 2, 'one line per export, failed ones included')
end

return suite
