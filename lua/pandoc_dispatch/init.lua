local M = {}

-- Configuración provisional hasta setup() (fase 5). El _ indica "interno":
-- los tests la cambian, el usuario todavía no.
M._config = {
  cmd = 'pandoc',         -- ejecutable; los tests lo cambian por tests/bin/pandoc
  pdf_engine = 'xelatex',
  timeout = 120000,       -- ms
  open = true,            -- abrir el resultado al terminar
}

-- 5a: petición (pd.Request) a partir de un buffer.
---@param buf integer
---@param target_id string
---@return pd.Request|nil
---@return string|nil err
function M._request_for(buf, target_id)
  local name = vim.api.nvim_buf_get_name(buf)
  if name == '' then
    return nil, 'el buffer no tiene fichero: guárdalo antes de exportar'
  end
  if vim.bo[buf].buftype ~= '' then
    return nil, ('el buffer no es un fichero normal (buftype=%s)'):format(vim.bo[buf].buftype)
  end

  -- pandoc lee del disco: guardar los cambios, en el contexto de buf.
  vim.api.nvim_buf_call(buf, function()
    vim.cmd('silent update')
  end)

  return {
    path = vim.fn.fnamemodify(name, ':p'),
    filetype = vim.bo[buf].filetype,
    target_id = target_id,
    mode = 'file',
    toggles = {}, -- el estado de los conmutadores llega con el menú (fase 4)
    pdf_engine = M._config.pdf_engine,
    readers = require('pandoc_dispatch.targets').readers,
  }
end

-- 5b: del buffer al comando listo para lanzar (sin lanzarlo).
---@param buf integer
---@param target_id string
---@return pd.Command|nil
---@return string|nil err
function M._command_for(buf, target_id)
  local req, err = M._request_for(buf, target_id)
  if not req then
    return nil, err
  end

  local catalog = require('pandoc_dispatch.targets')
  local built, build_err = require('pandoc_dispatch.argv').build(req, catalog.targets, catalog.toggles)
  if not built then
    return nil, build_err
  end

  -- Copia: no modificar lo que devolvió build (hoy son tablas nuevas, pero
  -- no es asunto de init.lua saberlo).
  local cmd = vim.deepcopy(built.cmd)
  cmd[1] = M._config.cmd

  return { cmd = cmd, cwd = built.cwd, output = built.output }
end

local function not_implemented(what)
  vim.notify('pandoc-dispatch: ' .. what .. ' sin implementar', vim.log.levels.WARN)
end

-- API publica
function M.open() not_implemented('menu') end
function M.repeat_last() not_implemented('repetir') end
function M.cancel() not_implemented('cancelar') end
function M.run(target) not_implemented('exportar a ' .. tostring(target)) end

-- Tabla de despacho
local subcommands = {
  menu = function(_) M.open() end,
  ['repeat'] = function(_) M.repeat_last() end, -- 'repeat' es palabra reservada en Lua
  cancel = function(_) M.cancel() end,
  run = function(args) M.run(args[1]) end,
}

function M.subcommand_names()
  local names = vim.tbl_keys(subcommands)
  table.sort(names)
  return names
end

function M.command(fargs)
  local name = fargs[1] or 'menu'
  local handler = subcommands[name]
  if not handler then
    vim.notify(('pandoc-dispatch: subcomando desconocido "%s"'):format(name), vim.log.levels.ERROR)
    return
  end
  handler(vim.list_slice(fargs, 2))
end

return M
