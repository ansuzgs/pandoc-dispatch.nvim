-- tests/run.lua — minimal test runner of pandoc-dispatch.nvim
--
-- Usage:
--   make test              every tests/unit/test_*.lua file
--   make test T=argv       only the files whose name contains "argv"
--   make integration       every tests/integration/test_*.lua (real pandoc)
--
-- Run with: nvim --clean --headless -l tests/run.lua [filter]
--
-- The runner is "shell": it may use vim.*. The PURE modules (argv, targets…)
-- are loaded with t.load_pure(), in an environment without vim, io, os or require.
--
-- Format of a test file: it returns a table of test_* functions, each one
-- receives the object t with the assertions:
--
--   return {
--     test_something = function(t) t.eq(1 + 1, 2) end,
--   }
--
-- t.skip(reason) stops a test that cannot run on this machine (a missing
-- tool, such as xelatex): it is reported as skip, not as ok.

-- ── Paths ────────────────────────────────────────────────────────────────

-- arg[0] is the path of the script as given to nvim -l (relative to cwd).
local ROOT = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
-- PD_TEST_DIR chooses the suite: 'unit' (default) or 'integration'.
local SUITE = vim.env.PD_TEST_DIR or 'unit'
local UNIT_DIR = ROOT .. '/tests/' .. SUITE
local FILTER = arg[1] -- nil without a filter

