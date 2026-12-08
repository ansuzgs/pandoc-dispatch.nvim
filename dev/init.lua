-- dev/init.lua — isolated development environment of pandoc-dispatch.nvim
--
-- Usage:  make dev          (or: nvim --clean -u dev/init.lua dev/ejemplo.md)
--
-- --clean ignores your ~/.config/nvim and your plugins: only this repo and
-- Neovim's runtime exist here. If something works here, it depends on nothing else.
-- Reload after each change with <leader>r (:restart reuses the same arguments).

-- Repo root: the parent directory of dev/, whatever the cwd.
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, 'S').source:sub(2))))

-- The plugin under development, first in the runtimepath.
-- Neovim loads plugin/*.lua of each rtp entry after this file.
vim.opt.runtimepath:prepend(root)

-- The bare minimum to work comfortably.
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '
vim.opt.number = true
vim.opt.termguicolors = true
vim.opt.swapfile = false
vim.opt.splitright = true
vim.opt.splitbelow = true

-- Plugin configuration to try things out (see :help pandoc-dispatch-config).
-- vim.g.pandoc_dispatch = {
--   pdf_engine = 'xelatex',
--   timeout = 120000,
-- }

-- Test mappings to the plugin's <Plug> mappings.
vim.keymap.set('n', '<leader>x', '<Plug>(PandocDispatch)', { desc = 'pandoc-dispatch: menu' })
vim.keymap.set('n', '<leader>X', '<Plug>(PandocDispatchRepeat)', { desc = 'pandoc-dispatch: repeat' })

-- Development helpers, only in this environment.
vim.keymap.set('n', '<leader>r', '<cmd>restart<cr>', { desc = 'dev: restart Neovim and reload the plugin' })
vim.keymap.set('n', '<leader>m', '<cmd>messages<cr>', { desc = 'dev: show messages' })
vim.keymap.set('n', '<leader>h', '<cmd>checkhealth pandoc_dispatch<cr>', { desc = 'dev: plugin checkhealth' })
vim.keymap.set('n', '<leader>q', '<cmd>copen<cr>', { desc = 'dev: open quickfix' })

-- Visible reminder that this is the development environment.
vim.opt.statusline = '%f %m%= [pandoc-dispatch dev] %l:%c '
