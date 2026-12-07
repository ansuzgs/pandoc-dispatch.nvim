local M = {}

function M.check()
  vim.health.start('pandoc')
  if vim.fn.executable('pandoc') == 1 then
    vim.health.ok('pandoc encontrado: ' .. vim.fn.exepath('pandoc'))
  else
    vim.health.error('pandoc no esta en el PATH', { 'Fedora: sudo dnf install pandoc' })
  end

  vim.health.start('Motores de PDF')
  for _, engine in ipairs({ 'xelatex', 'lualatex', 'pdflatex' }) do
    if vim.fn.executable(engine) == 1 then
      vim.health.ok(engine)
    else
      vim.health.info(engine .. ' no encontrado')
    end
  end
end


return M
