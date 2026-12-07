-- dev/init.lua — entorno de desarrollo aislado de pandoc-dispatch.nvim
--
-- Uso:  make dev            (o: nvim --clean -u dev/init.lua dev/ejemplo.md)
--
-- --clean ignora tu ~/.config/nvim y tus plugins: aquí solo existe este
-- repo y el runtime de Neovim. Si algo funciona aquí, no depende de nada más.
-- Recarga tras cada cambio con <leader>r (:restart reutiliza los mismos argumentos).

-- Raíz del repo: el directorio padre de dev/, sea cual sea el cwd.
local root = vim.fs.dirname(vim.fs.dirname(vim.fs.normalize(debug.getinfo(1, 'S').source:sub(2))))

-- El plugin en desarrollo, delante de todo en el runtimepath.
-- Neovim carga plugin/*.lua de cada entrada del rtp después de este fichero.
vim.opt.runtimepath:prepend(root)

-- Lo mínimo para trabajar cómodo, parecido a tu config diaria.
vim.g.mapleader = ' '
vim.g.maplocalleader = ' '
vim.opt.number = true
vim.opt.termguicolors = true
vim.opt.swapfile = false
vim.opt.splitright = true
vim.opt.splitbelow = true

-- Configuración del plugin para probar. Descomenta cuando exista (fase 5).
-- vim.g.pandoc_dispatch = {
--   pdf_engine = 'xelatex',
--   timeout_ms = 120000,
-- }

-- Mapeos de prueba hacia los <Plug> del plugin. Mientras el plugin no los
-- defina, pulsarlos no hace nada (no da error).
vim.keymap.set('n', '<leader>x', '<Plug>(PandocDispatch)', { desc = 'pandoc-dispatch: menú' })
vim.keymap.set('n', '<leader>X', '<Plug>(PandocDispatchRepeat)', { desc = 'pandoc-dispatch: repetir' })

-- Utilidades de desarrollo, solo en este entorno.
vim.keymap.set('n', '<leader>r', '<cmd>restart<cr>', { desc = 'dev: reiniciar Neovim y recargar el plugin' })
vim.keymap.set('n', '<leader>m', '<cmd>messages<cr>', { desc = 'dev: ver mensajes' })
vim.keymap.set('n', '<leader>h', '<cmd>checkhealth pandoc_dispatch<cr>', { desc = 'dev: checkhealth del plugin' })
vim.keymap.set('n', '<leader>q', '<cmd>copen<cr>', { desc = 'dev: abrir quickfix' })

-- Recordatorio visible de que estás en el entorno de desarrollo.
vim.opt.statusline = '%f %m%= [pandoc-dispatch dev] %l:%c '
