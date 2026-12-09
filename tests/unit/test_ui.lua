-- tests/unit/test_ui.lua — specification of the floating menu (ui.lua)
--
-- Headless tests with real windows. Keys are sent with
-- nvim_feedkeys(…, 'x'), which runs the menu's local keymaps right
-- away. Rules U1–U9 are in the header of lua/pandoc_dispatch/ui.lua.

local ui = require('pandoc_dispatch.ui')
local catalog = require('pandoc_dispatch.targets')
local applies = require('pandoc_dispatch.argv').applies
local render = require('pandoc_dispatch.render')

local NS = 'pandoc_dispatch'

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), 'x', false)
end

local function floats()
  local out = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= '' then
      out[#out + 1] = win
    end
  end
  return out
end

-- Leaves Neovim clean: no floats and a current "document" buffer.
local function reset()
  for _, win in ipairs(floats()) do
    pcall(vim.api.nvim_win_close, win, true)
  end
  local doc = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_set_current_buf(doc)
  return doc
end

-- Opens the menu with a record of actions and of notifications.
-- Returns menu, actions (each with the current buffer when it arrived) and notes.
local function open(cat, toggles)
  local actions, notes = {}, {}
  local menu = ui.open({
    catalog = cat or catalog,
    applies = applies,
    toggles = toggles,
    on_action = function(action)
      actions[#actions + 1] = { action = action, buf = vim.api.nvim_get_current_buf() }
    end,
  })
  return menu, actions, notes
end

-- Runs body with vim.notify captured into notes; always restores it.
local function capturing_notify(body)
  local notes, real = {}, vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(msg, level)
    notes[#notes + 1] = { msg = msg, level = level }
  end
  local ok, e = pcall(body, notes)
  vim.notify = real
  if not ok then
    error(e, 0)
  end
end

local suite = {}

-- U2 ---------------------------------------------------------------------------
suite.test_01_floating_window = function(t)
  reset()
  local menu = open()
  local cfg = vim.api.nvim_win_get_config(menu.win)

  t.eq(cfg.relative, 'editor')
  t.eq(cfg.border, { '╭', '─', '╮', '│', '╯', '─', '╰', '│' }, 'explicit rounded border')
  t.eq(cfg.title, { { ' pandoc ' } })
  t.eq(cfg.footer, { { ' q quit · ? help ' } })
  t.eq(vim.api.nvim_get_current_win(), menu.win, 'the menu must get the focus')
  menu.close()
end

-- U1, U4 -------------------------------------------------------------------------
suite.test_02_render_lines_and_not_modifiable = function(t)
  reset()
  local menu = open(nil, { toc = true })
  local expected = render.render({ screen = 'root', toggles = { toc = true } }, catalog, applies).lines

  t.eq(vim.api.nvim_buf_get_lines(menu.buf, 0, -1, false), expected)
  t.eq(vim.bo[menu.buf].modifiable, false, 'the menu must not be editable')
  t.eq(vim.bo[menu.buf].bufhidden, 'wipe')
  menu.close()
end

-- U4 ---------------------------------------------------------------------------
suite.test_03_one_extmark_per_highlight = function(t)
  reset()
  local menu = open(nil, { toc = true })
  local expected = render.render({ screen = 'root', toggles = { toc = true } }, catalog, applies).highlights

  local ns = vim.api.nvim_create_namespace(NS)
  local got = {}
  for _, m in ipairs(vim.api.nvim_buf_get_extmarks(menu.buf, ns, 0, -1, { details = true })) do
    local row, col, d = m[2], m[3], assert(m[4])
    t.eq(d.end_row, row, 'each highlight is on a single line')
    got[#got + 1] = { row, col, d.end_col, d.hl_group }
  end
  local function key(h) return ('%03d %03d %03d %s'):format(h[1], h[2], h[3], h[4]) end
  table.sort(got, function(a, b) return key(a) < key(b) end)
  local exp = vim.deepcopy(expected)
  table.sort(exp, function(a, b) return key(a) < key(b) end)

  t.eq(got, exp)
  menu.close()
end

-- U5, U6 (none: repaints) ---------------------------------------------------------
suite.test_04_minus_t_repaints_with_x = function(t)
  reset()
  local menu = open()
  feed('-')
  t.eq(vim.api.nvim_buf_get_lines(menu.buf, 0, 1, false), { ' Toggles: press a key' })
  feed('t')
  t.eq(vim.api.nvim_buf_get_lines(menu.buf, 2, 3, false), { '   t  [x] Table of contents' })
  t.eq(menu.state().toggles, { toc = true })

  -- After repainting no extmarks of the previous painting may remain (U4).
  local ns = vim.api.nvim_create_namespace(NS)
  local expected = render.render(menu.state(), catalog, applies).highlights
  t.eq(#vim.api.nvim_buf_get_extmarks(menu.buf, ns, 0, -1, {}), #expected,
    'after repainting, one extmark per highlight (was the namespace cleared?)')
  menu.close()
end

-- U6 (run: close first) -----------------------------------------------------------
suite.test_05_run_closes_then_notifies_from_the_document = function(t)
  local doc = reset()
  local menu, actions = open()
  feed('-')
  feed('t')
  feed('h')
  feed('o')

  t.ok(not vim.api.nvim_win_is_valid(menu.win), 'the menu must close')
  t.eq(#actions, 1, 'on_action must be called once')
  t.eq(actions[1].action, { kind = 'run', target = 'html', mode = 'open', toggles = { toc = true } })
  t.eq(actions[1].buf, doc, 'on_action must arrive with the DOCUMENT as current buffer')
end

-- U6 (close) -------------------------------------------------------------------------
suite.test_06_q_and_esc_close_without_action = function(t)
  for _, key in ipairs({ 'q', '<Esc>' }) do
    reset()
    local menu, actions = open()
    feed(key)
    t.ok(not vim.api.nvim_win_is_valid(menu.win), key .. ' must close the menu')
    t.ok(not vim.api.nvim_buf_is_valid(menu.buf), key .. ': the buffer must be wiped (bufhidden=wipe)')
    t.eq(actions, {}, key .. ' must not call on_action')
  end
end

-- U6 (warn) --------------------------------------------------------------------------
suite.test_07_unused_key_warns_and_stays_open = function(t)
  reset()
  local menu
  capturing_notify(function(notes)
    menu = open()
    feed('t') -- 't' without '-' means nothing at root
    t.eq(#notes, 1, 'expected a warning: ' .. vim.inspect(notes))
    t.eq(notes[1].level, vim.log.levels.WARN)
    t.ok(vim.api.nvim_win_is_valid(menu.win), 'after a warning the menu stays open')
  end)
  menu.close()
end

-- U7 ---------------------------------------------------------------------------
suite.test_08_leaving_the_menu_closes_it = function(t)
  reset()
  local menu, actions = open()
  vim.cmd('wincmd p')
  t.ok(not vim.api.nvim_win_is_valid(menu.win), 'WinLeave must close the menu')
  t.eq(actions, {}, 'leaving is not an action')
  local ok, e = pcall(menu.close)
  t.ok(ok, 'close() after closing must be harmless: ' .. tostring(e))
end

-- U8 ---------------------------------------------------------------------------
suite.test_09_opening_twice_leaves_one = function(t)
  reset()
  local first = open()
  local second = open()
  t.ok(not vim.api.nvim_win_is_valid(first.win), 'the first menu must close')
  t.eq(floats(), { second.win }, 'a single floating menu must remain')
  second.close()
end

-- U9 ---------------------------------------------------------------------------
suite.test_10_highlight_groups = function(t)
  reset()
  open().close()
  for name, link in pairs({
    PandocDispatchTitle = 'Title',
    PandocDispatchKey = 'Special',
    PandocDispatchOn = 'DiagnosticOk',
    PandocDispatchInapt = 'Comment',
  }) do
    t.eq(vim.api.nvim_get_hl(0, { name = name }).link, link, name)
  end

  -- A group the user already defined is respected.
  vim.api.nvim_set_hl(0, 'PandocDispatchKey', { fg = 0xff0000 })
  open().close()
  local hl = vim.api.nvim_get_hl(0, { name = 'PandocDispatchKey' })
  vim.api.nvim_set_hl(0, 'PandocDispatchKey', { link = 'Special' }) -- restore
  t.eq({ hl.fg, hl.link }, { 0xff0000, nil }, 'it must not override the user definition')
end

-- U3 ---------------------------------------------------------------------------
suite.test_11_size_in_screen_cells = function(t)
  reset()
  local cat = {
    toggles = { { id = 'toc', key = 'i', label = 'Índice con muchísimas tildes: áéíóú ñ', flag = '--toc' } },
    targets = { { id = 'html', key = 'h', label = 'HTML', writer = 'html', ext = 'html', binary = false, implicit_standalone = false } },
  }
  local menu = open(cat)
  local lines = vim.api.nvim_buf_get_lines(menu.buf, 0, -1, false)
  local widest = 0
  for _, l in ipairs(lines) do
    widest = math.max(widest, vim.fn.strdisplaywidth(l))
  end
  local cfg = vim.api.nvim_win_get_config(menu.win)
  menu.close()

  t.ok(widest < #lines[2], 'precondition: the accented line takes more bytes than cells')
  t.eq({ cfg.width, cfg.height }, { widest + 2, #lines })
end

-- U6 (7.3): other arrives too, with the menu already closed ----------------------
suite.test_12_x_closes_and_passes_other = function(t)
  local doc = reset()
  local menu, actions = open(nil, { toc = true })
  feed('x')

  t.ok(not vim.api.nvim_win_is_valid(menu.win), 'the menu must close')
  t.eq(#actions, 1, 'on_action must be called once')
  t.eq(actions[1] and actions[1].action, { kind = 'other', toggles = { toc = true } })
  t.eq(actions[1] and actions[1].buf, doc, 'with the DOCUMENT as current buffer')
end

-- 7.4: ? repaints with the help and the window adjusts ----------------------------
suite.test_13_help_repaints_and_adjusts = function(t)
  reset()
  local menu, actions = open()
  feed('?')
  local lines = vim.api.nvim_buf_get_lines(menu.buf, 0, -1, false)
  local expected = render.render(menu.state(), catalog, applies).lines
  local height = vim.api.nvim_win_get_height(menu.win)
  local width = vim.api.nvim_win_get_width(menu.win)
  feed('?')
  local back = vim.api.nvim_buf_get_lines(menu.buf, 0, 1, false)
  menu.close()

  t.eq(lines[1], ' Help  (? or <BS> to go back)')
  t.eq(lines, expected)
  t.eq(height, #lines, 'height = help lines')
  local widest = 0
  for _, l in ipairs(lines) do
    widest = math.max(widest, vim.fn.strdisplaywidth(l))
  end
  t.ok(width >= widest, ('ancho %d < %d'):format(width, widest))
  t.eq(back, { ' Toggles  (-)' }, '? vuelve a root')
  t.eq(actions, {}, 'help does not call on_action')
end

-- U10 (v0.2) -------------------------------------------------------------------------
suite.test_u10_title = function(t)
  reset()
  local menu = ui.open({
    catalog = catalog, applies = applies, title = ' pandoc · lines 5–7 ',
    on_action = function() end,
  })
  t.eq(vim.api.nvim_win_get_config(menu.win).title, { { ' pandoc · lines 5–7 ' } })
  menu.close()
end

return suite
