-- job.lua — runs a process in the background and reports when it ends.
-- IMPURE module (uses vim.system), but it knows nothing about pandoc, the
-- quickfix list or progress messages: that belongs to init.lua.
--
-- Contract of run(cmd, opts, on_done) → handle | nil, err
-- (every rule has at least one case in tests/unit/test_job.lua):
--
--   J1  Runs cmd (argv as a list, no shell) with opts.cwd, opts.timeout
--       (ms; nil = no limit) and opts.env (ADDED to the inherited
--       environment).
--   J2  Returns at once with the vim.system handle (for :kill(15)).
--       Never calls :wait(): that would freeze the editor.
--   J3  If the process cannot start (e.g. the executable does not exist),
--       vim.system THROWS: run catches it and returns nil, err, with err
--       including cmd[1]. In that case on_done is never called.
--   J4  on_done(res) is called exactly once, with the vim.SystemCompleted
--       as is (code, signal, stdout, stderr).
--   J5  on_done is called OUTSIDE libuv's fast event (with vim.schedule):
--       from there buffers, the quickfix list and vim.fn can be used
--       without E5560.
--   J6  Timeout and cancellation are not special for job: they reach
--       on_done like any other end (code 124 / signal 15, or signal 15).
--   J7  (v0.2) opts.stdin (a string) is written to the process's stdin,
--       which is then closed. Without it, nothing is written.

local M = {}

---@param cmd string[]
---@param opts { cwd?: string, timeout?: integer, env?: table<string, string>, stdin?: string }
---@param on_done fun(res: vim.SystemCompleted)
---@return vim.SystemObj|nil handle
---@return string|nil err
function M.run(cmd, opts, on_done)
  local sys_opts = {
    cwd = opts.cwd,
    timeout = opts.timeout,
    env = opts.env,
    stdin = opts.stdin, -- J7: a string is written and stdin closed
    text = true, -- stderr as text, with \r\n normalised to \n
  }

  -- J5: vim.system calls this from a libuv callback (fast event);
  -- vim.schedule defers it to the main loop, where everything is allowed.
  local function on_exit(res)
    vim.schedule(function()
      on_done(res)
    end)
  end

  -- J3: if the executable does not exist, vim.system throws (ENOENT).
  local ok, obj = pcall(vim.system, cmd, sys_opts, on_exit)
  if not ok then
    return nil, ('could not start %s: %s'):format(cmd[1], obj)
  end

  -- J2: the handle, without waiting for the process to end.
  return obj
end

return M