-- With --clean the runtimepath does not include the repo: without this,
-- require() would not find lua/pandoc_dispatch/*. Only tests of impure
-- modules use it; pure ones are loaded with t.load_pure, which reads the file.
vim.opt.rtp:prepend(ROOT)

-- ── Output ───────────────────────────────────────────────────────────────

-- Never print(): under nvim -l it loses newlines and gets out of order when
-- mixed with io.write. Everything goes through here.
local function out(s)
  io.stdout:write(s, '\n')
end

-- Indents every line of a multi-line text (failure messages, tracebacks).
local function indent(s)
  return (tostring(s):gsub('[^\n]+', '      %0'))
end

-- Path relative to the repo root, for shorter messages.
local function rel(path)
  if path:sub(1, #ROOT + 1) == ROOT .. '/' then
    return path:sub(#ROOT + 2)
  end
  return path
end

-- ── Assertions ───────────────────────────────────────────────────────────

-- Prefix that tells an assertion failure (expected: only the message is
-- shown) from an unexpected error (a bug: the full traceback is shown).
local ASSERT = 'ASSERT: '
-- Prefix of t.skip: the test cannot run here (a missing tool), which is
-- neither a pass nor a failure.
local SKIP = 'SKIP: '

-- Deep equality. Does not handle tables with cycles (not needed here).
local function deep_equal(a, b)
  if type(a) ~= type(b) then
    return false
  end
  if type(a) ~= 'table' then
    return a == b
  end
  if a == b then
    return true
  end
  for k, v in pairs(a) do
    if not deep_equal(v, b[k]) then
      return false
    end
  end
  -- Without this second pass, {1, 2} would equal {1, 2, 3}.
  for k in pairs(b) do
    if a[k] == nil then
      return false
    end
  end
  return true
end

-- ── Isolated loader of pure modules ──────────────────────────────────────

-- The only things a pure module may touch.
local SAFE = {
  'assert', 'error', 'ipairs', 'next', 'pairs', 'pcall', 'select',
  'tonumber', 'tostring', 'type', 'unpack', 'string', 'table', 'math',
}

local function pure_env()
  local env = {}
  for _, name in ipairs(SAFE) do
    env[name] = _G[name]
  end
  -- Any other global (vim, io, os, require, print…) is an error with the
  -- module's file and line.
  return setmetatable(env, {
    __index = function(_, k)
      error('global not allowed in a pure module: ' .. tostring(k), 2)
    end,
  })
end

-- Removes comments keeping the newlines, so that the line number of the
-- static check stays right.
local function strip_comments(src)
  src = src:gsub('%-%-%[(=*)%[.-%]%1%]', function(block)
    return (block:gsub('[^\n]', ''))
  end)
  return (src:gsub('%-%-[^\n]*', ''))
end

-- Returns the module, or nil and a message. No cache: every call loads from
-- scratch, so a test that modifies the catalog does not pollute the others.
local function load_pure_file(path)
  if path:sub(1, 1) ~= '/' then
    path = ROOT .. '/' .. path
  end
  local f = io.open(path, 'r')
  if not f then
    return nil, 'does not exist or cannot be read: ' .. rel(path)
  end
  local src = f:read('*a')
  f:close()

  -- Static check: catches vim also in paths that no test runs. The frontier
  -- pattern avoids false positives such as nvim_x or vimrc.
  local code = strip_comments(src)
  local pos = code:find('%f[%w_]vim%f[^%w_]')
  if pos then
    local _, newlines = code:sub(1, pos):gsub('\n', '')
    return nil, ('%s:%d: a pure module cannot use vim'):format(rel(path), newlines + 1)
  end

  -- '@' + path: the module's errors will say "lua/…/argv.lua:12: …".
  local chunk, lerr = loadstring(src, '@' .. rel(path))
  if not chunk then
    return nil, lerr
  end
  setfenv(chunk, pure_env())
  -- If the module uses a forbidden global while loading, the error goes up as
  -- is (and the runner shows it with a traceback): the module is at fault.
  return chunk()
end

-- ── The t object ─────────────────────────────────────────────────────────

-- A new t per test. error(…, 2) makes the failure point at the line of the
-- test that called the assertion, not at this file.
local function new_t()
  local t = {}

  function t.ok(cond, msg)
    if not cond then
      error(ASSERT .. (msg or 'expected a true value'), 2)
    end
  end

  function t.eq(got, expected, msg)
    if not deep_equal(got, expected) then
      error(
        ASSERT .. (msg or 'values differ')
          .. '\nexpected: ' .. vim.inspect(expected)
          .. '\ngot:      ' .. vim.inspect(got),
        2
      )
    end
  end

  -- Fails if fn does NOT throw, or if the message does not match the Lua pattern.
  -- Returns the message so more things can be checked.
  function t.err(fn, pattern)
    local ok, e = pcall(fn)
    if ok then
      error(ASSERT .. 'expected an error, there was none', 2)
    end
    e = tostring(e)
    if pattern and not e:find(pattern) then
      error(ASSERT .. 'the error does not match "' .. pattern .. '":\n' .. e, 2)
    end
    return e
  end

  -- Stops the test and reports it as skipped, with the reason. Only for a
  -- tool the machine may lack (LaTeX): never to hide a failure.
  function t.skip(reason)
    error(SKIP .. reason, 0)
  end

  -- 'pandoc_dispatch.argv' → lua/pandoc_dispatch/argv.lua
  function t.load_pure(modname)
    local path = 'lua/' .. modname:gsub('%.', '/') .. '.lua'
    local mod, err = load_pure_file(path)
    if mod == nil then
      error(ASSERT .. err, 2)
    end
    return mod
  end

  -- Path relative to the repo root (e.g. 'tests/fixtures/impure.lua').
  function t.load_pure_file(path)
    local mod, err = load_pure_file(path)
    if mod == nil then
      error(ASSERT .. err, 2)
    end
    return mod
  end

  -- Absolute root of the repo, for tests that start processes (other cwd).
  t.root = ROOT

  -- Exact content of tests/fixtures/<name> ('rb': bytes untouched).
  function t.fixture(name)
    local f, err = io.open(ROOT .. '/tests/fixtures/' .. name, 'rb')
    if not f then
      error(ASSERT .. 'cannot read the fixture: ' .. tostring(err), 2)
    end
    local data = f:read('*a')
    f:close()
    return data
  end

  return t
end

-- ── Running ──────────────────────────────────────────────────────────────

-- xpcall handler: an assertion shows only its message; any other error
-- (a bug) shows the full traceback.
local function on_error(e)
  if type(e) == 'string' and e:sub(1, #SKIP) == SKIP then
    return e
  end
  if type(e) == 'string' and e:find(ASSERT, 1, true) then
    return (e:gsub(ASSERT, '', 1))
  end
  return debug.traceback(tostring(e), 2)
end

local function list_test_files()
  local files = {}
  for name, kind in vim.fs.dir(UNIT_DIR) do
    if kind == 'file'
      and name:match('^test_.*%.lua$')
      and (not FILTER or name:find(FILTER, 1, true))
    then
      table.insert(files, name)
    end
  end
  table.sort(files) -- the file system does not guarantee an order
  return files
end

local function sorted_test_names(suite)
  local names = {}
  for name, fn in pairs(suite) do
    if type(name) == 'string' and name:match('^test_') and type(fn) == 'function' then
      table.insert(names, name)
    end
  end
  table.sort(names) -- pairs does not guarantee an order
  return names
end

local total, failed, skipped = 0, 0, 0

local function fail(label, detail)
  failed = failed + 1
  out('FAIL  ' .. label)
  out(indent(detail))
end

local files = list_test_files()
if #files == 0 then
  out('No test files' .. (FILTER and (' containing "' .. FILTER .. '"') or ''))
  io.stdout:flush()
  os.exit(1) -- probably a typo in the filter: better red than green
end

for _, file in ipairs(files) do
  -- Test files are loaded in the normal environment: they may use vim.
  -- With loadstring and '@' + relative path, messages say
  -- "tests/unit/test_x.lua:4" instead of a truncated absolute path.
  local chunk, lerr
  local f = io.open(UNIT_DIR .. '/' .. file, 'r')
  if f then
    chunk, lerr = loadstring(f:read('*a'), '@tests/' .. SUITE .. '/' .. file)
    f:close()
  else
    lerr = 'cannot read tests/' .. SUITE .. '/' .. file
  end
  local ok, suite
  if chunk then
    ok, suite = xpcall(chunk, on_error)
  else
    ok, suite = false, lerr
  end

  if not ok or type(suite) ~= 'table' then
    total = total + 1
    fail(file .. ' (could not be loaded)', ok and 'the file does not return a table' or suite)
  else
    local names = sorted_test_names(suite)
    if #names == 0 then
      out('WARNING ' .. file .. ': has no test_* functions')
    end
    for _, name in ipairs(names) do
      total = total + 1
      local label = file .. ' › ' .. name
      local test_ok, err = xpcall(suite[name], on_error, new_t())
      if test_ok then
        out('ok    ' .. label)
      elseif type(err) == 'string' and err:sub(1, #SKIP) == SKIP then
        skipped = skipped + 1
        out('skip  ' .. label .. ': ' .. err:sub(#SKIP + 1))
      else
        fail(label, err)
      end
    end
  end
end

out(('\n%d tests, %d %s%s'):format(total, failed, failed == 1 and 'failure' or 'failures',
  skipped > 0 and (', %d skipped'):format(skipped) or ''))
io.stdout:flush() -- os.exit does not flush the buffer: without this the summary is lost
os.exit(failed > 0 and 1 or 0)
