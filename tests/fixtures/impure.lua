-- Fixture: a "pure" module that uses vim in a function nobody calls.
-- The static check of the isolated loader must reject it anyway.
local M = {}

function M.buffer_name()
  return vim.fn.expand('%')
end

return M
