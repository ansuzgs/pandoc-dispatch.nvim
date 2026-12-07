-- Fixture: un módulo "puro" que usa vim en una función que nadie llama.
-- La comprobación estática del cargador aislado debe rechazarlo igualmente.
local M = {}

function M.nombre_del_buffer()
  return vim.fn.expand('%')
end

return M
