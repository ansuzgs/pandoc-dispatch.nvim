-- job.lua — lanza un proceso en segundo plano y avisa al terminar.
-- Módulo IMPURO (usa vim.system), pero no sabe nada de pandoc, la quickfix
-- ni el progreso: eso es de init.lua.
--
-- Contrato de run(cmd, opts, on_done) → handle | nil, err
-- (cada regla tiene al menos un caso en tests/unit/test_job.lua):
--
--   J1  Lanza cmd (argv como lista, sin shell) con opts.cwd, opts.timeout
--       (ms; nil = sin límite) y opts.env (se SUMA al entorno heredado).
--   J2  Vuelve al momento con el handle de vim.system (para :kill(15)).
--       Nunca llama a :wait(): eso congelaría el editor.
--   J3  Si el proceso no puede arrancar (p. ej. el ejecutable no existe),
--       vim.system LANZA un error: run lo captura y devuelve nil, err, con
--       el err incluyendo cmd[1]. En ese caso on_done no se llama nunca.
--   J4  on_done(res) se llama exactamente una vez, con el
--       vim.SystemCompleted tal cual (code, signal, stdout, stderr).
--   J5  on_done se llama FUERA del fast event de libuv (con vim.schedule):
--       desde ahí se puede tocar buffers, la quickfix y vim.fn sin E5560.
--   J6  Timeout y cancelación no son especiales para job: llegan a on_done
--       como cualquier otro final (code 124 / signal 15, o signal 15).

local M = {}

---@param cmd string[]
---@param opts { cwd?: string, timeout?: integer, env?: table<string, string> }
---@param on_done fun(res: vim.SystemCompleted)
---@return vim.SystemObj|nil handle
---@return string|nil err
function M.run(cmd, opts, on_done)
  local sys_opts = {
    cwd = opts.cwd,
    timeout = opts.timeout,
    env = opts.env,
    text = true, -- stderr como texto, con \r\n normalizado a \n
  }

  -- J5: vim.system llama a esto desde un callback de libuv (fast event);
  -- vim.schedule lo aplaza al bucle principal, donde se puede tocar todo.
  local function on_exit(res)
    vim.schedule(function()
      on_done(res)
    end)
  end

  -- J3: si el ejecutable no existe, vim.system lanza un error (ENOENT).
  local ok, obj = pcall(vim.system, cmd, sys_opts, on_exit)
  if not ok then
    return nil, ('no se pudo lanzar %s: %s'):format(cmd[1], obj)
  end

  -- J2: el handle, sin esperar a que termine.
  return obj
end

return M
