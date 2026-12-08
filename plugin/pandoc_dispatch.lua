if vim.g.loaded_pandoc_dispatch then
  return
end
vim.g.loaded_pandoc_dispatch = true

vim.api.nvim_create_user_command('PandocDispatch', function(opts)
  require('pandoc_dispatch').command(opts.fargs)
end, {
  nargs = '*',
  desc = 'pandoc-dispatch: exportar con pandoc',
  complete = function(arglead, cmdline, _)
    -- Only the first word after the command is completed
    local words = vim.split(cmdline, '%s+', { trimempty = true })
    local completing_first = #words == 1 or (#words == 2 and arglead ~= '')

    if not completing_first then
      return {}
    end
    return vim.tbl_filter(function(name)
      return vim.startswith(name, arglead)
    end, require('pandoc_dispatch').subcommand_names())
  end,
})

-- <Plug> mappings (no default keys: see :help pandoc-dispatch-usage)
vim.keymap.set('n', '<Plug>(PandocDispatch)', function()
  require('pandoc_dispatch').open()
end, { desc = 'pandoc-dispatch: abrir el menu' })

vim.keymap.set('n', '<Plug>(PandocDispatchRepeat)', function()
  require('pandoc_dispatch').repeat_last()
end, { desc = 'pandoc-dispatch: repetir la ultima exportacion' })
