local M = {}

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
