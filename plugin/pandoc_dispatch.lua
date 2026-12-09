if vim.g.loaded_pandoc_dispatch then
  return
end
vim.g.loaded_pandoc_dispatch = true

vim.api.nvim_create_user_command('PandocDispatch', function(opts)
  -- Z1: :'<,'>PandocDispatch run html exports only those lines.
  require('pandoc_dispatch').command(opts.fargs, opts.range > 0 and { opts.line1, opts.line2 } or nil)
end, {
  nargs = '*',
  range = true,
  desc = 'pandoc-dispatch: export with pandoc',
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
end, { desc = 'pandoc-dispatch: open the menu' })

-- Z12: in visual mode, the menu for the selected lines (whole lines).
vim.keymap.set('x', '<Plug>(PandocDispatch)', ":<C-u>'<,'>PandocDispatch<CR>",
  { silent = true, desc = 'pandoc-dispatch: open the menu for the selected lines' })

-- Z20: the menu for the section at the cursor.
vim.keymap.set('n', '<Plug>(PandocDispatchSection)', function()
  require('pandoc_dispatch').section()
end, { desc = 'pandoc-dispatch: open the menu for the section at the cursor' })

vim.keymap.set('n', '<Plug>(PandocDispatchRepeat)', function()
  require('pandoc_dispatch').repeat_last()
end, { desc = 'pandoc-dispatch: repeat the last export' })
