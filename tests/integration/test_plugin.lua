-- tests/integration/test_plugin.lua — the plugin end to end with the REAL
-- pandoc (make integration).
--
--   A7  M.run to html creates the file; a positioned warning reaches the
--       quickfix list and the buffer's diagnostics at its line. With a
--       range (stdin, YAML prepended) the line is the document's.

local pd = require('pandoc_dispatch')
local PANDOC = vim.fn.exepath(vim.env.PD_PANDOC or 'pandoc')
local NS = vim.api.nvim_create_namespace('pandoc_dispatch')

local DOC = {
  '---',          -- 1
  'title: Test',  -- 2
  '---',          -- 3
  '',             -- 4
  '# Uno',        -- 5
  '',             -- 6
  '[x][dup]',     -- 7
  '',             -- 8
  '[dup]: a',     -- 9
  '[dup]: b',     -- 10 ← pandoc warns here
}

-- Exports a fresh copy of DOC with opts; returns dir, buf, quickfix list,
-- diagnostics (1-based lines) and the progress texts.
local function export(t, opts)
  -- The real path: see file_buffer in tests/unit/test_init.lua.
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, 'p')
  dir = assert(vim.uv.fs_realpath(dir))
  local path = dir .. '/doc.md'
  vim.fn.writefile(DOC, path)
  vim.cmd('edit ' .. vim.fn.fnameescape(path))
  local buf = vim.api.nvim_get_current_buf()

  local saved = vim.g.pandoc_dispatch
  vim.g.pandoc_dispatch = { cmd = PANDOC, open = false }
  vim.fn.setqflist({}, 'f')
  pd.run('html', vim.tbl_extend('force', { mode = 'file' }, opts or {}))
  local done = vim.wait(60000, function() return pd._running[buf] == nil end, 20)
  vim.g.pandoc_dispatch = saved

  t.ok(done, 'the export did not finish')
  local qf = vim.fn.getqflist()
  local dg = vim.tbl_map(function(d) return d.lnum + 1 end, vim.diagnostic.get(buf, { namespace = NS }))
  vim.cmd('cclose')
  return dir, buf, qf, dg
end

local function cleanup(dir, buf)
  vim.diagnostic.reset(NS, buf)
  vim.fn.setqflist({}, 'f')
  vim.api.nvim_buf_delete(buf, { force = true })
  vim.fn.delete(dir, 'rf')
end

local suite = {}

-- A7 ---------------------------------------------------------------------------
suite.test_01_whole_document = function(t)
  local dir, buf, qf, dg = export(t)
  local made = vim.uv.fs_stat(dir .. '/doc.html') ~= nil
  cleanup(dir, buf)

  t.ok(made, 'doc.html')
  t.eq(#qf, 1, vim.inspect(qf))
  t.eq({ qf[1] and qf[1].bufnr == buf, qf[1] and qf[1].lnum }, { true, 10 })
  t.eq(dg, { 10 })
end

suite.test_02_range = function(t)
  local dir, buf, qf, dg = export(t, { range = { 7, 10 } })
  local made = vim.uv.fs_stat(dir .. '/doc.L7-10.html') ~= nil
  cleanup(dir, buf)

  t.ok(made, 'doc.L7-10.html')
  t.eq({ qf[1] and qf[1].bufnr == buf, qf[1] and qf[1].lnum }, { true, 10 }, 'the line of the document')
  t.eq(dg, { 10 })
end

return suite
