-- health.lua — :checkhealth pandoc_dispatch. Contrato (H1–H4) en
-- tests/unit/test_health.lua. La lógica de la configuración está en
-- config.lint: aquí solo se pinta.

local M = {}

---@param cfg pd.Config
local function check_pandoc(cfg)
  vim.health.start('pandoc')
  if vim.fn.executable(cfg.cmd) ~= 1 then
    vim.health.error(cfg.cmd .. ' no es ejecutable', {
      'Instala pandoc (Fedora: sudo dnf install pandoc)',
      'o apunta cmd a él en vim.g.pandoc_dispatch',
    })
    return
  end
  -- Primera línea de --version: 'pandoc 3.7.0.2'.
  local res = vim.system({ cfg.cmd, '--version' }, { text = true }):wait(5000)
  local version = vim.split(res.stdout or '', '\n')[1] or ''
  vim.health.ok(('%s (%s)'):format(vim.fn.exepath(cfg.cmd), version))
end

---@param cfg pd.Config
local function check_pdf_engine(cfg)
  vim.health.start('Motor de PDF')
  if vim.fn.executable(cfg.pdf_engine) == 1 then
    vim.health.ok(vim.fn.exepath(cfg.pdf_engine))
    return
  end
  local has_pdf = false
  for _, target in ipairs(cfg.targets) do
    has_pdf = has_pdf or target.writer == 'pdf'
  end
  if has_pdf then
    vim.health.warn(cfg.pdf_engine .. ' no encontrado: las exportaciones a PDF fallarán',
      { 'Instálalo o cambia pdf_engine en vim.g.pandoc_dispatch' })
  else
    vim.health.info(cfg.pdf_engine .. ' no encontrado (no hay destinos PDF)')
  end
end

function M.check()
  local config = require('pandoc_dispatch.config')
  local user = vim.g.pandoc_dispatch
  -- H4: con una configuración inválida, el resto sigue con los valores por
  -- defecto; el error sale en la sección Configuración.
  local cfg = config.resolve(user) or config.defaults

  check_pandoc(cfg)
  check_pdf_engine(cfg)

  vim.health.start('Configuración')
  for _, entry in ipairs(config.lint(user)) do
    vim.health[entry.level](entry.msg) -- los niveles de lint son los de vim.health
  end
end

return M
