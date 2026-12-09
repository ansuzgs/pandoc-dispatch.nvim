-- health.lua — :checkhealth pandoc_dispatch. Contract (H1–H7) in
-- tests/unit/test_health.lua. The configuration logic lives in config.lint:
-- this module only prints.

local M = {}

-- H5: does this pandoc have the writers of the targets?
---@param cfg pd.Config
local function check_writers(cfg)
  local set, err = require('pandoc_dispatch').output_formats(cfg.cmd)
  if not set then
    vim.health.warn('could not get the list of formats: ' .. err)
    return
  end
  local unknown = require('pandoc_dispatch.formats').unknown(cfg.targets, set)
  for _, target in ipairs(unknown) do
    vim.health.warn(("target %s: your pandoc has no writer '%s'"):format(target.id, target.writer),
      { 'See the ones it has with: pandoc --list-output-formats' })
  end
  if #unknown == 0 then
    vim.health.ok(('%d targets, all with a known writer'):format(#cfg.targets))
  end
end

---@param cfg pd.Config
local function check_pandoc(cfg)
  vim.health.start('pandoc')
  if vim.fn.executable(cfg.cmd) ~= 1 then
    vim.health.error(cfg.cmd .. ' is not executable', {
      'Install pandoc (Fedora: sudo dnf install pandoc)',
      'or point cmd to it in vim.g.pandoc_dispatch',
    })
    return
  end
  -- First line of --version: 'pandoc 3.7.0.2'.
  local res = vim.system({ cfg.cmd, '--version' }, { text = true }):wait(5000)
  local version = vim.split(res.stdout or '', '\n')[1] or ''
  vim.health.ok(('%s (%s)'):format(vim.fn.exepath(cfg.cmd), version))
  -- H7: the minimum the CI tests with.
  local major, minor = version:match('^pandoc (%d+)%.(%d+)')
  if major and (tonumber(major) < 3) then
    vim.health.warn(('pandoc %s.%s is older than 3.0, the minimum this plugin is tested with'):format(major, minor),
      { 'Install a newer pandoc: https://pandoc.org/installing.html' })
  end
  check_writers(cfg)
end

---@param cfg pd.Config
local function check_pdf_engine(cfg)
  vim.health.start('PDF engine')
  if vim.fn.executable(cfg.pdf_engine) == 1 then
    vim.health.ok(vim.fn.exepath(cfg.pdf_engine))
    return
  end
  local has_pdf = false
  for _, target in ipairs(cfg.targets) do
    has_pdf = has_pdf or target.writer == 'pdf'
  end
  if has_pdf then
    vim.health.warn(cfg.pdf_engine .. ' not found: PDF exports will fail',
      { 'Install it or change pdf_engine in vim.g.pandoc_dispatch' })
  else
    vim.health.info(cfg.pdf_engine .. ' not found (there are no PDF targets)')
  end
end

-- H6: only targets with a viewer, sorted by id (the catalog order is not
-- the reader's).
---@param cfg pd.Config
local function check_viewers(cfg)
  local with_viewer = vim.tbl_filter(function(tg) return tg.viewer ~= nil end, cfg.targets)
  if #with_viewer == 0 then
    return
  end
  table.sort(with_viewer, function(a, b) return a.id < b.id end)
  vim.health.start('Viewers')
  for _, tg in ipairs(with_viewer) do
    if vim.fn.executable(tg.viewer[1]) == 1 then
      vim.health.ok(('target %s: %s'):format(tg.id, vim.fn.exepath(tg.viewer[1])))
    else
      vim.health.warn(("target %s: viewer '%s' not found"):format(tg.id, tg.viewer[1]))
    end
  end
end

function M.check()
  local config = require('pandoc_dispatch.config')
  local user = vim.g.pandoc_dispatch
  -- H4: with an invalid configuration the other sections use the defaults;
  -- the error shows up in the Configuration section.
  local cfg = config.resolve(user) or config.defaults

  check_pandoc(cfg)
  check_pdf_engine(cfg)
  check_viewers(cfg)

  vim.health.start('Configuration')
  for _, entry in ipairs(config.lint(user)) do
    vim.health[entry.level](entry.msg) -- lint levels are vim.health's
  end
end

return M
